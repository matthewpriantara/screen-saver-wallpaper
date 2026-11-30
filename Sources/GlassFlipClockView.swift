import AppKit
import CoreImage
import ScreenSaver

/// Hosts the aspect-fill wallpaper layer and dark readability scrim strictly behind foreground UI.
private final class WallpaperBackdropView: NSView {
    let imageLayer = CALayer()
    let scrimLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        layer?.addSublayer(imageLayer)

        scrimLayer.backgroundColor = NSColor(white: 0.0, alpha: 0.14).cgColor
        layer?.addSublayer(scrimLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        scrimLayer.frame = bounds
        CATransaction.commit()
    }
}

/// Main ScreenSaverView subclass loaded by macOS ScreenSaver / WallpaperLegacyExtension.
@objc(GlassFlipClockView)
public final class GlassFlipClockView: ScreenSaverView {
    private let settings = ClockSettings()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private let backdropView = WallpaperBackdropView(frame: .zero)

    private let dateLabel = NSTextField(labelWithString: "")
    private let signatureLabel = NSTextField(labelWithString: "")

    private let hourCard = GlassFlipCardView(frame: .zero)
    private let minuteCard = GlassFlipCardView(frame: .zero)
    private let secondCard = GlassFlipCardView(frame: .zero)
    private let spotifyPill = SpotifyGlassPillView(frame: .zero)
    private var spotifyMonitor: SpotifyPlaybackMonitor?
    private var currentTrack: SpotifyTrackInfo?

    private var configController: ConfigureSheetController?
    private var lastRenderedSecondKey: String = ""
    private var cachedSourceImage: NSImage?
    private var cachedProcessedImage: NSImage?
    private var cachedMode: BackgroundMode?
    private var cachedDataHash: Int = 0

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        spotifyMonitor?.stop()
        NotificationCenter.default.removeObserver(self)
    }

    private func commonInit() {
        wantsLayer = true
        animationTimeInterval = 0.2

        setupBackground()
        setupLabelsAndCards()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: ClockSettings.didChangeNotification,
            object: nil
        )

        spotifyMonitor = SpotifyPlaybackMonitor { [weak self] track in
            self?.updateNowPlaying(track)
        }
        spotifyMonitor?.start()

        reloadAppearanceAndWallpaper()
        updateClock(animated: false)
    }

    private func setupBackground() {
        addSubview(backdropView)
    }

    private func setupLabelsAndCards() {
        for label in [dateLabel, signatureLabel] {
            label.isEditable = false
            label.isSelectable = false
            label.isBezeled = false
            label.drawsBackground = false
            label.alignment = .center
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }

        addSubview(hourCard)
        addSubview(minuteCard)
        addSubview(secondCard)

        spotifyPill.isHidden = true
        addSubview(spotifyPill)
    }

    @objc private func handleSettingsChanged() {
        settings.reload()
        reloadAppearanceAndWallpaper()
        needsLayout = true
        layoutSubtreeIfNeeded()
        updateClock(animated: false)
    }

    public func reloadAppearanceAndWallpaper() {
        let metrics = ClockLayoutMetrics.compute(containerSize: bounds.size, showSeconds: settings.showSeconds)
        let theme = settings.theme

        hourCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)
        minuteCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)
        secondCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)
        secondCard.isHidden = !settings.showSeconds

        let pillFontSize = min(15.0, max(11.0, floor(metrics.dateFontSize * 0.38)))
        spotifyPill.configure(theme: theme, fontSize: pillFontSize)
        spotifyPill.isHidden = !(settings.showSpotifyNowPlaying && currentTrack != nil)

        let labelShadow = NSShadow()
        labelShadow.shadowColor = NSColor(white: 0.0, alpha: 0.55)
        labelShadow.shadowOffset = NSSize(width: 0, height: -1)
        labelShadow.shadowBlurRadius = 6

        dateLabel.isHidden = !settings.showDate
        dateLabel.font = NSFont.systemFont(ofSize: metrics.dateFontSize, weight: .semibold)
        dateLabel.textColor = theme.digitColor.withAlphaComponent(0.92)
        dateLabel.shadow = labelShadow

        let trimmedSig = settings.signatureText.trimmingCharacters(in: .whitespacesAndNewlines)
        signatureLabel.isHidden = trimmedSig.isEmpty
        signatureLabel.stringValue = trimmedSig
        signatureLabel.font = NSFont.systemFont(ofSize: max(11.0, floor(metrics.dateFontSize * 0.85)), weight: .medium)
        signatureLabel.textColor = theme.secondaryTextColor
        signatureLabel.shadow = labelShadow

        refreshWallpaperDisplay()
    }

    private func resolveWallpaperImage() -> NSImage? {
        if let customData = settings.customWallpaperData, let img = NSImage(data: customData) {
            return img
        }
        let bundle = Bundle(for: GlassFlipClockView.self)
        for ext in ["jpg", "jpeg", "png", "avif", "heic"] {
            if let url = bundle.url(forResource: "default-wallpaper", withExtension: ext),
               let img = NSImage(contentsOf: url) {
                return img
            }
        }
        if let mainURL = Bundle.main.url(forResource: "default-wallpaper", withExtension: "jpg"),
           let img = NSImage(contentsOf: mainURL) {
            return img
        }
        return nil
    }

    private func refreshWallpaperDisplay() {
        let dataHash = settings.customWallpaperData?.hashValue ?? 0
        if cachedSourceImage == nil || cachedDataHash != dataHash {
            cachedSourceImage = resolveWallpaperImage()
            cachedDataHash = dataHash
            cachedProcessedImage = nil
        }

        guard let source = cachedSourceImage else {
            backdropView.layer?.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0).cgColor
            backdropView.imageLayer.contents = nil
            return
        }

        if cachedProcessedImage == nil || cachedMode != settings.backgroundMode {
            cachedMode = settings.backgroundMode
            switch settings.backgroundMode {
            case .sharp, .darkDimmed:
                cachedProcessedImage = source
            case .softBlur:
                let adaptiveRadius = max(4.5, min(14.0, (source.size.width / 1470.0) * 6.5))
                cachedProcessedImage = applyGaussianBlur(to: source, radius: adaptiveRadius) ?? source
            }
        }

        let displayImage = cachedProcessedImage ?? source
        let cgImage = displayImage.cgImage(forProposedRect: nil, context: nil, hints: nil)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropView.imageLayer.contents = cgImage
        switch settings.backgroundMode {
        case .sharp:
            backdropView.scrimLayer.backgroundColor = NSColor(white: 0.0, alpha: 0.12).cgColor
        case .softBlur:
            backdropView.scrimLayer.backgroundColor = NSColor(white: 0.0, alpha: 0.18).cgColor
        case .darkDimmed:
            backdropView.scrimLayer.backgroundColor = NSColor(white: 0.0, alpha: 0.45).cgColor
        }
        CATransaction.commit()
    }

    private func applyGaussianBlur(to image: NSImage, radius: CGFloat) -> NSImage? {
        guard let tiff = image.tiffRepresentation,
              let ciInput = CIImage(data: tiff) else {
            return nil
        }
        let clamped = ciInput.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: ciInput.extent),
              let cgImg = ciContext.createCGImage(output, from: ciInput.extent) else {
            return nil
        }
        return NSImage(cgImage: cgImg, size: image.size)
    }

    public override func layout() {
        super.layout()
        backdropView.frame = bounds

        let metrics = ClockLayoutMetrics.compute(containerSize: bounds.size, showSeconds: settings.showSeconds)
        let theme = settings.theme
        hourCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)
        minuteCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)
        secondCard.applyLayout(theme: theme, digitFontSize: metrics.digitFontSize, cornerRadius: metrics.cornerRadius, transitionStyle: settings.transitionStyle)

        let cardW = metrics.cardSize.width
        let cardH = metrics.cardSize.height
        let spacing = metrics.cardSpacing
        let startX = floor((bounds.width - metrics.totalWidth) * 0.5)
        let cardY = floor((bounds.height - cardH) * 0.5)

        hourCard.frame = NSRect(x: startX, y: cardY, width: cardW, height: cardH)
        minuteCard.frame = NSRect(x: startX + cardW + spacing, y: cardY, width: cardW, height: cardH)
        secondCard.frame = NSRect(x: startX + (cardW + spacing) * 2.0, y: cardY, width: cardW, height: cardH)

        let dateH = ceil(metrics.dateFontSize * 1.45)
        let dateGap = max(12.0, floor(cardH * 0.08))
        dateLabel.font = NSFont.systemFont(ofSize: metrics.dateFontSize, weight: .semibold)
        dateLabel.frame = NSRect(x: 20, y: cardY + cardH + dateGap, width: max(40, bounds.width - 40), height: dateH)

        let pillFontSize = min(15.0, max(11.0, floor(metrics.dateFontSize * 0.38)))
        spotifyPill.configure(theme: theme, fontSize: pillFontSize)
        let showPill = settings.showSpotifyNowPlaying && currentTrack != nil
        spotifyPill.isHidden = !showPill

        var nextBottomY = cardY - dateGap
        if showPill {
            let maxPillW = max(240.0, min(bounds.width - 48.0, metrics.totalWidth))
            let pillSize = spotifyPill.preferredSize(maxWidth: maxPillW)
            let pillY = max(10.0, nextBottomY - pillSize.height)
            let pillX = floor((bounds.width - pillSize.width) * 0.5)
            spotifyPill.frame = NSRect(x: pillX, y: pillY, width: pillSize.width, height: pillSize.height)
            nextBottomY = pillY - max(8.0, floor(dateGap * 0.45))
        }

        let sigFontSize = max(11.0, floor(metrics.dateFontSize * 0.85))
        let sigH = ceil(sigFontSize * 1.45)
        signatureLabel.font = NSFont.systemFont(ofSize: sigFontSize, weight: .medium)
        signatureLabel.frame = NSRect(x: 20, y: max(8, nextBottomY - sigH), width: max(40, bounds.width - 40), height: sigH)
    }

    /// Updates the glass Now Playing pill (public so PreviewRunner can render deterministic snapshots).
    public func updateNowPlaying(_ track: SpotifyTrackInfo?) {
        currentTrack = track
        spotifyPill.setTrack(track)
        let visible = settings.showSpotifyNowPlaying && track != nil
        spotifyPill.isHidden = !visible
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    public override func startAnimation() {
        super.startAnimation()
        updateClock(animated: false)
    }

    public override func animateOneFrame() {
        updateClock(animated: true)
    }

    /// Updates clock digits for the given date (public so PreviewRunner can render deterministic snapshots).
    public func updateClock(for date: Date = Date(), animated: Bool) {
        let snapshot = TimeSnapshot.from(
            date: date,
            use24Hour: settings.use24Hour,
            applySyncLead: animated
        )
        let key = "\(snapshot.hourText):\(snapshot.minuteText):\(snapshot.secondText):\(snapshot.periodText ?? ""):\(snapshot.dateText)"
        if animated && key == lastRenderedSecondKey {
            return
        }
        lastRenderedSecondKey = key

        dateLabel.stringValue = snapshot.dateText
        hourCard.setText(snapshot.hourText, period: snapshot.periodText, animated: animated)
        minuteCard.setText(snapshot.minuteText, period: nil, animated: animated)
        if settings.showSeconds {
            secondCard.setText(snapshot.secondText, period: nil, animated: animated)
        }
    }

    public override var hasConfigureSheet: Bool {
        return true
    }

    public override var configureSheet: NSWindow? {
        if configController == nil {
            configController = ConfigureSheetController(settings: settings)
        } else {
            configController?.syncFromSettings()
        }
        return configController?.window
    }
}
