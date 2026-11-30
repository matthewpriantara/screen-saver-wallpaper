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
        pillShadow.shadowColor = NSColor(white: 0.0, alpha: 0.34)
        pillShadow.shadowOffset = NSSize(width: 0, height: -5)
        pillShadow.shadowBlurRadius = 14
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

    private struct ResolvedLayout {
        let size: NSSize
        let text: NSAttributedString
        let textSize: NSSize
        let effectiveFontSize: CGFloat
        let trailingReserve: CGFloat
        let leadingTextX: CGFloat
    }

    private func resolveLayout(for track: SpotifyTrackInfo, maxWidth: CGFloat) -> ResolvedLayout {
        let clampedMaxW = max(240.0, maxWidth)
        let padLeft: CGFloat = 14.0
        let dotDiameter: CGFloat = 8.0
        let leadingTextX = padLeft + dotDiameter + 9.0
        let pausedReserve: CGFloat = track.isPlaying ? 14.0 : 66.0
        let chromeW = leadingTextX + pausedReserve

        // Try fitting on a single compact line first (scaling down slightly if needed before wrapping).
        let baseFont = min(15.0, max(11.0, fontSize))
        let minSingleLineFont = max(10.5, baseFont - 2.5)
        let candidateSizes = [baseFont, max(minSingleLineFont, baseFont - 1.5), minSingleLineFont]

        for candidate in candidateSizes {
            let singleStr = makeSingleLineSummary(for: track, size: candidate)
            let measured = singleStr.size()
            if ceil(measured.width) + chromeW <= clampedMaxW {
                let w = max(180.0, ceil(measured.width) + chromeW)
                let h = max(34.0, ceil(measured.height) + 14.0)
                return ResolvedLayout(
                    size: NSSize(width: w, height: h),
                    text: singleStr,
                    textSize: measured,
                    effectiveFontSize: candidate,
                    trailingReserve: pausedReserve,
                    leadingTextX: leadingTextX
                )
            }
        }

        // Fall back to clean full wrapping so full title & artist are never truncated.
        let availTextW = max(120.0, clampedMaxW - chromeW)
        let wrappedStr = makeWrappedSummary(for: track, size: minSingleLineFont)
        let boundsRect = wrappedStr.boundingRect(
            with: NSSize(width: availTextW, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin]
        )
        let measured = NSSize(width: ceil(boundsRect.width), height: ceil(boundsRect.height))
        let w = min(clampedMaxW, max(200.0, measured.width + chromeW))
        let h = max(36.0, measured.height + 16.0)
        return ResolvedLayout(
            size: NSSize(width: w, height: h),
            text: wrappedStr,
            textSize: measured,
            effectiveFontSize: minSingleLineFont,
            trailingReserve: pausedReserve,
            leadingTextX: leadingTextX
        )
    }

    public func preferredSize(maxWidth: CGFloat) -> NSSize {
        guard let track = track else {
            return NSSize(width: 220, height: 34.0)
        }
        return resolveLayout(for: track, maxWidth: maxWidth).size
    }

    public override func layout() {
        super.layout()
        glassLayerView.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glassLayerView.layer?.cornerRadius = min(20.0, bounds.height * 0.5)
        gradientLayer.frame = bounds
        contentLayer.frame = bounds
        CATransaction.commit()
        redrawContent()
    }

    private func applyAppearance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let gLayer = glassLayerView.layer {
            gLayer.cornerRadius = min(20.0, bounds.height * 0.5)
            gLayer.borderWidth = 1.0
            gLayer.borderColor = theme.borderHighlightColor.cgColor
        }
        gradientLayer.colors = [
            theme.topGlassColor.cgColor,
            theme.bottomGlassColor.cgColor
        ]
        CATransaction.commit()
    }

    private func makeSingleLineSummary(for track: SpotifyTrackInfo, size: CGFloat) -> NSAttributedString {
        let titleFont = NSFont.systemFont(ofSize: size, weight: .semibold)
        let artistFont = NSFont.systemFont(ofSize: max(10.0, size - 0.5), weight: .regular)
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

    private func makeWrappedSummary(for track: SpotifyTrackInfo, size: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = 2.0

        let titleFont = NSFont.systemFont(ofSize: size, weight: .semibold)
        let artistFont = NSFont.systemFont(ofSize: max(10.0, size - 1.0), weight: .regular)
        let str = NSMutableAttributedString(
            string: track.title,
            attributes: [
                .font: titleFont,
                .foregroundColor: theme.digitColor,
                .paragraphStyle: paragraph
            ]
        )
        if !track.artist.isEmpty {
            str.append(NSAttributedString(
                string: "\n\(track.artist)",
                attributes: [
                    .font: artistFont,
                    .foregroundColor: theme.secondaryTextColor,
                    .paragraphStyle: paragraph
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

        let resolved = resolveLayout(for: track, maxWidth: bounds.width)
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

        let dotDiameter: CGFloat = 8.0
        let dotRect = NSRect(
            x: 14.0,
            y: (bounds.height - dotDiameter) * 0.5,
            width: dotDiameter,
            height: dotDiameter
        )
        let accentColor = track.isPlaying
            ? NSColor(calibratedRed: 0.11, green: 0.73, blue: 0.33, alpha: 1.0)
            : NSColor(white: 0.72, alpha: 0.65)
        accentColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        if !track.isPlaying {
            let tagFont = NSFont.systemFont(ofSize: max(9.5, floor(resolved.effectiveFontSize * 0.72)), weight: .semibold)
            let tagStr = NSAttributedString(
                string: "PAUSED",
                attributes: [.font: tagFont, .foregroundColor: theme.secondaryTextColor]
            )
            let tagSize = tagStr.size()
            let tagX = bounds.width - 14.0 - tagSize.width
            let tagY = floor((bounds.height - tagSize.height) * 0.5)
            tagStr.draw(at: NSPoint(x: tagX, y: tagY))
        }

        let textX = resolved.leadingTextX
        let textW = max(20.0, bounds.width - textX - resolved.trailingReserve)
        let drawH = min(bounds.height - 8.0, ceil(resolved.textSize.height))
        let textRect = NSRect(x: textX, y: floor((bounds.height - drawH) * 0.5), width: textW, height: drawH)
        resolved.text.draw(with: textRect, options: [.usesLineFragmentOrigin])

        NSGraphicsContext.restoreGraphicsState()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayer.frame = bounds
        contentLayer.contentsScale = scale
        contentLayer.contents = ctx.makeImage()
        CATransaction.commit()
    }
}
