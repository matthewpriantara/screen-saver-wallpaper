import AppKit
import Foundation
import QuartzCore

private func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if actual != expected {
        fputs("FAIL [\(file):\(line)] \(message): expected \(expected), got \(actual)\n", stderr)
        exit(1)
    }
}

private func assertTrue(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition {
        fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
        exit(1)
    }
}

@main
struct GlassFlipClockTestRunner {
    static func main() {
        testTimeFormatting12HourAnd24Hour()
        testSettingsPersistenceRoundtrip()
        testLayoutMetricsScaling()
        testDigitTransitions()
        testSpotifyNotificationParsing()
        testYouTubeMusicPlayback()
        print("ALL UNIT TESTS PASSED")
    }

    static func testTimeFormatting12HourAnd24Hour() {
        var cal = Calendar(identifier: .gregorian)
        let utc = TimeZone(secondsFromGMT: 0)!
        cal.timeZone = utc

        // Midnight: 00:05:09
        let midnight = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 0, minute: 5, second: 9))!
        let snap12 = TimeSnapshot.from(date: midnight, use24Hour: false, calendar: cal, timeZone: utc, applySyncLead: false)
        assertEqual(snap12.hourText, "12", "12h midnight hour")
        assertEqual(snap12.minuteText, "05", "midnight minute")
        assertEqual(snap12.secondText, "09", "midnight second")
        assertEqual(snap12.periodText, "AM", "midnight period")
        assertEqual(snap12.dateText, "Sat, Nov 28", "date text")

        let snap24 = TimeSnapshot.from(date: midnight, use24Hour: true, calendar: cal, timeZone: utc, applySyncLead: false)
        assertEqual(snap24.hourText, "00", "24h midnight hour")
        assertEqual(snap24.periodText, nil, "24h mode omits AM/PM")

        // Afternoon: 15:42:59
        let afternoon = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 15, minute: 42, second: 59))!
        let pm12 = TimeSnapshot.from(date: afternoon, use24Hour: false, calendar: cal, timeZone: utc, applySyncLead: false)
        assertEqual(pm12.hourText, "03", "12h afternoon hour")
        assertEqual(pm12.periodText, "PM", "afternoon period")

        // Noon: 12:00:00
        let noon = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12, minute: 0, second: 0))!
        let noon12 = TimeSnapshot.from(date: noon, use24Hour: false, calendar: cal, timeZone: utc, applySyncLead: false)
        assertEqual(noon12.hourText, "12", "12h noon hour")
        assertEqual(noon12.periodText, "PM", "noon period")
    }

    static func testSettingsPersistenceRoundtrip() {
        let suite = "com.matthewpriantara.glassflipclock.tests.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        ud.removePersistentDomain(forName: suite)

        let settings = ClockSettings(defaults: ud)
        assertEqual(settings.use24Hour, false, "default 12h")
        assertEqual(settings.showSeconds, true, "default showSeconds")
        assertEqual(settings.showSpotifyNowPlaying, true, "default showSpotifyNowPlaying")
        assertEqual(settings.theme, .clearFrost, "default theme")
        assertEqual(settings.transitionStyle, .depthSlide, "default transitionStyle")
        assertEqual(settings.backgroundMode, .softBlur, "default soft blur background")

        settings.use24Hour = true
        settings.showSeconds = false
        settings.showDate = false
        settings.showSpotifyNowPlaying = false
        settings.theme = .obsidianSmoke
        settings.transitionStyle = .softDissolve
        settings.backgroundMode = .sharp
        settings.signatureText = "Focus Mode"
        settings.customWallpaperData = Data([0x01, 0x02, 0x03])
        settings.save()

        let reloaded = ClockSettings(defaults: ud)
        assertEqual(reloaded.use24Hour, true, "persisted use24Hour")
        assertEqual(reloaded.showSeconds, false, "persisted showSeconds")
        assertEqual(reloaded.showDate, false, "persisted showDate")
        assertEqual(reloaded.showSpotifyNowPlaying, false, "persisted showSpotifyNowPlaying")
        assertEqual(reloaded.theme, .obsidianSmoke, "persisted theme")
        assertEqual(reloaded.transitionStyle, .softDissolve, "persisted transitionStyle")
        assertEqual(reloaded.backgroundMode, .sharp, "persisted backgroundMode")
        assertEqual(reloaded.signatureText, "Focus Mode", "persisted signature")
        assertEqual(reloaded.customWallpaperData, Data([0x01, 0x02, 0x03]), "persisted wallpaper bytes")

        ud.removePersistentDomain(forName: suite)
    }

    static func testLayoutMetricsScaling() {
        let threeCard = ClockLayoutMetrics.compute(containerSize: CGSize(width: 1470, height: 980), showSeconds: true)
        let twoCard = ClockLayoutMetrics.compute(containerSize: CGSize(width: 1470, height: 980), showSeconds: false)
        assertTrue(threeCard.cardSize.width > 200, "3-card size fits 1470px width comfortably")
        assertTrue(threeCard.totalWidth <= 1470 * 0.80, "3-card total width bounded")
        assertTrue(twoCard.cardSize.width >= threeCard.cardSize.width, "2-card layout can use larger cards")

        let previewCard = ClockLayoutMetrics.compute(containerSize: CGSize(width: 280, height: 170), showSeconds: true)
        assertTrue(previewCard.totalWidth <= 280, "mini preview fits bounds")
        assertTrue(previewCard.digitFontSize > 16, "mini preview digit font legible")
    }

    static func testDigitTransitions() {
        for style in ClockTransitionStyle.allCases {
            let card = GlassFlipCardView(frame: NSRect(x: 0, y: 0, width: 240, height: 194))
            card.applyLayout(theme: .clearFrost, digitFontSize: 130, cornerRadius: 38, transitionStyle: style)
            card.setText("38", period: nil, animated: false)

            let host = card.subviews.last?.layer
            func animatedLayers() -> [CALayer] {
                (host?.sublayers ?? []).filter { $0.animation(forKey: "digitTransition") != nil }
            }

            let initialLayerCount = host?.sublayers?.count
            card.setText("39", period: nil, animated: true)
            assertEqual(animatedLayers().count, 2, "\(style) animates only the changed digit")

            card.setText("40", period: nil, animated: true)
            let rollover = animatedLayers()
            assertEqual(rollover.count, 4, "\(style) handles both digits changing during an animation")
            assertEqual(rollover.filter { $0.opacity == 0 }.count, 2, "\(style) outgoing digits are hidden by the model state")

            card.setText("40", period: nil, animated: false)
            assertTrue(animatedLayers().isEmpty, "\(style) can settle an interrupted transition immediately")
            assertEqual(host?.sublayers?.count, initialLayerCount, "\(style) reuses digit layers across ticks")
        }
    }

    static func testSpotifyNotificationParsing() {
        let playing = SpotifyTrackInfo.fromNotificationUserInfo([
            "Name": "Midnight City",
            "Artist": "M83",
            "Album": "Hurry Up",
            "Player State": "Playing"
        ])
        assertEqual(playing, SpotifyTrackInfo(source: .spotify, title: "Midnight City", artist: "M83", album: "Hurry Up", isPlaying: true), "playing track parsed")
        if let roundtrip = playing?.toNotificationUserInfo() {
            assertEqual(SpotifyTrackInfo.fromNotificationUserInfo(roundtrip), playing, "track notification payload roundtrips")
        }

        let yt = SpotifyTrackInfo.fromYouTubeTab(title: "(2) Fly-day Chinatown (Live at Tokyo Dome) - Yasuha - YouTube", url: "https://www.youtube.com/watch?v=abc123")
        assertEqual(yt, SpotifyTrackInfo(source: .youtube, title: "Fly-day Chinatown (Live at Tokyo Dome) - Yasuha", artist: "YouTube", album: "", isPlaying: true), "YouTube tab title preserves full title & strips prefix/suffix")
        if let ytPayload = yt?.toNotificationUserInfo() {
            assertEqual(SpotifyTrackInfo.fromNotificationUserInfo(ytPayload), yt, "YouTube notification payload roundtrips source")
        }

        let paused = SpotifyTrackInfo.fromNotificationUserInfo([
            "Name": "Baby - 80s Remix",
            "Artist": "Michael Blue",
            "Player State": "Paused"
        ])
        assertEqual(paused?.isPlaying, false, "paused state parsed")

        let stopped = SpotifyTrackInfo.fromNotificationUserInfo([
            "Name": "Baby",
            "Player State": "Stopped"
        ])
        assertEqual(stopped, nil, "stopped state clears track")

        let pill = SpotifyGlassPillView(frame: .zero)
        pill.configure(theme: .clearFrost, fontSize: 14)
        pill.setTrack(SpotifyTrackInfo(
            title: "Bohemian Rhapsody - Remastered 2011 Live Version",
            artist: "Queen & The Royal Philharmonic Orchestra",
            album: "",
            isPlaying: true
        ))
        let compactSize = pill.preferredSize(maxWidth: 420)
        assertTrue(compactSize.width <= 420, "pill fits inside maxWidth")
        assertTrue(compactSize.height >= 40, "long track wraps cleanly without truncation")
    }

    static func testYouTubeMusicPlayback() {
        let url = "https://music.youtube.com/watch?v=sample"
        let fallback = SpotifyTrackInfo.fromYouTubeTab(title: "Midnight Transit - YouTube Music", url: url)
        assertEqual(
            fallback,
            SpotifyTrackInfo(source: .youtubeMusic, title: "Midnight Transit", artist: "YouTube Music", album: "", isPlaying: true),
            "YouTube Music has a distinct source even with tab title only"
        )

        let metadata = #"{"state":"playing","title":"Midnight || Transit","artist":"Northbound","album":"Evening Lines"}"#
        let playing = SpotifyTrackInfo.fromYouTubeTab(title: "YouTube Music", url: "https://music.youtube.com/", playbackJSON: metadata)
        assertEqual(
            playing,
            SpotifyTrackInfo(source: .youtubeMusic, title: "Midnight || Transit", artist: "Northbound", album: "Evening Lines", isPlaying: true),
            "player metadata wins even when listening from the home page"
        )
        if let payload = playing?.toNotificationUserInfo() {
            assertEqual(SpotifyTrackInfo.fromNotificationUserInfo(payload), playing, "YouTube Music relay preserves metadata and source")
        }

        let paused = SpotifyTrackInfo.fromYouTubeTab(
            title: "Midnight Transit - YouTube Music", url: url, playbackJSON: #"{"state":"paused"}"#
        )
        assertEqual(paused?.isPlaying, false, "player pause reaches the pill")
        let idle = SpotifyTrackInfo.fromYouTubeTab(
            title: "Midnight Transit - YouTube Music", url: url, playbackJSON: #"{"state":"idle"}"#
        )
        assertEqual(idle, nil, "an idle player does not display stale tab metadata")
        assertEqual(
            SpotifyTrackInfo.fromYouTubeTab(title: "YouTube Music", url: "https://music.youtube.com/"),
            nil,
            "the landing page is not a track"
        )
        assertEqual(
            SpotifyTrackInfo.fromYouTubeTab(title: "Example", url: "https://example.org/?next=music.youtube.com"),
            nil,
            "only YouTube hosts are accepted"
        )
    }
}
