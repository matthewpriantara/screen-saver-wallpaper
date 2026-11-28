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
        guard bounds.width > 4, bounds.height > 4 else { return }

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
        let drawY = floor((bounds.height - textSize.height) * 0.5)
        let drawRect = NSRect(x: 0, y: drawY, width: bounds.width, height: textSize.height)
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
            let insetX = max(10.0, floor(bounds.width * 0.08))
            let insetY = max(8.0, floor(bounds.height * 0.07))
            pStr.draw(at: NSPoint(x: insetX, y: insetY))
        }
    }
}

/// Renders the static 3D glassmorphic card surface (translucent gradient, specular sheen,
/// beveled glass rim, centered digit typography, optional AM/PM badge, and split hinge).
private final class GlassCardSurfaceView: NSView {
    private let glassLayerView = NSView(frame: .zero)
    private let digitCanvasView = DigitTextCanvasView(frame: .zero)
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

        cancelActiveFlip()

        guard let oldTop = snapshotHalf(isTop: true),
              let oldBottom = snapshotHalf(isTop: false) else {
            currentText = newText
            currentPeriod = period
            surfaceView.setContent(digitText: newText, periodText: period)
            return
        }

        currentText = newText
        currentPeriod = period
        surfaceView.setContent(digitText: newText, periodText: period)
        surfaceView.displayIfNeeded()

        guard let newTop = snapshotHalf(isTop: true),
              let newBottom = snapshotHalf(isTop: false) else {
            return
        }

        startTwoPhaseFlip(oldTop: oldTop, oldBottom: oldBottom, newTop: newTop, newBottom: newBottom)
    }

    private func snapshotHalf(isTop: Bool) -> CGImage? {
        let halfH = floor(bounds.height * 0.5)
        let rect = NSRect(
            x: 0,
            y: isTop ? halfH : 0,
            width: bounds.width,
            height: isTop ? (bounds.height - halfH) : halfH
        )
        guard rect.width > 0, rect.height > 0,
              let rep = surfaceView.bitmapImageRepForCachingDisplay(in: rect) else {
            return nil
        }
        rep.size = rect.size
        surfaceView.cacheDisplay(in: rect, to: rep)
        return rep.cgImage
    }

    private func startTwoPhaseFlip(oldTop: CGImage, oldBottom: CGImage, newTop: CGImage, newBottom: CGImage) {
        guard let rootLayer = layer else { return }

        isAnimating = true
        pendingNewBottomImage = newBottom

        let halfH = floor(bounds.height * 0.5)
        let topRect = CGRect(x: 0, y: halfH, width: bounds.width, height: bounds.height - halfH)
        let bottomRect = CGRect(x: 0, y: 0, width: bounds.width, height: halfH)

        let container = CALayer()
        container.frame = bounds
        container.masksToBounds = false
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 900.0
        container.sublayerTransform = perspective
        rootLayer.addSublayer(container)
        self.flipContainerLayer = container

        // Static upper half shows NEW digit underneath as old top folds away
        let staticTop = CALayer()
        staticTop.frame = topRect
        staticTop.contents = newTop
        staticTop.contentsGravity = .resize
        container.addSublayer(staticTop)

        // Static lower half holds OLD digit until new bottom flap lands on it
        let staticBottom = CALayer()
        staticBottom.frame = bottomRect
        staticBottom.contents = oldBottom
        staticBottom.contentsGravity = .resize
        container.addSublayer(staticBottom)

        // Phase 1 folding top flap (OLD top rotating 0 -> +90 deg around bottom hinge)
        let flap = CALayer()
        flap.bounds = CGRect(origin: .zero, size: topRect.size)
        flap.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        flap.position = CGPoint(x: bounds.midX, y: halfH)
        flap.contents = oldTop
        flap.contentsGravity = .resize
        flap.isDoubleSided = false
        flap.zPosition = 20

        let shade = CALayer()
        shade.frame = flap.bounds
        shade.backgroundColor = NSColor.black.cgColor
        shade.opacity = 0.0
        shade.cornerRadius = cornerRadius
        shade.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        flap.addSublayer(shade)
        container.addSublayer(flap)
        self.topFlapLayer = flap

        let rot = CABasicAnimation(keyPath: "transform.rotation.x")
        rot.fromValue = 0.0
        rot.toValue = Double.pi / 2.0
        rot.duration = 0.18
        rot.timingFunction = CAMediaTimingFunction(name: .easeIn)
        rot.fillMode = .forwards
        rot.isRemovedOnCompletion = false
        rot.delegate = self
        rot.setValue("topFlip", forKey: "phase")
        flap.add(rot, forKey: "topFlip")

        let shadeAnim = CABasicAnimation(keyPath: "opacity")
        shadeAnim.fromValue = 0.0
        shadeAnim.toValue = 0.38
        shadeAnim.duration = 0.18
        shadeAnim.fillMode = .forwards
        shadeAnim.isRemovedOnCompletion = false
        shade.add(shadeAnim, forKey: "topShade")
    }

    private func startBottomPhase() {
        guard isAnimating, let container = flipContainerLayer, let newBottom = pendingNewBottomImage else {
            cancelActiveFlip()
            return
        }

        topFlapLayer?.removeAllAnimations()
        topFlapLayer?.removeFromSuperlayer()
        topFlapLayer = nil

        let halfH = floor(bounds.height * 0.5)
        let flap = CALayer()
        flap.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: halfH)
        flap.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        flap.position = CGPoint(x: bounds.midX, y: halfH)
        flap.contents = newBottom
        flap.contentsGravity = .resize
        flap.isDoubleSided = false
        flap.zPosition = 20

        let shade = CALayer()
        shade.frame = flap.bounds
        shade.backgroundColor = NSColor.black.cgColor
        shade.opacity = 0.35
        shade.cornerRadius = cornerRadius
        shade.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        flap.addSublayer(shade)
        container.addSublayer(flap)
        self.bottomFlapLayer = flap

        let rot = CABasicAnimation(keyPath: "transform.rotation.x")
        rot.fromValue = -Double.pi / 2.0
        rot.toValue = 0.0
        rot.duration = 0.18
        rot.timingFunction = CAMediaTimingFunction(name: .easeOut)
        rot.fillMode = .forwards
        rot.isRemovedOnCompletion = false
        rot.delegate = self
        rot.setValue("bottomFlip", forKey: "phase")
        flap.add(rot, forKey: "bottomFlip")

        let shadeAnim = CABasicAnimation(keyPath: "opacity")
        shadeAnim.fromValue = 0.35
        shadeAnim.toValue = 0.0
        shadeAnim.duration = 0.18
        shadeAnim.fillMode = .forwards
        shadeAnim.isRemovedOnCompletion = false
        shade.add(shadeAnim, forKey: "bottomShade")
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
    }
}
