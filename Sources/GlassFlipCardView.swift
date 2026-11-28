import AppKit
import QuartzCore

/// Renders centered digits and the optional AM/PM corner badge into transparent Retina CGImages.
private enum GlassTypographyRenderer {
    static func renderDigits(
        bounds: NSRect,
        digitText: String,
        theme: GlassTheme,
        digitFontSize: CGFloat,
        scale: CGFloat
    ) -> CGImage? {
        guard bounds.width > 4, bounds.height > 4 else { return nil }
        return makeContextImage(size: bounds.size, scale: scale) {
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
        }
    }

    static func renderPeriod(
        bounds: NSRect,
        periodText: String?,
        theme: GlassTheme,
        digitFontSize: CGFloat,
        scale: CGFloat
    ) -> CGImage? {
        guard let period = periodText, !period.isEmpty,
              bounds.width > 4, bounds.height > 4 else {
            return nil
        }
        return makeContextImage(size: bounds.size, scale: scale) {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0.0, alpha: 0.42)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 4.0

            let pFontSize = max(10.0, floor(digitFontSize * 0.14))
            let pFont = NSFont.systemFont(ofSize: pFontSize, weight: .semibold)
            let pAttrs: [NSAttributedString.Key: Any] = [
                .font: pFont,
                .foregroundColor: theme.secondaryTextColor,
                .shadow: shadow
            ]
            let pStr = NSAttributedString(string: period, attributes: pAttrs)
            let insetX = max(12.0, floor(bounds.width * 0.085))
            let insetY = max(10.0, floor(bounds.height * 0.075))
            pStr.draw(at: NSPoint(x: insetX, y: insetY))
        }
    }

    private static func makeContextImage(size: NSSize, scale: CGFloat, drawBlock: () -> Void) -> CGImage? {
        let safeScale = max(1.0, scale)
        let pixelW = max(1, Int(ceil(size.width * safeScale)))
        let pixelH = max(1, Int(ceil(size.height * safeScale)))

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
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        drawBlock()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

/// Seamless 3D frosted glass clock card with uninterrupted surface (no center split seam)
/// and GPU-composited transitions (`Depth Slide`, `Soft Dissolve`, `Subtle 3D Tilt`).
public final class GlassFlipCardView: NSView, CAAnimationDelegate {
    private let glassLayerView = NSView(frame: .zero)
    private let digitHostView = NSView(frame: .zero)
    private let periodHostView = NSView(frame: .zero)

    private let baseGradientLayer = CAGradientLayer()
    private let specularLayer = CAGradientLayer()
    private let topBevelLayer = CALayer()
    private let bottomBevelLayer = CALayer()

    private var activeDigitLayer: CALayer?
    private var outgoingDigitLayer: CALayer?
    private let periodLayer = CALayer()

    private var currentText: String = ""
    private var currentPeriod: String? = nil
    private var theme: GlassTheme = .clearFrost
    private var digitFontSize: CGFloat = 120
    private var cornerRadius: CGFloat = 20
    private var transitionStyle: ClockTransitionStyle = .depthSlide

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

        // Soft 3D elevation shadow behind the glass slab
        let cardShadow = NSShadow()
        cardShadow.shadowColor = NSColor(white: 0.0, alpha: 0.45)
        cardShadow.shadowOffset = NSSize(width: 0, height: -12)
        cardShadow.shadowBlurRadius = 28
        self.shadow = cardShadow

        // Static uninterrupted glass backdrop
        glassLayerView.wantsLayer = true
        glassLayerView.layer?.masksToBounds = true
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
        glassLayerView.layer?.addSublayer(bottomBevelLayer)

        // Clipped layer host for animated digits
        digitHostView.wantsLayer = true
        digitHostView.layer?.masksToBounds = true
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 900.0
        digitHostView.layer?.sublayerTransform = perspective
        addSubview(digitHostView)

        // Separate static host for AM/PM badge
        periodHostView.wantsLayer = true
        periodHostView.layer?.masksToBounds = true
        periodLayer.contentsGravity = .resizeAspect
        periodHostView.layer?.addSublayer(periodLayer)
        addSubview(periodHostView)

        applyAppearance()
    }

    public override func layout() {
        super.layout()
        glassLayerView.frame = bounds
        digitHostView.frame = bounds
        periodHostView.frame = bounds

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradientLayer.frame = bounds
        specularLayer.frame = bounds
        topBevelLayer.frame = CGRect(x: 0, y: bounds.height - 1.5, width: bounds.width, height: 1.5)
        bottomBevelLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.0)
        periodLayer.frame = bounds

        if bounds.width >= 8, bounds.height >= 8,
           activeDigitLayer?.bounds.size != bounds.size || (currentPeriod != nil && periodLayer.contents == nil) {
            redrawActiveLayers()
        }
        CATransaction.commit()
    }

    public func applyLayout(
        theme: GlassTheme,
        digitFontSize: CGFloat,
        cornerRadius: CGFloat,
        transitionStyle: ClockTransitionStyle = .depthSlide
    ) {
        self.theme = theme
        self.digitFontSize = digitFontSize
        self.cornerRadius = cornerRadius
        self.transitionStyle = transitionStyle
        applyAppearance()
        redrawActiveLayers()
    }

    private func applyAppearance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let glassLayer = glassLayerView.layer {
            glassLayer.cornerRadius = cornerRadius
            glassLayer.borderWidth = 1.25
            glassLayer.borderColor = theme.borderHighlightColor.cgColor
        }
        digitHostView.layer?.cornerRadius = cornerRadius
        periodHostView.layer?.cornerRadius = cornerRadius

        baseGradientLayer.colors = [
            theme.topGlassColor.cgColor,
            theme.bottomGlassColor.cgColor
        ]
        topBevelLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.36).cgColor
        bottomBevelLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.10).cgColor
        CATransaction.commit()
    }

    private func currentScale() -> CGFloat {
        return window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
    }

    private func redrawActiveLayers() {
        guard bounds.width >= 8, bounds.height >= 8 else { return }
        let scale = currentScale()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !currentText.isEmpty,
           let img = GlassTypographyRenderer.renderDigits(
               bounds: bounds,
               digitText: currentText,
               theme: theme,
               digitFontSize: digitFontSize,
               scale: scale
           ) {
            let layer = activeDigitLayer ?? makeDigitLayer(image: img, scale: scale)
            layer.frame = bounds
            layer.contentsScale = scale
            layer.contents = img
            if layer.superlayer == nil {
                digitHostView.layer?.addSublayer(layer)
            }
            activeDigitLayer = layer
        }
        periodLayer.frame = bounds
        periodLayer.contentsScale = scale
        periodLayer.contents = GlassTypographyRenderer.renderPeriod(
            bounds: bounds,
            periodText: currentPeriod,
            theme: theme,
            digitFontSize: digitFontSize,
            scale: scale
        )
        CATransaction.commit()
    }

    public func setText(_ newText: String, period: String?, animated: Bool) {
        let periodChanged = (period != currentPeriod)
        let textChanged = (newText != currentText)
        let needsDigitRender = textChanged || (activeDigitLayer == nil && bounds.width >= 8)
        let needsPeriodRender = periodChanged || (period != nil && periodLayer.contents == nil && bounds.width >= 8)
        guard needsDigitRender || needsPeriodRender else { return }

        let scale = currentScale()

        if needsPeriodRender {
            currentPeriod = period
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            periodLayer.frame = bounds
            periodLayer.contentsScale = scale
            periodLayer.contents = GlassTypographyRenderer.renderPeriod(
                bounds: bounds,
                periodText: period,
                theme: theme,
                digitFontSize: digitFontSize,
                scale: scale
            )
            CATransaction.commit()
        }

        guard needsDigitRender else { return }
        currentText = newText

        guard let newImage = GlassTypographyRenderer.renderDigits(
            bounds: bounds,
            digitText: newText,
            theme: theme,
            digitFontSize: digitFontSize,
            scale: scale
        ) else {
            return
        }

        if !animated || activeDigitLayer == nil || bounds.width < 16 || bounds.height < 16 {
            clearOutgoingLayer()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let layer = activeDigitLayer ?? makeDigitLayer(image: newImage, scale: scale)
            layer.removeAllAnimations()
            layer.frame = bounds
            layer.contents = newImage
            layer.contentsScale = scale
            layer.opacity = 1.0
            layer.transform = CATransform3DIdentity
            if layer.superlayer == nil {
                digitHostView.layer?.addSublayer(layer)
            }
            activeDigitLayer = layer
            CATransaction.commit()
            return
        }

        runDigitTransition(newImage: newImage, scale: scale)
    }

    private func makeDigitLayer(image: CGImage, scale: CGFloat) -> CALayer {
        let layer = CALayer()
        layer.frame = bounds
        layer.contents = image
        layer.contentsScale = scale
        layer.contentsGravity = .resizeAspect
        return layer
    }

    private func runDigitTransition(newImage: CGImage, scale: CGFloat) {
        guard let hostLayer = digitHostView.layer, let oldLayer = activeDigitLayer else { return }

        clearOutgoingLayer()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        oldLayer.removeAllAnimations()
        outgoingDigitLayer = oldLayer

        let newLayer = makeDigitLayer(image: newImage, scale: scale)
        hostLayer.addSublayer(newLayer)
        activeDigitLayer = newLayer
        CATransaction.commit()

        let smoothEase = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        let dy = max(14.0, floor(bounds.height * 0.14))

        let outAnim: CAAnimationGroup
        let inAnim: CAAnimationGroup

        switch transitionStyle {
        case .depthSlide:
            outAnim = makeGroup(
                animations: [
                    basic("position.y", from: bounds.midY, to: bounds.midY + dy),
                    basic("transform.scale", from: 1.0, to: 0.90),
                    basic("opacity", from: 1.0, to: 0.0)
                ],
                duration: 0.34,
                timing: smoothEase
            )
            inAnim = makeGroup(
                animations: [
                    basic("position.y", from: bounds.midY - dy, to: bounds.midY),
                    basic("transform.scale", from: 0.90, to: 1.0),
                    basic("opacity", from: 0.0, to: 1.0)
                ],
                duration: 0.34,
                timing: smoothEase
            )

        case .softDissolve:
            let dissolveEase = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
            outAnim = makeGroup(
                animations: [
                    basic("transform.scale", from: 1.0, to: 1.05),
                    basic("opacity", from: 1.0, to: 0.0)
                ],
                duration: 0.30,
                timing: dissolveEase
            )
            inAnim = makeGroup(
                animations: [
                    basic("transform.scale", from: 0.94, to: 1.0),
                    basic("opacity", from: 0.0, to: 1.0)
                ],
                duration: 0.30,
                timing: dissolveEase
            )

        case .subtleTilt:
            outAnim = makeGroup(
                animations: [
                    basic("transform.rotation.x", from: 0.0, to: 0.44),
                    basic("position.y", from: bounds.midY, to: bounds.midY + dy * 0.45),
                    basic("opacity", from: 1.0, to: 0.0)
                ],
                duration: 0.34,
                timing: smoothEase
            )
            inAnim = makeGroup(
                animations: [
                    basic("transform.rotation.x", from: -0.44, to: 0.0),
                    basic("position.y", from: bounds.midY - dy * 0.45, to: bounds.midY),
                    basic("opacity", from: 0.0, to: 1.0)
                ],
                duration: 0.34,
                timing: smoothEase
            )
        }

        outAnim.fillMode = .forwards
        outAnim.isRemovedOnCompletion = false
        outAnim.delegate = self

        oldLayer.add(outAnim, forKey: "digitOut")
        newLayer.add(inAnim, forKey: "digitIn")
    }

    private func basic(_ keyPath: String, from: Any, to: Any) -> CABasicAnimation {
        let anim = CABasicAnimation(keyPath: keyPath)
        anim.fromValue = from
        anim.toValue = to
        return anim
    }

    private func makeGroup(animations: [CAAnimation], duration: CFTimeInterval, timing: CAMediaTimingFunction) -> CAAnimationGroup {
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = duration
        group.timingFunction = timing
        return group
    }

    public func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        guard let outgoing = outgoingDigitLayer,
              anim == outgoing.animation(forKey: "digitOut") else {
            return
        }
        clearOutgoingLayer()
    }

    private func clearOutgoingLayer() {
        guard let outgoing = outgoingDigitLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outgoing.removeAllAnimations()
        outgoing.removeFromSuperlayer()
        outgoingDigitLayer = nil
        CATransaction.commit()
    }
}
