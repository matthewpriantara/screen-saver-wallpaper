import AppKit
import ScreenSaver

/// Visual glassmorphism presets for the 3D flip clock cards.
public enum GlassTheme: Int, CaseIterable {
    case clearFrost = 0
    case obsidianSmoke = 1
    case warmAmber = 2
    case oceanTint = 3

    public var displayName: String {
        switch self {
        case .clearFrost: return "Clear Frost"
        case .obsidianSmoke: return "Obsidian Smoke"
        case .warmAmber: return "Warm Amber"
        case .oceanTint: return "Ocean Glass"
        }
    }

    public var topGlassColor: NSColor {
        switch self {
        case .clearFrost: return NSColor(white: 1.0, alpha: 0.25)
        case .obsidianSmoke: return NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.72)
        case .warmAmber: return NSColor(calibratedRed: 0.24, green: 0.16, blue: 0.08, alpha: 0.62)
        case .oceanTint: return NSColor(calibratedRed: 0.07, green: 0.19, blue: 0.34, alpha: 0.60)
        }
    }

    public var bottomGlassColor: NSColor {
        switch self {
        case .clearFrost: return NSColor(white: 1.0, alpha: 0.10)
        case .obsidianSmoke: return NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.08, alpha: 0.54)
        case .warmAmber: return NSColor(calibratedRed: 0.12, green: 0.08, blue: 0.04, alpha: 0.44)
        case .oceanTint: return NSColor(calibratedRed: 0.04, green: 0.10, blue: 0.20, alpha: 0.42)
        }
    }

    public var borderHighlightColor: NSColor {
        switch self {
        case .clearFrost: return NSColor(white: 1.0, alpha: 0.52)
        case .obsidianSmoke: return NSColor(white: 1.0, alpha: 0.26)
        case .warmAmber: return NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.68, alpha: 0.38)
        case .oceanTint: return NSColor(calibratedRed: 0.65, green: 0.88, blue: 1.0, alpha: 0.42)
        }
    }

    public var digitColor: NSColor {
        switch self {
        case .clearFrost: return NSColor(white: 0.99, alpha: 0.96)
        case .obsidianSmoke: return NSColor(white: 0.96, alpha: 0.96)
        case .warmAmber: return NSColor(calibratedRed: 1.0, green: 0.95, blue: 0.86, alpha: 0.96)
        case .oceanTint: return NSColor(calibratedRed: 0.93, green: 0.98, blue: 1.0, alpha: 0.96)
        }
    }

    public var secondaryTextColor: NSColor {
        return digitColor.withAlphaComponent(0.78)
    }

    public var hingeColor: NSColor {
        switch self {
        case .clearFrost: return NSColor(white: 0.0, alpha: 0.28)
        case .obsidianSmoke: return NSColor(white: 0.0, alpha: 0.55)
        case .warmAmber: return NSColor(white: 0.0, alpha: 0.42)
        case .oceanTint: return NSColor(white: 0.0, alpha: 0.40)
        }
    }
}

/// How the active desktop wallpaper background is presented behind the glass clock.
public enum BackgroundMode: Int, CaseIterable {
    case sharp = 0
    case softBlur = 1
    case darkDimmed = 2

    public var displayName: String {
        switch self {
        case .sharp: return "Wallpaper (Sharp)"
        case .softBlur: return "Wallpaper (Soft Blur)"
        case .darkDimmed: return "Wallpaper (Dark Dimmed)"
        }
    }
}

/// Seamless digit transition style used inside the 3D glass clock cards.
public enum ClockTransitionStyle: Int, CaseIterable {
    case depthSlide = 0
    case softDissolve = 1
    case subtleTilt = 2

    public var displayName: String {
        switch self {
        case .depthSlide: return "Depth Slide (Elegant)"
        case .softDissolve: return "Soft Dissolve"
        case .subtleTilt: return "Subtle 3D Tilt"
        }
    }
}

/// Persisted user preferences for the screen saver.
public final class ClockSettings {
    public static let moduleName = "com.matthewpriantara.glassflipclock"
    public static let didChangeNotification = Notification.Name("GlassFlipClockSettingsDidChange")

    private enum Keys {
        static let use24Hour = "use24Hour"
        static let showSeconds = "showSeconds"
        static let showDate = "showDate"
        static let showSpotifyNowPlaying = "showSpotifyNowPlaying"
        static let theme = "theme"
        static let transitionStyle = "transitionStyle"
        static let backgroundMode = "backgroundMode"
        static let signatureText = "signatureText"
        static let customWallpaperData = "customWallpaperData"
    }

    private let defaults: UserDefaults

    public var use24Hour: Bool
    public var showSeconds: Bool
    public var showDate: Bool
    public var showSpotifyNowPlaying: Bool
    public var theme: GlassTheme
    public var transitionStyle: ClockTransitionStyle
    public var backgroundMode: BackgroundMode
    public var signatureText: String
    public var customWallpaperData: Data?

    public static func makeModuleDefaults() -> UserDefaults {
        return ScreenSaverDefaults(forModuleWithName: moduleName) ?? UserDefaults.standard
    }

    public init(defaults: UserDefaults = ClockSettings.makeModuleDefaults()) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.use24Hour: false,
            Keys.showSeconds: true,
            Keys.showDate: true,
            Keys.showSpotifyNowPlaying: true,
            Keys.theme: GlassTheme.clearFrost.rawValue,
            Keys.transitionStyle: ClockTransitionStyle.depthSlide.rawValue,
            Keys.backgroundMode: BackgroundMode.softBlur.rawValue,
            Keys.signatureText: ""
        ])

        self.use24Hour = defaults.bool(forKey: Keys.use24Hour)
        self.showSeconds = defaults.bool(forKey: Keys.showSeconds)
        self.showDate = defaults.bool(forKey: Keys.showDate)
        self.showSpotifyNowPlaying = defaults.bool(forKey: Keys.showSpotifyNowPlaying)
        self.theme = GlassTheme(rawValue: defaults.integer(forKey: Keys.theme)) ?? .clearFrost
        self.transitionStyle = ClockTransitionStyle(rawValue: defaults.integer(forKey: Keys.transitionStyle)) ?? .depthSlide
        self.backgroundMode = BackgroundMode(rawValue: defaults.integer(forKey: Keys.backgroundMode)) ?? .softBlur
        self.signatureText = defaults.string(forKey: Keys.signatureText) ?? ""
        self.customWallpaperData = defaults.data(forKey: Keys.customWallpaperData)
    }

    public func reload() {
        defaults.synchronize()
        self.use24Hour = defaults.bool(forKey: Keys.use24Hour)
        self.showSeconds = defaults.bool(forKey: Keys.showSeconds)
        self.showDate = defaults.bool(forKey: Keys.showDate)
        self.showSpotifyNowPlaying = defaults.bool(forKey: Keys.showSpotifyNowPlaying)
        self.theme = GlassTheme(rawValue: defaults.integer(forKey: Keys.theme)) ?? .clearFrost
        self.transitionStyle = ClockTransitionStyle(rawValue: defaults.integer(forKey: Keys.transitionStyle)) ?? .depthSlide
        self.backgroundMode = BackgroundMode(rawValue: defaults.integer(forKey: Keys.backgroundMode)) ?? .softBlur
        self.signatureText = defaults.string(forKey: Keys.signatureText) ?? ""
        self.customWallpaperData = defaults.data(forKey: Keys.customWallpaperData)
    }

    public func save() {
        defaults.set(use24Hour, forKey: Keys.use24Hour)
        defaults.set(showSeconds, forKey: Keys.showSeconds)
        defaults.set(showDate, forKey: Keys.showDate)
        defaults.set(showSpotifyNowPlaying, forKey: Keys.showSpotifyNowPlaying)
        defaults.set(theme.rawValue, forKey: Keys.theme)
        defaults.set(transitionStyle.rawValue, forKey: Keys.transitionStyle)
        defaults.set(backgroundMode.rawValue, forKey: Keys.backgroundMode)
        defaults.set(signatureText, forKey: Keys.signatureText)
        if let data = customWallpaperData {
            defaults.set(data, forKey: Keys.customWallpaperData)
        } else {
            defaults.removeObject(forKey: Keys.customWallpaperData)
        }
        defaults.synchronize()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}

/// Formatted time components used by the clock view.
public struct TimeSnapshot: Equatable {
    public let hourText: String
    public let minuteText: String
    public let secondText: String
    public let periodText: String?
    public let dateText: String

    /// Computes formatted clock components from `date`, adding a slight +0.25s lead when
    /// `applySyncLead` is true so timer jitter does not lag across second boundaries.
    public static func from(
        date: Date,
        use24Hour: Bool,
        calendar: Calendar = Calendar(identifier: .gregorian),
        timeZone: TimeZone = .current,
        locale: Locale = Locale(identifier: "en_US_POSIX"),
        applySyncLead: Bool = true
    ) -> TimeSnapshot {
        var cal = calendar
        cal.timeZone = timeZone
        let effectiveDate = applySyncLead ? date.addingTimeInterval(0.25) : date
        let comps = cal.dateComponents([.hour, .minute, .second], from: effectiveDate)
        let rawHour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let second = comps.second ?? 0

        let hourText: String
        let periodText: String?
        if use24Hour {
            hourText = String(format: "%02d", rawHour)
            periodText = nil
        } else {
            let h12 = rawHour % 12 == 0 ? 12 : rawHour % 12
            hourText = String(format: "%02d", h12)
            periodText = rawHour < 12 ? "AM" : "PM"
        }

        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.timeZone = timeZone
        formatter.locale = locale
        formatter.dateFormat = "EEE, MMM d"

        return TimeSnapshot(
            hourText: hourText,
            minuteText: String(format: "%02d", minute),
            secondText: String(format: "%02d", second),
            periodText: periodText,
            dateText: formatter.string(from: effectiveDate)
        )
    }
}

/// Pure geometry helper for sizing 2-card (HH:MM) and 3-card (HH:MM:SS) glass flip layouts.
public struct ClockLayoutMetrics: Equatable {
    public let cardSize: CGSize
    public let cardSpacing: CGFloat
    public let totalWidth: CGFloat
    public let digitFontSize: CGFloat
    public let dateFontSize: CGFloat
    public let cornerRadius: CGFloat

    public static func compute(containerSize: CGSize, showSeconds: Bool) -> ClockLayoutMetrics {
        let count: CGFloat = showSeconds ? 3.0 : 2.0
        let safeW = max(containerSize.width, 160)
        let safeH = max(containerSize.height, 100)

        let maxGroupWidth = safeW * (showSeconds ? 0.78 : 0.64)
        let spacingRatio: CGFloat = 0.08
        let maxCardFromWidth = maxGroupWidth / (count + (count - 1.0) * spacingRatio)
        let maxCardFromHeight = safeH * 0.44
        let side = floor(min(maxCardFromWidth, maxCardFromHeight))
        let spacing = floor(side * spacingRatio)
        let totalWidth = side * count + spacing * (count - 1.0)

        return ClockLayoutMetrics(
            cardSize: CGSize(width: side, height: side * 1.06),
            cardSpacing: spacing,
            totalWidth: totalWidth,
            digitFontSize: floor(side * 0.56),
            dateFontSize: max(12.0, floor(side * 0.115)),
            cornerRadius: max(10.0, floor(side * 0.12))
        )
    }
}
