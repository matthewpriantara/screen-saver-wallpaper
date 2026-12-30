import AppKit
import ApplicationServices
import QuartzCore

/// Identifies which media application produced the currently displayed track.
public enum MediaSource: String, Equatable {
    case spotify = "spotify"
    case youtube = "youtube"
    case youtubeMusic = "youtubeMusic"
    case appleMusic = "appleMusic"

    public var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .youtube: return "YouTube"
        case .youtubeMusic: return "YouTube Music"
        case .appleMusic: return "Music"
        }
    }
}

/// Snapshot of active media playback metadata.
public struct SpotifyTrackInfo: Equatable {
    public let source: MediaSource
    public let title: String
    public let artist: String
    public let album: String
    public let isPlaying: Bool

    public init(
        source: MediaSource = .spotify,
        title: String,
        artist: String,
        album: String,
        isPlaying: Bool
    ) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
    }

    public static func fromNotificationUserInfo(
        _ userInfo: [AnyHashable: Any],
        defaultSource: MediaSource = .spotify
    ) -> SpotifyTrackInfo? {
        let rawState = (userInfo["Player State"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawState.caseInsensitiveCompare("Stopped") == .orderedSame {
            return nil
        }
        guard let title = (userInfo["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }
        let sourceRaw = (userInfo["Source"] as? String) ?? defaultSource.rawValue
        let source = MediaSource(rawValue: sourceRaw) ?? defaultSource
        let artist = (userInfo["Artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = (userInfo["Album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let playing = (rawState.caseInsensitiveCompare("Playing") == .orderedSame)
        return SpotifyTrackInfo(source: source, title: title, artist: artist, album: album, isPlaying: playing)
    }

    static func fromAppleScriptOutput(_ output: String, source: MediaSource = .spotify) -> SpotifyTrackInfo? {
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
        return SpotifyTrackInfo(source: source, title: title, artist: artist, album: album, isPlaying: playing)
    }

    private struct BrowserPlayback: Decodable {
        enum State: String, Decodable {
            case playing, paused, idle
        }

        let state: State
        let title: String?
        let artist: String?
        let album: String?
    }

    private static func cleanYouTubeTitle(_ rawTitle: String) -> String? {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var clean = trimmed
        if clean.hasPrefix("("), let closeIdx = clean.firstIndex(of: ")"),
           clean[clean.index(after: clean.startIndex)..<closeIdx].allSatisfy({ $0.isNumber }) {
            clean = String(clean[clean.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
        }

        for suffix in [" - YouTube Music", " - YouTube"] {
            if clean.hasSuffix(suffix) {
                clean = String(clean.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        guard !clean.isEmpty, clean != "YouTube", clean != "YouTube Music" else { return nil }
        return clean
    }

    /// Uses YouTube Music player metadata when available, with the tab title as a fallback.
    public static func fromYouTubeTab(title rawTitle: String, url rawURL: String, playbackJSON: String = "") -> SpotifyTrackInfo? {
        guard let url = URL(string: rawURL), url.scheme == "https" else { return nil }
        let source: MediaSource
        switch url.host?.lowercased() {
        case "music.youtube.com":
            source = .youtubeMusic
        case "www.youtube.com", "youtube.com", "m.youtube.com":
            guard url.path == "/watch" else { return nil }
            source = .youtube
        default:
            return nil
        }

        let tabTitle = cleanYouTubeTitle(rawTitle)
        if source == .youtubeMusic,
           let player = try? JSONDecoder().decode(BrowserPlayback.self, from: Data(playbackJSON.utf8)) {
            guard player.state != .idle,
                  let title = player.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? tabTitle else {
                return nil
            }
            return SpotifyTrackInfo(
                source: source,
                title: title,
                artist: player.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? source.displayName,
                album: player.album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                isPlaying: player.state == .playing
            )
        }

        if source == .youtubeMusic && url.path != "/watch" && !rawTitle.hasSuffix(" - YouTube Music") {
            return nil
        }
        guard let title = tabTitle else { return nil }

        return SpotifyTrackInfo(
            source: source,
            title: title,
            artist: source.displayName,
            album: "",
            isPlaying: true
        )
    }

    public func toNotificationUserInfo() -> [AnyHashable: Any] {
        return [
            "Source": source.rawValue,
            "Name": title,
            "Artist": artist,
            "Album": album,
            "Player State": isPlaying ? "Playing" : "Paused"
        ]
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Read-only media playback observer supporting Spotify, Apple Music, YouTube, and YouTube Music.
/// Uses `DistributedNotificationCenter` everywhere (safe inside `.saver` App Sandbox) and polls
/// Spotify, Music, and open Safari/Chrome YouTube tabs directly when running unsandboxed.
public final class SpotifyPlaybackMonitor {
    public static let spotifyNotification = NSNotification.Name("com.spotify.client.PlaybackStateChanged")
    public static let appleMusicNotification = NSNotification.Name("com.apple.Music.playerInfo")
    public static let syncNotification = NSNotification.Name("com.matthewpriantara.glassflipclock.SpotifyTrackSync")

    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var isPolling = false
    private var trackCameFromPoll = false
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
        let subscriptions: [(NSNotification.Name, MediaSource)] = [
            (Self.spotifyNotification, .spotify),
            (Self.appleMusicNotification, .appleMusic),
            (Self.syncNotification, .spotify)
        ]

        for (name, defaultSource) in subscriptions {
            let obs = dnc.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: { [weak self] note in
                    let info = note.userInfo.flatMap {
                        SpotifyTrackInfo.fromNotificationUserInfo($0, defaultSource: defaultSource)
                    }
                    guard let self else { return }
                    if note.name != Self.syncNotification,
                       self.lastDeliveredTrack?.source == .youtubeMusic, info?.isPlaying != true {
                        return
                    }
                    self.trackCameFromPoll = false
                    self.deliverIfChanged(info)
                }
            )
            observers.append(obs)
        }

        // ScreenSaver ExtensionKit hosts run sandboxed without AppleEvents permission,
        // so only query players & browser YouTube tabs directly when running unsandboxed.
        if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil {
            refreshUnsandboxedAsync()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                self?.refreshUnsandboxedAsync()
            }
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        let dnc = DistributedNotificationCenter.default()
        for obs in observers {
            dnc.removeObserver(obs)
        }
        observers.removeAll()
    }

    private func refreshUnsandboxedAsync() {
        guard !isPolling else { return }
        isPolling = true
        let previousTrack = lastDeliveredTrack
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let track = Self.fetchCurrentTrackUnsandboxed()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPolling = false
                guard !self.observers.isEmpty, self.lastDeliveredTrack == previousTrack else { return }
                if track != nil || (self.trackCameFromPoll && previousTrack?.source == .youtubeMusic) {
                    self.trackCameFromPoll = track != nil
                    self.deliverIfChanged(track)
                }
            }
        }
    }

    private func deliverIfChanged(_ track: SpotifyTrackInfo?) {
        if hasDelivered && track == lastDeliveredTrack {
            return
        }
        hasDelivered = true
        lastDeliveredTrack = track
        onUpdate(track)
    }

    /// Reads active media across Spotify, Apple Music, and running browser YouTube tabs (unsandboxed only).
    public static func fetchCurrentTrackUnsandboxed() -> SpotifyTrackInfo? {
        let players: [(bundleID: String, source: MediaSource)] = [
            ("com.spotify.client", .spotify),
            ("com.apple.Music", .appleMusic)
        ]
        let consentRequired = OSStatus(errAEEventWouldRequireUserConsent)

        var pausedTrack: SpotifyTrackInfo?
        var playersNeedingConsent: [(bundleID: String, source: MediaSource)] = []
        for player in players where isAppRunning(bundleID: player.bundleID) {
            switch automationStatus(bundleID: player.bundleID) {
            case noErr:
                if let track = queryMediaPlayer(bundleID: player.bundleID, source: player.source) {
                    if track.isPlaying { return track }
                    pausedTrack = pausedTrack ?? track
                }
            case consentRequired:
                playersNeedingConsent.append(player)
            default:
                break
            }
        }

        // A working browser integration should never wait for another player's permission prompt.
        if let browserTrack = queryBrowserYouTube(withAutomationStatus: noErr) {
            return browserTrack
        }
        if let browserTrack = queryBrowserYouTube(withAutomationStatus: consentRequired) {
            return browserTrack
        }
        for player in playersNeedingConsent {
            if let track = queryMediaPlayer(bundleID: player.bundleID, source: player.source) {
                if track.isPlaying { return track }
                pausedTrack = pausedTrack ?? track
            }
        }
        return pausedTrack
    }

    private static func isAppRunning(bundleID: String) -> Bool {
        return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private static func automationStatus(bundleID: String) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)
    }

    private static func runAppleScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private static func queryMediaPlayer(bundleID: String, source: MediaSource) -> SpotifyTrackInfo? {
        guard isAppRunning(bundleID: bundleID) else { return nil }
        let script = """
        tell application id "\(bundleID)"
            set playbackStatus to (player state as string)
            if playbackStatus is "stopped" then
                return ""
            end if
            return playbackStatus & "||" & (name of current track) & "||" & (artist of current track) & "||" & (album of current track)
        end tell
        """
        return SpotifyTrackInfo.fromAppleScriptOutput(runAppleScript(script)?.stringValue ?? "", source: source)
    }

    private static let youtubeMusicMetadataScript = """
    (() => {
        if (location.origin !== "https://music.youtube.com") return "";
        const session = navigator.mediaSession;
        const player = document.querySelector("ytmusic-player-bar");
        const elements = Array.from(document.querySelectorAll("audio, video"));
        const media = elements.filter(element => element.currentSrc);
        const playing = media.some(element => !element.paused && !element.ended);
        const paused = media.some(element => !element.ended && element.currentTime > 0);
        const state = media.length
            ? (playing ? "playing" : paused ? "paused" : "idle")
            : (session?.playbackState || "idle");
        return JSON.stringify({
            state: state === "none" ? "idle" : state,
            title: session?.metadata?.title || player?.querySelector(".title")?.textContent,
            artist: session?.metadata?.artist || player?.querySelector(".byline a")?.textContent,
            album: session?.metadata?.album
        });
    })()
    """

    static func browserTrackScript(bundleID: String, isSafari: Bool) -> String {
        let javascript = youtubeMusicMetadataScript.replacingOccurrences(of: "\"", with: "\\\"")
        let readPlayer = isSafari
            ? "do JavaScript \"\(javascript)\" in playerTab"
            : "execute playerTab javascript \"\(javascript)\""
        let titleProperty = isSafari ? "name" : "title"
        let currentTabProperty = isSafari ? "current tab" : "active tab"

        return """
        set matchingTabs to {}
        with timeout of 3 seconds
            tell application id "\(bundleID)"
                set candidateTabs to {}
                try
                    set end of candidateTabs to get \(currentTabProperty) of front window
                end try
                repeat with browserWindow in windows
                    set candidateTabs to candidateTabs & (get tabs of browserWindow)
                end repeat
                repeat with tabReference in candidateTabs
                    try
                        set playerTab to contents of tabReference
                        set tabURL to URL of playerTab as text
                        set musicTab to tabURL starts with "https://music.youtube.com/"
                        if musicTab or tabURL starts with "https://www.youtube.com/watch?" or tabURL starts with "https://youtube.com/watch?" or tabURL starts with "https://m.youtube.com/watch?" then
                            set tabTitle to \(titleProperty) of playerTab as text
                            set playerJSON to ""
                            if musicTab then
                                try
                                    set playerJSON to \(readPlayer)
                                end try
                            end if
                            set end of matchingTabs to {tabTitle, tabURL, playerJSON}
                        end if
                    end try
                end repeat
            end tell
        end timeout
        return matchingTabs
        """
    }

    private static func queryBrowserYouTube(withAutomationStatus requiredStatus: OSStatus) -> SpotifyTrackInfo? {
        let browsers: [(bundleID: String, isSafari: Bool)] = [
            ("com.apple.Safari", true),
            ("com.google.Chrome", false),
            ("com.brave.Browser", false),
            ("company.thebrowser.Browser", false),
            ("com.microsoft.edgemac", false)
        ]

        var musicTab: SpotifyTrackInfo?
        var videoTab: SpotifyTrackInfo?
        var pausedMusic: SpotifyTrackInfo?
        for browser in browsers where isAppRunning(bundleID: browser.bundleID) {
            guard automationStatus(bundleID: browser.bundleID) == requiredStatus else { continue }
            let script = browserTrackScript(bundleID: browser.bundleID, isSafari: browser.isSafari)
            guard let tabs = runAppleScript(script), tabs.numberOfItems > 0 else { continue }
            for index in 1...tabs.numberOfItems {
                guard let tab = tabs.atIndex(index),
                      let title = tab.atIndex(1)?.stringValue,
                      let url = tab.atIndex(2)?.stringValue else { continue }
                let playerJSON = tab.atIndex(3)?.stringValue ?? ""
                guard let track = SpotifyTrackInfo.fromYouTubeTab(title: title, url: url, playbackJSON: playerJSON) else { continue }
                if track.source == .youtube {
                    videoTab = videoTab ?? track
                } else if playerJSON.isEmpty {
                    musicTab = musicTab ?? track
                } else if track.isPlaying {
                    return track
                } else {
                    pausedMusic = pausedMusic ?? track
                }
            }
        }
        return musicTab ?? videoTab ?? pausedMusic
    }
}

/// Frosted glass capsule pill showing the active media app icon, full track title, and artist.
public final class SpotifyGlassPillView: NSView {
    let glassSurface = OpticalGlassView(frame: .zero)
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
        glassSurface.frame = bounds
        glassSurface.autoresizingMask = [.width, .height]
        addSubview(glassSurface)

        contentLayer.contentsGravity = .resizeAspect
        glassSurface.addForegroundLayer(contentLayer)
    }

    public func configure(theme: GlassTheme, fontSize: CGFloat) {
        guard self.theme != theme || self.fontSize != fontSize else { return }
        self.theme = theme
        self.fontSize = fontSize
        glassSurface.configure(theme: theme)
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
        let iconSize: CGFloat
    }

    private func resolveLayout(for track: SpotifyTrackInfo, maxWidth: CGFloat) -> ResolvedLayout {
        let clampedMaxW = max(240.0, maxWidth)
        let padLeft: CGFloat = 11.0
        let iconSize: CGFloat = 20.0
        let leadingTextX = padLeft + iconSize + 9.0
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
                let w = max(188.0, ceil(measured.width) + chromeW)
                let h = max(36.0, ceil(measured.height) + 14.0)
                return ResolvedLayout(
                    size: NSSize(width: w, height: h),
                    text: singleStr,
                    textSize: measured,
                    effectiveFontSize: candidate,
                    trailingReserve: pausedReserve,
                    leadingTextX: leadingTextX,
                    iconSize: iconSize
                )
            }
        }

        // Fall back to clean wrapping so the full title & vocalist are never truncated.
        let availTextW = max(120.0, clampedMaxW - chromeW)
        let wrappedStr = makeWrappedSummary(for: track, size: minSingleLineFont)
        let boundsRect = wrappedStr.boundingRect(
            with: NSSize(width: availTextW, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin]
        )
        let measured = NSSize(width: ceil(boundsRect.width), height: ceil(boundsRect.height))
        let w = min(clampedMaxW, max(204.0, measured.width + chromeW))
        let h = max(38.0, measured.height + 16.0)
        return ResolvedLayout(
            size: NSSize(width: w, height: h),
            text: wrappedStr,
            textSize: measured,
            effectiveFontSize: minSingleLineFont,
            trailingReserve: pausedReserve,
            leadingTextX: leadingTextX,
            iconSize: iconSize
        )
    }

    public func preferredSize(maxWidth: CGFloat) -> NSSize {
        guard let track = track else {
            return NSSize(width: 220, height: 36.0)
        }
        return resolveLayout(for: track, maxWidth: maxWidth).size
    }

    public override func layout() {
        super.layout()
        glassSurface.radius = bounds.height * 0.5
        redrawContent()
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

    private static func loadBundledIcon(named resourceName: String) -> NSImage? {
        for bundle in [Bundle(for: SpotifyGlassPillView.self), Bundle.main] {
            if let url = bundle.url(forResource: resourceName, withExtension: "png"),
               let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }

    private func drawAppIcon(for source: MediaSource, in rect: NSRect, isPlaying: Bool) {
        NSGraphicsContext.saveGraphicsState()
        let cornerRadius = floor(rect.width * 0.27)
        let clipPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        clipPath.addClip()

        let alpha: CGFloat = isPlaying ? 1.0 : 0.72
        let bundledName: String? = (source == .spotify) ? "spotify-icon" : (source == .appleMusic ? "music-icon" : nil)

        if let name = bundledName, let img = Self.loadBundledIcon(named: name) {
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
        } else {
            drawVectorBadge(for: source, in: rect, alpha: alpha)
        }

        NSGraphicsContext.restoreGraphicsState()

        NSColor(white: 1.0, alpha: isPlaying ? 0.24 : 0.14).setStroke()
        let ring = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: cornerRadius, yRadius: cornerRadius)
        ring.lineWidth = 0.7
        ring.stroke()
    }

    private func drawVectorBadge(for source: MediaSource, in rect: NSRect, alpha: CGFloat) {
        switch source {
        case .spotify:
            NSColor(calibratedRed: 0.11, green: 0.73, blue: 0.33, alpha: alpha).setFill()
            NSBezierPath(rect: rect).fill()

            NSColor(white: 0.08, alpha: alpha).setStroke()
            let arcs: [(CGFloat, CGFloat)] = [(0.62, 0.26), (0.48, 0.22), (0.35, 0.18)]
            for (yRatio, halfSpan) in arcs {
                let p = NSBezierPath()
                p.lineCapStyle = .round
                p.lineWidth = max(1.3, rect.width * 0.09)
                let y = rect.minY + rect.height * yRatio
                let x0 = rect.midX - rect.width * halfSpan
                let x1 = rect.midX + rect.width * halfSpan
                p.move(to: NSPoint(x: x0, y: y - 0.5))
                p.curve(
                    to: NSPoint(x: x1, y: y - 1.2),
                    controlPoint1: NSPoint(x: rect.midX - rect.width * (halfSpan * 0.3), y: y + 1.5),
                    controlPoint2: NSPoint(x: rect.midX + rect.width * (halfSpan * 0.35), y: y + 1.1)
                )
                p.stroke()
            }

        case .youtube, .youtubeMusic:
            NSColor(calibratedRed: 0.96, green: 0.05, blue: 0.14, alpha: alpha).setFill()
            let inset: CGFloat
            if source == .youtubeMusic {
                NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
                NSColor(white: 1, alpha: alpha).setStroke()
                let disc = NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.19, dy: rect.height * 0.19))
                disc.lineWidth = 1
                disc.stroke()
                inset = 0.37
            } else {
                NSBezierPath(rect: rect).fill()
                inset = 0.31
            }

            NSColor(white: 1.0, alpha: alpha).setFill()
            let tri = NSBezierPath()
            let r = rect.insetBy(dx: rect.width * inset, dy: rect.height * (inset - 0.03))
            tri.move(to: NSPoint(x: r.minX + 0.5, y: r.minY))
            tri.line(to: NSPoint(x: r.minX + 0.5, y: r.maxY))
            tri.line(to: NSPoint(x: r.maxX + 0.5, y: r.midY))
            tri.close()
            tri.fill()

        case .appleMusic:
            NSColor(calibratedRed: 0.98, green: 0.22, blue: 0.36, alpha: alpha).setFill()
            NSBezierPath(rect: rect).fill()

            NSColor(white: 1.0, alpha: alpha).setFill()
            NSColor(white: 1.0, alpha: alpha).setStroke()
            let stemX = rect.midX - rect.width * 0.08
            let headR = rect.width * 0.14
            NSBezierPath(ovalIn: NSRect(x: stemX - headR, y: rect.minY + rect.height * 0.22, width: headR * 1.4, height: headR * 1.1)).fill()
            let stem = NSBezierPath()
            stem.lineWidth = max(1.4, rect.width * 0.09)
            stem.lineCapStyle = .round
            stem.move(to: NSPoint(x: stemX + headR * 0.25, y: rect.minY + rect.height * 0.28))
            stem.line(to: NSPoint(x: stemX + headR * 0.25, y: rect.maxY - rect.height * 0.24))
            stem.line(to: NSPoint(x: rect.midX + rect.width * 0.22, y: rect.maxY - rect.height * 0.30))
            stem.stroke()
        }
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

        let iconRect = NSRect(
            x: 11.0,
            y: (bounds.height - resolved.iconSize) * 0.5,
            width: resolved.iconSize,
            height: resolved.iconSize
        )
        drawAppIcon(for: track.source, in: iconRect, isPlaying: track.isPlaying)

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
