import AppKit
import QuartzCore

private final class DigitTextCanvasView: NSView {
    var theme: GlassTheme = .clearFrost
    var digitText: String = "00"
    var periodText: String? = nil
    var digitFontSize: CGFloat = 120

    override var isFlipped: Bool { return false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        Self.drawContent(
            in: bounds,
            digitText: digitText,
            periodText: periodText,
            theme: theme,
            digitFontSize: digitFontSize
        )
    }

    static func drawContent(
        in fullBounds: NSRect,
        digitText: String,
        periodText: String?,
        theme: GlassTheme,
        digitFontSize: CGFloat
    ) {
        guard fullBounds.width > 4, fullBounds.height > 4 else { return }

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0.0, alpha: 0.42)
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = max(4.0, digitFontSize * 0.06)

        let font = NSFont.monospacedDigitSystemFont(ofSize: digitFontSize, weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: theme.digitColor,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        let attrStr = NSAttributedString(string: digitText, attributes: attrs)
        let textSize = attrStr.size()
        let drawY = floor((fullBounds.height - textSize.height) * 0.5)
        let drawRect = NSRect(x: 0, y: drawY, width: fullBounds.width, height: textSize.height)
        attrStr.draw(in: drawRect)

        if let period = periodText, !period.isEmpty {
            let pFontSize = max(10.0, floor(digitFontSize * 0.14))
            let pFont = NSFont.systemFont(ofSize: pFontSize, weight: .semibold)
            let pAttrs: [NSAttributedString.Key: Any] = [
                .font: pFont,
                .foregroundColor: theme.secondaryTextColor,
                .shadow: shadow
            ]
            let pStr = NSAttributedString(string: period, attributes: pAttrs)
            let insetX = max(10.0, floor(fullBounds.width * 0.08))
            let insetY = max(8.0, floor(fullBounds.height * 0.07))
            pStr.draw(at: NSPoint(x: insetX, y: insetY))
        }
    }

    /// Renders only the upper or lower half of the transparent digit layer into a crisp CGImage.
    /// Keeping the glass backdrop separate eliminates double-alpha flashes during flips.
    static func renderHalfImage(
        fullBounds: NSRect,
        digitText: String,
        periodText: String?,
        theme: GlassTheme,
        digitFontSize: CGFloat,
        isTop: Bool,
        scale: CGFloat
    ) -> CGImage? {
        let halfH = floor(fullBounds.height * 0.5)
        let sliceY = isTop ? halfH : 0
        let sliceH = isTop ? (fullBounds.height - halfH) : halfH
        guard fullBounds.width > 4, sliceH > 2 else { return nil }

        let safeScale = max(1.0, scale)
        let pixelW = max(1, Int(ceil(fullBounds.width * safeScale)))
        let pixelH = max(1, Int(ceil(sliceH * safeScale)))

        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.scaleBy(x: safeScale, y: safeScale)
        ctx.translateBy(x: 0, y: -sliceY)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        drawContent(
            in: fullBounds,
            digitText: digitText,
            periodText: periodText,
            theme: theme,
            digitFontSize: digitFontSize
        )
        NSGraphicsContext.restoreGraphicsState()

        return ctx.makeImage()
    }
}

/// Renders the static 3D glassmorphic card surface (translucent gradient, specular sheen,
/// beveled glass rim, centered digit typography, optional AM/PM badge, and split hinge).
private final class GlassCardSurfaceView: NSView {
    private let glassLayerView = NSView(frame: .zero)
    private let digitCanvasView = DigitTextCanvasView(frame: .zero)
    let flipHostView = NSView(frame: .zero)
    private let hingeLayerView = NSView(frame: .zero)

    private let baseGradientLayer = CAGradientLayer()
    private let specularLayer = CAGradientLayer()
    private let topBevelLayer = CALayer()
    private let hingeShadowLayer = CALayer()
    private let hingeHighlightLayer = CALayer()

    private var theme: GlassTheme = .clearFrost
    private var digitFontSize: CGFloat = 120
    private var cornerRadius: CGFloat = 20

    override var isFlipped: Bool { return false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = true

        glassLayerView.wantsLayer = true
        addSubview(glassLayerView)

        baseGradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        baseGradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        glassLayerView.layer?.addSublayer(baseGradientLayer)

        specularLayer.startPoint = CGPoint(x: 0.0, y: 1.0)
        specularLayer.endPoint = CGPoint(x: 0.85, y: 0.15)
        specularLayer.colors = [
            NSColor(white: 1.0, alpha: 0.28).cgColor,
            NSColor(white: 1.0, alpha: 0.07).cgColor,
            NSColor(white: 1.0, alpha: 0.00).cgColor
        ]
        specularLayer.locations = [0.0, 0.45, 1.0]
        glassLayerView.layer?.addSublayer(specularLayer)

        glassLayerView.layer?.addSublayer(topBevelLayer)

        digitCanvasView.wantsLayer = true
        addSubview(digitCanvasView)

        flipHostView.wantsLayer = true
        flipHostView.layer?.masksToBounds = true
        addSubview(flipHostView)

        hingeLayerView.wantsLayer = true
        addSubview(hingeLayerView)
        hingeLayerView.layer?.addSublayer(hingeShadowLayer)
        hingeLayerView.layer?.addSublayer(hingeHighlightLayer)

        applyAppearance()
    }

    func configure(theme: GlassTheme, digitFontSize: CGFloat, cornerRadius: CGFloat) {
        self.theme = theme
        self.digitFontSize = digitFontSize
        self.cornerRadius = cornerRadius
        digitCanvasView.theme = theme
        digitCanvasView.digitFontSize = digitFontSize
        applyAppearance()
        digitCanvasView.needsDisplay = true
    }

    func setContent(digitText: String, periodText: String?) {
        digitCanvasView.digitText = digitText
        digitCanvasView.periodText = periodText
        digitCanvasView.needsDisplay = true
    }

    func setDigitHidden(_ hidden: Bool) {
        digitCanvasView.isHidden = hidden
    }

    func renderDigitHalf(digitText: String, periodText: String?, isTop: Bool) -> CGImage? {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        return DigitTextCanvasView.renderHalfImage(
            fullBounds: bounds,
            digitText: digitText,
            periodText: periodText,
            theme: theme,
            digitFontSize: digitFontSize,
            isTop: isTop,
            scale: scale
        )
    }

    private func applyAppearance() {
        guard let rootLayer = layer else { return }
        rootLayer.cornerRadius = cornerRadius
        rootLayer.borderWidth = 1.25
        rootLayer.borderColor = theme.borderHighlightColor.cgColor

        baseGradientLayer.colors = [
            theme.topGlassColor.cgColor,
            theme.bottomGlassColor.cgColor
        ]
        topBevelLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.34).cgColor
        hingeShadowLayer.backgroundColor = theme.hingeColor.cgColor
        hingeHighlightLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.14).cgColor
    }

    override func layout() {
        super.layout()
        glassLayerView.frame = bounds
        digitCanvasView.frame = bounds
        flipHostView.frame = bounds
        hingeLayerView.frame = bounds

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradientLayer.frame = bounds
        specularLayer.frame = bounds
        topBevelLayer.frame = CGRect(x: 0, y: bounds.height - 1.5, width: bounds.width, height: 1.5)
        hingeShadowLayer.frame = CGRect(x: 0, y: floor(bounds.midY) - 0.75, width: bounds.width, height: 1.5)
        hingeHighlightLayer.frame = CGRect(x: 0, y: floor(bounds.midY) - 1.75, width: bounds.width, height: 1.0)
        CATransaction.commit()
    }
}

/// A 3D glassmorphism split-flap card that animates digit changes with perspective rotation.
public final class GlassFlipCardView: NSView, CAAnimationDelegate {
    private let surfaceView = GlassCardSurfaceView(frame: .zero)
    private var flipContainerLayer: CALayer?
    private var topFlapLayer: CALayer?
    private var bottomFlapLayer: CALayer?

    private var currentText: String = ""
    private var currentPeriod: String? = nil
    private var theme: GlassTheme = .clearFrost
    private var cornerRadius: CGFloat = 20

    private var pendingNewBottomImage: CGImage?
    private var isAnimating = false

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

        // Ambient 3D elevation shadow behind the glass card
        let cardShadow = NSShadow()
        cardShadow.shadowColor = NSColor(white: 0.0, alpha: 0.45)
        cardShadow.shadowOffset = NSSize(width: 0, height: -12)
        cardShadow.shadowBlurRadius = 28
        self.shadow = cardShadow

        surfaceView.frame = bounds
        addSubview(surfaceView)
    }

    public override func layout() {
        super.layout()
        surfaceView.frame = bounds
        flipContainerLayer?.frame = bounds
    }

    public func applyLayout(theme: GlassTheme, digitFontSize: CGFloat, cornerRadius: CGFloat) {
        self.theme = theme
        self.cornerRadius = cornerRadius
        surfaceView.configure(theme: theme, digitFontSize: digitFontSize, cornerRadius: cornerRadius)
    }

    public func setText(_ newText: String, period: String?, animated: Bool) {
        let periodChanged = (period != currentPeriod)
        let textChanged = (newText != currentText)

        guard textChanged || periodChanged else { return }

        if !animated || currentText.isEmpty || bounds.width < 16 || bounds.height < 16 {
            cancelActiveFlip()
            currentText = newText
            currentPeriod = period
            surfaceView.setContent(digitText: newText, periodText: period)
            return
        }

        let oldText = currentText
        let oldPeriod = currentPeriod
        cancelActiveFlip()

        guard let oldTop = surfaceView.renderDigitHalf(digitText: oldText, periodText: oldPeriod, isTop: true),
              let oldBottom = surfaceView.renderDigitHalf(digitText: oldText, periodText: oldPeriod, isTop: false) else {
            currentText = newText
            currentPeriod = period
            surfaceView.setContent(digitText: newText, periodText: period)
            return
        }

        currentText = newText
        currentPeriod = period
        surfaceView.setContent(digitText: newText, periodText: period)

        guard let newTop = surfaceView.renderDigitHalf(digitText: newText, periodText: period, isTop: true),
              let newBottom = surfaceView.renderDigitHalf(digitText: newText, periodText: period, isTop: false) else {
            return
        }

        startTwoPhaseFlip(oldTop: oldTop, oldBottom: oldBottom, newTop: newTop, newBottom: newBottom)
    }

    private func startTwoPhaseFlip(oldTop: CGImage, oldBottom: CGImage, newTop: CGImage, newBottom: CGImage) {
        guard let hostLayer = surfaceView.flipHostView.layer else { return }

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        isAnimating = true
        pendingNewBottomImage = newBottom
        surfaceView.setDigitHidden(true)

        let halfH = floor(bounds.height * 0.5)
        let topRect = CGRect(x: 0, y: halfH, width: bounds.width, height: bounds.height - halfH)
        let bottomRect = CGRect(x: 0, y: 0, width: bounds.width, height: halfH)

        let container = CALayer()
        container.frame = bounds
        container.masksToBounds = false
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 900.0
        container.sublayerTransform = perspective
        hostLayer.addSublayer(container)
        self.flipContainerLayer = container

        // Static upper half shows NEW digit underneath as old top folds down
        let staticTop = CALayer()
        staticTop.frame = topRect
        staticTop.contents = newTop
        staticTop.contentsScale = scale
        staticTop.contentsGravity = .resize
        container.addSublayer(staticTop)

        // Static lower half holds OLD digit until new bottom flap finishes landing
        let staticBottom = CALayer()
        staticBottom.frame = bottomRect
        staticBottom.contents = oldBottom
        staticBottom.contentsScale = scale
        staticBottom.contentsGravity = .resize
        container.addSublayer(staticBottom)

        // Phase 1 folding top digit flap (OLD top rotating 0 -> +90 deg around midY hinge)
        let flap = CALayer()
        flap.bounds = CGRect(origin: .zero, size: topRect.size)
        flap.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        flap.position = CGPoint(x: bounds.midX, y: halfH)
        flap.contents = oldTop
        flap.contentsScale = scale
        flap.contentsGravity = .resize
        flap.isDoubleSided = false
        flap.zPosition = 20
        container.addSublayer(flap)
        self.topFlapLayer = flap

        CATransaction.commit()

        let rot = CABasicAnimation(keyPath: "transform.rotation.x")
        rot.fromValue = 0.0
        rot.toValue = Double.pi / 2.0

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.25

        let group = CAAnimationGroup()
        group.animations = [rot, fade]
        group.duration = 0.13
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        group.delegate = self
        group.setValue("topFlip", forKey: "phase")
        flap.add(group, forKey: "topFlip")
    }

    private func startBottomPhase() {
        guard isAnimating, let container = flipContainerLayer, let newBottom = pendingNewBottomImage else {
            cancelActiveFlip()
            return
        }

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let halfH = floor(bounds.height * 0.5)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        topFlapLayer?.removeAllAnimations()
        topFlapLayer?.removeFromSuperlayer()
        topFlapLayer = nil

        let flap = CALayer()
        flap.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: halfH)
        flap.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        flap.position = CGPoint(x: bounds.midX, y: halfH)
        flap.contents = newBottom
        flap.contentsScale = scale
        flap.contentsGravity = .resize
        flap.isDoubleSided = false
        flap.zPosition = 20
        container.addSublayer(flap)
        self.bottomFlapLayer = flap

        CATransaction.commit()

        let rot = CABasicAnimation(keyPath: "transform.rotation.x")
        rot.fromValue = -Double.pi / 2.0
        rot.toValue = 0.0

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.25
        fade.toValue = 1.0

        let group = CAAnimationGroup()
        group.animations = [rot, fade]
        group.duration = 0.15
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        group.delegate = self
        group.setValue("bottomFlip", forKey: "phase")
        flap.add(group, forKey: "bottomFlip")
    }

    public func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        guard let phase = anim.value(forKey: "phase") as? String else { return }
        if phase == "topFlip" && flag {
            startBottomPhase()
        } else if phase == "bottomFlip" {
            cancelActiveFlip()
        }
    }

    private func cancelActiveFlip() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isAnimating = false
        pendingNewBottomImage = nil
        topFlapLayer?.removeAllAnimations()
        topFlapLayer?.removeFromSuperlayer()
        topFlapLayer = nil
        bottomFlapLayer?.removeAllAnimations()
        bottomFlapLayer?.removeFromSuperlayer()
        bottomFlapLayer = nil
        flipContainerLayer?.removeFromSuperlayer()
        flipContainerLayer = nil
        surfaceView.setDigitHidden(false)
        CATransaction.commit()
    }
}
