import AppKit
import Foundation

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
        testSpotifyNotificationParsing()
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
}
