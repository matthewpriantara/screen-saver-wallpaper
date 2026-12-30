import AppKit
import Foundation
import ScreenSaver

private final class PreviewAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var saverView: GlassFlipClockView?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "GlassFlipClock Preview"
        win.center()

        guard let saver = GlassFlipClockView(frame: frame, isPreview: false) else {
            NSApp.terminate(nil)
            return
        }
        saver.autoresizingMask = [.width, .height]
        win.contentView = saver
        self.window = win
        self.saverView = saver

        // Add subtle floating Configure button in bottom-right of preview window
        let configBtn = NSButton(title: "Configure...", target: self, action: #selector(openConfig))
        configBtn.bezelStyle = .rounded
        configBtn.translatesAutoresizingMaskIntoConstraints = false
        saver.addSubview(configBtn)
        NSLayoutConstraint.activate([
            configBtn.trailingAnchor.constraint(equalTo: saver.trailingAnchor, constant: -20),
            configBtn.bottomAnchor.constraint(equalTo: saver.bottomAnchor, constant: -20)
        ])

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        saver.startAnimation()

        timer = Timer.scheduledTimer(withTimeInterval: saver.animationTimeInterval, repeats: true) { [weak saver] _ in
            saver?.animateOneFrame()
        }
    }

    @objc private func openConfig() {
        guard let win = window, let sheet = saverView?.configureSheet else { return }
        win.beginSheet(sheet, completionHandler: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
struct PreviewRunnerMain {
    static func main() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--verify-bundle"), idx + 1 < args.count {
            let bundlePath = args[idx + 1]
            exit(verifyBundle(at: bundlePath))
        }
        if let idx = args.firstIndex(of: "--render-test"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            exit(renderSnapshot(to: outPath))
        }
        if args.contains("--lock-with-now-playing") || args.contains("--lock-with-spotify") {
            exit(launchScreenSaverWithNowPlayingSync())
        }
        if args.contains("--print-spotify-sync") {
            let track = SpotifyPlaybackMonitor.fetchCurrentTrackUnsandboxed()
            print("SpotifySyncProbe:", track?.toNotificationUserInfo() ?? [:])
            exit(0)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = PreviewAppDelegate()
        app.delegate = delegate
        app.run()
    }

    static func launchScreenSaverWithNowPlayingSync() -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)

        let track = SpotifyPlaybackMonitor.fetchCurrentTrackUnsandboxed()
        let engineURL = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true

        NSWorkspace.shared.openApplication(at: engineURL, configuration: config) { _, err in
            if let err = err {
                fputs("Failed to launch ScreenSaverEngine: \(err)\n", stderr)
            }
        }

        if let payload = track?.toNotificationUserInfo() {
            let dnc = DistributedNotificationCenter.default()
            for delay in [0.5, 1.3, 2.3] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    dnc.postNotificationName(
                        SpotifyPlaybackMonitor.syncNotification,
                        object: nil,
                        userInfo: payload,
                        deliverImmediately: true
                    )
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(2.6))
        } else {
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        }
        return 0
    }

    static func verifyBundle(at path: String) -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)

        guard let bundle = Bundle(path: path) else {
            fputs("Bundle load failed at \(path)\n", stderr)
            return 1
        }
        guard bundle.load() else {
            fputs("Bundle.load() returned false at \(path)\n", stderr)
            return 1
        }
        guard let principal = bundle.principalClass as? ScreenSaverView.Type else {
            fputs("principalClass is missing or not a ScreenSaverView subclass\n", stderr)
            return 1
        }
        let rect = NSRect(x: 0, y: 0, width: 1280, height: 800)
        guard let view = principal.init(frame: rect, isPreview: false) else {
            fputs("Failed to instantiate principalClass view\n", stderr)
            return 1
        }
        guard view.hasConfigureSheet, view.configureSheet != nil else {
            fputs("Configure sheet verification failed\n", stderr)
            return 1
        }
        print("Verified bundle principalClass=\(NSStringFromClass(principal)) configureSheet=OK")
        return 0
    }

    static func renderSnapshot(to outputPath: String) -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)

        let size = NSSize(width: 1440, height: 900)
        let rect = NSRect(origin: .zero, size: size)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        guard let saver = GlassFlipClockView(frame: rect, isPreview: false) else {
            fputs("Failed to instantiate GlassFlipClockView\n", stderr)
            return 1
        }
        win.contentView = saver
        saver.layoutSubtreeIfNeeded()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let sampleDate = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 21, minute: 45, second: 38)) ?? Date()
        saver.updateClock(for: sampleDate, animated: false)
        let sampleTrack: SpotifyTrackInfo
        if CommandLine.arguments.contains("--youtube-music") {
            sampleTrack = SpotifyTrackInfo(
                source: .youtubeMusic,
                title: "Midnight Transit",
                artist: "Northbound",
                album: "",
                isPlaying: true
            )
        } else if CommandLine.arguments.contains("--youtube") {
            sampleTrack = SpotifyTrackInfo(
                source: .youtube,
                title: "Fly-day Chinatown (Live at Nippon Budokan) - Yasuha",
                artist: "YouTube",
                album: "",
                isPlaying: true
            )
        } else {
            sampleTrack = SpotifyTrackInfo(
                source: .spotify,
                title: "Fly-day Chinatown (2024 Acoustic Mix)",
                artist: "Yasuha & City Pop Ensemble",
                album: "",
                isPlaying: true
            )
        }
        saver.updateNowPlaying(sampleTrack)
        saver.layoutSubtreeIfNeeded()

        guard let rep = saver.bitmapImageRepForCachingDisplay(in: rect) else {
            fputs("Failed to allocate cacheDisplay bitmap rep\n", stderr)
            return 1
        }
        saver.cacheDisplay(in: rect, to: rep)

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode PNG\n", stderr)
            return 1
        }
        do {
            try pngData.write(to: URL(fileURLWithPath: outputPath))
            print("Rendered snapshot to \(outputPath)")
            return 0
        } catch {
            fputs("Failed writing PNG: \(error)\n", stderr)
            return 1
        }
    }
}
