import AppKit
import QuartzCore

/// Snapshot of Spotify playback metadata observed from Spotify's notifications or AppleScript.
public struct SpotifyTrackInfo: Equatable {
    public let title: String
    public let artist: String
    public let album: String
    public let isPlaying: Bool

    public init(title: String, artist: String, album: String, isPlaying: Bool) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
    }

    public static func fromNotificationUserInfo(_ userInfo: [AnyHashable: Any]) -> SpotifyTrackInfo? {
        let rawState = (userInfo["Player State"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawState.caseInsensitiveCompare("Stopped") == .orderedSame {
            return nil
        }
        guard let title = (userInfo["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }
        let artist = (userInfo["Artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = (userInfo["Album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let playing = (rawState.caseInsensitiveCompare("Playing") == .orderedSame)
        return SpotifyTrackInfo(title: title, artist: artist, album: album, isPlaying: playing)
    }

    static func fromAppleScriptOutput(_ output: String) -> SpotifyTrackInfo? {
        let parts = output.components(separatedBy: "||")
        guard parts.count >= 3 else { return nil }
        let state = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        if state.caseInsensitiveCompare("stopped") == .orderedSame {
            return nil
        }
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = parts.count >= 4 ? parts[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let playing = (state.caseInsensitiveCompare("playing") == .orderedSame)
        return SpotifyTrackInfo(title: title, artist: artist, album: album, isPlaying: playing)
    }

    public func toNotificationUserInfo() -> [AnyHashable: Any] {
        return [
            "Name": title,
            "Artist": artist,
            "Album": album,
            "Player State": isPlaying ? "Playing" : "Paused"
        ]
    }
}

/// Read-only Spotify playback observer. Uses `DistributedNotificationCenter` everywhere
/// (safe inside `.saver` App Sandbox) and polls initial state via AppleScript only when unsandboxed.
public final class SpotifyPlaybackMonitor {
    public static let spotifyNotification = NSNotification.Name("com.spotify.client.PlaybackStateChanged")
    public static let syncNotification = NSNotification.Name("com.matthewpriantara.glassflipclock.SpotifyTrackSync")
    private var observers: [NSObjectProtocol] = []
    private var lastDeliveredTrack: SpotifyTrackInfo?
    private var hasDelivered = false
    private let onUpdate: (SpotifyTrackInfo?) -> Void

    public init(onUpdate: @escaping (SpotifyTrackInfo?) -> Void) {
        self.onUpdate = onUpdate
    }

    deinit {
        stop()
    }

    public func start() {
        guard observers.isEmpty else { return }
        let dnc = DistributedNotificationCenter.default()
        for name in [Self.spotifyNotification, Self.syncNotification] {
            let obs = dnc.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: { [weak self] note in
                    let info = note.userInfo.flatMap { SpotifyTrackInfo.fromNotificationUserInfo($0) }
                    self?.deliverIfChanged(info)
                }
            )
            observers.append(obs)
        }

        // ScreenSaver ExtensionKit hosts run sandboxed without AppleEvents permission for Spotify,
        // so only query initial Spotify track state directly when running unsandboxed (e.g. PreviewRunner).
        if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let track = Self.fetchCurrentTrackUnsandboxed()
                DispatchQueue.main.async {
                    if let track = track {
                        self?.deliverIfChanged(track)
                    }
                }
            }
        }
    }

    public func stop() {
        let dnc = DistributedNotificationCenter.default()
        for obs in observers {
            dnc.removeObserver(obs)
        }
        observers.removeAll()
    }

    private func deliverIfChanged(_ track: SpotifyTrackInfo?) {
        if hasDelivered && track == lastDeliveredTrack {
            return
        }
        hasDelivered = true
        lastDeliveredTrack = track
        onUpdate(track)
    }

    /// Reads current Spotify track info via AppleScript when running outside App Sandbox.
    public static func fetchCurrentTrackUnsandboxed() -> SpotifyTrackInfo? {
        let source = """
        if application "Spotify" is running then
            tell application "Spotify"
                set playbackStatus to (player state as string)
                if playbackStatus is "stopped" then
                    return ""
                end if
                return playbackStatus & "||" & (name of current track) & "||" & (artist of current track) & "||" & (album of current track)
            end tell
        end if
        return ""
        """
        var err: NSDictionary?
        let script = NSAppleScript(source: source)
        let result = script?.executeAndReturnError(&err).stringValue ?? ""
        if let err = err {
            fputs("Spotify AppleScript error: \(err)\n", stderr)
        }
        return SpotifyTrackInfo.fromAppleScriptOutput(result)
    }
}

/// Frosted glass capsule pill showing the active Spotify song & playback status below the clock.
public final class SpotifyGlassPillView: NSView {
    private let glassLayerView = NSView(frame: .zero)
    private let gradientLayer = CAGradientLayer()
    private let contentLayer = CALayer()

    private var theme: GlassTheme = .clearFrost
    private var fontSize: CGFloat = 14
    private var track: SpotifyTrackInfo?

    public override var isFlipped: Bool { return false }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.masksToBounds = false

        let pillShadow = NSShadow()
        pillShadow.shadowColor = NSColor(white: 0.0, alpha: 0.36)
        pillShadow.shadowOffset = NSSize(width: 0, height: -6)
        pillShadow.shadowBlurRadius = 16
        self.shadow = pillShadow

        glassLayerView.wantsLayer = true
        glassLayerView.layer?.masksToBounds = true
        addSubview(glassLayerView)

        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        glassLayerView.layer?.addSublayer(gradientLayer)

        contentLayer.contentsGravity = .resizeAspect
        glassLayerView.layer?.addSublayer(contentLayer)
        applyAppearance()
    }

    public func configure(theme: GlassTheme, fontSize: CGFloat) {
        self.theme = theme
        self.fontSize = fontSize
        applyAppearance()
        redrawContent()
    }

    public func setTrack(_ track: SpotifyTrackInfo?) {
        self.track = track
        redrawContent()
    }

    public func preferredSize(maxWidth: CGFloat) -> NSSize {
        let h = max(34.0, ceil(fontSize * 2.55))
        guard let track = track else {
            return NSSize(width: 220, height: h)
        }
        let text = makeAttributedSummary(for: track)
        let badgeWidth: CGFloat = track.isPlaying ? 0 : 62
        let needed = ceil(text.size().width) + 56.0 + badgeWidth
        let clampedW = min(max(210.0, needed), max(220.0, min(520.0, maxWidth)))
        return NSSize(width: clampedW, height: h)
    }

    public override func layout() {
        super.layout()
        glassLayerView.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glassLayerView.layer?.cornerRadius = bounds.height * 0.5
        gradientLayer.frame = bounds
        contentLayer.frame = bounds
        CATransaction.commit()
        redrawContent()
    }

    private func applyAppearance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let gLayer = glassLayerView.layer {
            gLayer.cornerRadius = bounds.height * 0.5
            gLayer.borderWidth = 1.0
            gLayer.borderColor = theme.borderHighlightColor.cgColor
        }
        gradientLayer.colors = [
            theme.topGlassColor.cgColor,
            theme.bottomGlassColor.cgColor
        ]
        CATransaction.commit()
    }

    private func makeAttributedSummary(for track: SpotifyTrackInfo) -> NSAttributedString {
        let titleFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let artistFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let str = NSMutableAttributedString(
            string: track.title,
            attributes: [
                .font: titleFont,
                .foregroundColor: theme.digitColor
            ]
        )
        if !track.artist.isEmpty {
            str.append(NSAttributedString(
                string: "  ·  \(track.artist)",
                attributes: [
                    .font: artistFont,
                    .foregroundColor: theme.secondaryTextColor
                ]
            ))
        }
        return str
    }

    private func redrawContent() {
        guard let track = track, bounds.width > 20, bounds.height > 16 else {
            contentLayer.contents = nil
            return
        }

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let pixelW = max(1, Int(ceil(bounds.width * scale)))
        let pixelH = max(1, Int(ceil(bounds.height * scale)))

        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return
        }

        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

        let padLeft: CGFloat = 14.0
        let dotDiameter: CGFloat = 10.0
        let dotRect = NSRect(
            x: padLeft,
            y: (bounds.height - dotDiameter) * 0.5,
            width: dotDiameter,
            height: dotDiameter
        )
        let accentColor = track.isPlaying
            ? NSColor(calibratedRed: 0.11, green: 0.73, blue: 0.33, alpha: 1.0)
            : NSColor(white: 0.72, alpha: 0.65)
        accentColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        var trailingReserve: CGFloat = 16.0
        if !track.isPlaying {
            let tagFont = NSFont.systemFont(ofSize: max(10.0, floor(fontSize * 0.76)), weight: .semibold)
            let tagStr = NSAttributedString(
                string: "PAUSED",
                attributes: [.font: tagFont, .foregroundColor: theme.secondaryTextColor]
            )
            let tagSize = tagStr.size()
            let tagX = bounds.width - 14.0 - tagSize.width
            let tagY = floor((bounds.height - tagSize.height) * 0.5)
            tagStr.draw(at: NSPoint(x: tagX, y: tagY))
            trailingReserve = tagSize.width + 24.0
        }

        let textX = padLeft + dotDiameter + 10.0
        let textW = max(20.0, bounds.width - textX - trailingReserve)
        let summary = makeAttributedSummary(for: track)
        let textH = summary.size().height
        let textRect = NSRect(x: textX, y: floor((bounds.height - textH) * 0.5), width: textW, height: textH)
        summary.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])

        NSGraphicsContext.restoreGraphicsState()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayer.frame = bounds
        contentLayer.contentsScale = scale
        contentLayer.contents = ctx.makeImage()
        CATransaction.commit()
    }
}
