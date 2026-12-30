import AppKit
import QuartzCore

/// A polished glass surface shared by the clock cards and the Now Playing pill.
final class OpticalGlassView: NSView {
    private let surface = CALayer()
    private let wallpaper = CALayer()
    private let shade = CALayer()
    private let tint = CAGradientLayer()
    private let reflection = CAGradientLayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let innerEdge = CAShapeLayer()
    private var theme: GlassTheme?

    var radius: CGFloat = 20 {
        didSet {
            if radius != oldValue { needsLayout = true }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.shadowColor = NSColor(white: 0.02, alpha: 1).cgColor
        layer?.shadowOpacity = 0.52
        surface.masksToBounds = true
        layer?.addSublayer(surface)

        wallpaper.opacity = 0.82
        shade.backgroundColor = NSColor(white: 0.02, alpha: 0.22).cgColor

        tint.startPoint = CGPoint(x: 0.5, y: 1)
        tint.endPoint = CGPoint(x: 0.5, y: 0)

        reflection.startPoint = CGPoint(x: 0.08, y: 1)
        reflection.endPoint = CGPoint(x: 0.83, y: 0)
        reflection.colors = [
            NSColor(white: 1, alpha: 0.22).cgColor,
            NSColor(white: 1, alpha: 0.04).cgColor,
            NSColor(white: 1, alpha: 0).cgColor,
            NSColor(calibratedRed: 0.64, green: 0.83, blue: 1, alpha: 0.12).cgColor
        ]
        reflection.locations = [0, 0.23, 0.64, 1]

        rim.startPoint = CGPoint(x: 0.12, y: 1)
        rim.endPoint = CGPoint(x: 0.85, y: 0)
        rim.mask = rimMask
        rimMask.fillColor = nil
        rimMask.strokeColor = NSColor.white.cgColor
        innerEdge.fillColor = nil
        innerEdge.strokeColor = NSColor(white: 1, alpha: 0.14).cgColor

        for opticalLayer in [wallpaper, shade, tint, reflection, innerEdge, rim] {
            surface.addSublayer(opticalLayer)
        }

        configure(theme: .clearFrost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func addForegroundLayer(_ layer: CALayer) {
        surface.addSublayer(layer)
    }

    func configure(theme: GlassTheme) {
        guard theme != self.theme else { return }
        self.theme = theme
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tint.colors = [theme.topGlassColor.cgColor, theme.bottomGlassColor.cgColor]
        rim.colors = [
            NSColor(white: 1, alpha: 0.76).cgColor,
            theme.borderHighlightColor.withAlphaComponent(0.26).cgColor,
            NSColor(white: 0.04, alpha: 0.32).cgColor,
            theme.borderHighlightColor.withAlphaComponent(0.68).cgColor
        ]
        rim.locations = [0, 0.30, 0.67, 1]
        CATransaction.commit()
    }

    func setBackdrop(_ image: CGImage?, frame: CGRect, dimming: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wallpaper.contents = image
        // Magnify the aligned wallpaper slightly around each panel's own center.
        let zoom: CGFloat = 1.10
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        wallpaper.frame = CGRect(
            x: center.x + (frame.minX - center.x) * zoom,
            y: center.y + (frame.minY - center.y) * zoom,
            width: frame.width * zoom,
            height: frame.height * zoom
        )
        shade.backgroundColor = NSColor(white: 0.02, alpha: 0.22 + dimming * 0.78).cgColor
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        guard bounds.width > 6, bounds.height > 6 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let radius = min(self.radius, min(bounds.width, bounds.height) * 0.5)
        let edgeWidth = max(1, min(2.5, bounds.height * 0.008))
        let outerInset = edgeWidth * 0.5
        let innerInset = edgeWidth + 0.75
        let outline = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        layer?.shadowPath = outline
        layer?.shadowOffset = CGSize(width: 0, height: -min(12, bounds.height * 0.15))
        layer?.shadowRadius = min(26, bounds.height * 0.32)

        surface.frame = bounds
        surface.cornerRadius = radius
        for opticalLayer in [shade, tint, reflection, innerEdge, rim, rimMask] {
            opticalLayer.frame = bounds
        }

        rimMask.lineWidth = edgeWidth
        rimMask.path = CGPath(
            roundedRect: bounds.insetBy(dx: outerInset, dy: outerInset),
            cornerWidth: max(0, radius - outerInset),
            cornerHeight: max(0, radius - outerInset),
            transform: nil
        )
        innerEdge.lineWidth = 0.75
        innerEdge.path = CGPath(
            roundedRect: bounds.insetBy(dx: innerInset, dy: innerInset),
            cornerWidth: max(0, radius - innerInset),
            cornerHeight: max(0, radius - innerInset),
            transform: nil
        )

        CATransaction.commit()
    }
}

private enum GlassTypographyRenderer {
    static func renderGlyph(
        _ glyph: Character,
        size: CGSize,
        font: NSFont,
        color: NSColor,
        scale: CGFloat
    ) -> CGImage? {
        makeContextImage(size: size, scale: scale) {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0.02, alpha: 0.48)
            shadow.shadowOffset = NSSize(width: 0, height: -1.5)
            shadow.shadowBlurRadius = max(2, font.pointSize * 0.035)

            let text = NSAttributedString(string: String(glyph), attributes: [
                .font: font,
                .foregroundColor: color,
                .shadow: shadow
            ])
            let textSize = text.size()
            text.draw(at: NSPoint(x: (size.width - textSize.width) * 0.5, y: (size.height - textSize.height) * 0.5))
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

/// Keeps the glass and unchanged digits stationary through every clock tick.
public final class GlassFlipCardView: NSView {
    let glassSurface = OpticalGlassView(frame: .zero)
    private let digitHostView = NSView(frame: .zero)
    private let periodLayer = CALayer()

    private struct DigitLayers {
        let outgoing = CALayer()
        let current = CALayer()

        init(host: CALayer) {
            for layer in [outgoing, current] {
                layer.isDoubleSided = false
                host.addSublayer(layer)
            }
            outgoing.opacity = 0
        }
    }

    private var digits: [DigitLayers] = []
    private var glyphImages: [Character: CGImage] = [:]
    private var glyphSize: CGSize = .zero
    private var renderedSize: CGSize = .zero
    private var renderedScale: CGFloat = 0

    private var currentText = ""
    private var currentPeriod: String?
    private var theme: GlassTheme = .clearFrost
    private var digitFontSize: CGFloat = 120
    private var transitionStyle: ClockTransitionStyle = .depthSlide
    private var digitFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: digitFontSize, weight: .semibold)
    }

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

        digitHostView.wantsLayer = true
        digitHostView.layer?.masksToBounds = true
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 900
        digitHostView.layer?.sublayerTransform = perspective
        glassSurface.addForegroundLayer(periodLayer)
        addSubview(digitHostView)
    }

    public override func layout() {
        super.layout()
        digitHostView.frame = bounds
        if renderedSize != bounds.size || renderedScale != currentScale {
            redraw()
        }
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    public func applyLayout(
        theme: GlassTheme,
        digitFontSize: CGFloat,
        cornerRadius: CGFloat,
        transitionStyle: ClockTransitionStyle = .depthSlide
    ) {
        glassSurface.configure(theme: theme)
        glassSurface.radius = cornerRadius
        self.transitionStyle = transitionStyle
        guard self.theme != theme || self.digitFontSize != digitFontSize else { return }
        self.theme = theme
        self.digitFontSize = digitFontSize
        renderedSize = .zero
        needsLayout = true
    }

    private var currentScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func redraw() {
        guard bounds.width >= 8, bounds.height >= 8, let host = digitHostView.layer else { return }
        renderedSize = bounds.size
        renderedScale = currentScale
        glyphImages.removeAll(keepingCapacity: true)

        let advance = NSAttributedString(string: "0", attributes: [.font: digitFont]).size().width
        glyphSize = CGSize(width: ceil(advance + max(6, digitFontSize * 0.24)), height: bounds.height)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while digits.count > currentText.count {
            let removed = digits.removeLast()
            removed.current.removeFromSuperlayer()
            removed.outgoing.removeFromSuperlayer()
        }
        while digits.count < currentText.count {
            digits.append(DigitLayers(host: host))
        }
        for (index, glyph) in currentText.enumerated() {
            let pair = digits[index]
            let offset = CGFloat(index) - CGFloat(digits.count - 1) * 0.5
            let center = CGPoint(x: bounds.midX + offset * advance, y: bounds.midY)
            for layer in [pair.outgoing, pair.current] {
                layer.removeAllAnimations()
                layer.bounds = CGRect(origin: .zero, size: glyphSize)
                layer.position = center
                layer.contentsScale = renderedScale
            }
            pair.outgoing.contents = nil
            pair.current.contents = image(for: glyph)
        }
        redrawPeriod()
        CATransaction.commit()
    }

    private func redrawPeriod() {
        periodLayer.frame = bounds
        periodLayer.contentsScale = renderedScale
        periodLayer.contents = GlassTypographyRenderer.renderPeriod(
            bounds: bounds,
            periodText: currentPeriod,
            theme: theme,
            digitFontSize: digitFontSize,
            scale: renderedScale
        )
    }

    private func image(for glyph: Character) -> CGImage? {
        if let cached = glyphImages[glyph] { return cached }
        let image = GlassTypographyRenderer.renderGlyph(
            glyph, size: glyphSize, font: digitFont, color: theme.digitColor, scale: renderedScale
        )
        glyphImages[glyph] = image
        return image
    }

    public func setText(_ newText: String, period: String?, animated: Bool) {
        let previousText = currentText
        let periodChanged = period != currentPeriod
        currentText = newText
        currentPeriod = period

        if previousText.count != newText.count || renderedSize != bounds.size || renderedScale != currentScale {
            redraw()
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if periodChanged { redrawPeriod() }

        for (index, glyphs) in zip(previousText, newText).enumerated() {
            let pair = digits[index]
            if animated {
                if glyphs.0 != glyphs.1, let image = image(for: glyphs.1) {
                    transition(pair, to: image)
                }
            } else {
                pair.current.removeAllAnimations()
                pair.outgoing.removeAllAnimations()
                pair.outgoing.contents = nil
                if glyphs.0 != glyphs.1 {
                    pair.current.contents = image(for: glyphs.1)
                }
            }
        }
        CATransaction.commit()
    }

    private struct DigitPose {
        var position: CGPoint
        var transform = CATransform3DIdentity
        var opacity: Float = 1
    }

    private func transition(_ pair: DigitLayers, to image: CGImage) {
        let current = pair.current
        let outgoing = pair.outgoing
        let center = DigitPose(position: current.position)

        // If an update arrives mid-transition, start from the digit's visible pose.
        let visible = current.presentation().map {
            DigitPose(position: $0.position, transform: $0.transform, opacity: $0.opacity)
        } ?? center

        current.removeAllAnimations()
        outgoing.removeAllAnimations()
        outgoing.contents = current.contents
        outgoing.position = center.position
        current.contents = image

        var exit = center
        exit.opacity = 0
        var entry = exit
        switch transitionStyle {
        case .depthSlide:
            let distance = bounds.height * 0.075
            exit.position.y += distance
            entry.position.y -= distance
        case .softDissolve:
            break
        case .subtleTilt:
            exit.transform = CATransform3DMakeRotation(0.27, 1, 0, 0)
            entry.transform = CATransform3DMakeRotation(-0.27, 1, 0, 0)
        }

        // The model layers already hold their end states, even if an animation is interrupted.
        animate(outgoing, from: visible, to: exit, duration: 0.18)
        animate(current, from: entry, to: center, duration: 0.24)
    }

    private func animate(_ layer: CALayer, from: DigitPose, to: DigitPose, duration: CFTimeInterval) {
        let values: [(String, Any, Any)] = [
            ("position", NSValue(point: from.position), NSValue(point: to.position)),
            ("transform", NSValue(caTransform3D: from.transform), NSValue(caTransform3D: to.transform)),
            ("opacity", from.opacity, to.opacity)
        ]
        let group = CAAnimationGroup()
        group.animations = values.map { key, fromValue, toValue in
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = fromValue
            animation.toValue = toValue
            return animation
        }
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "digitTransition")
    }
}
