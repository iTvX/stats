//
//  flow.swift
//  Battery
//
//  The picture in the popup: coloured ribbons that run from the power source to what uses the power.
//

import Cocoa
import Kit

internal extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
    }
}

/// Ribbon colours. White text has a contrast of at least 4.5 on each of them.
private enum Paint {
    static let adapter = NSColor(hex: 0x0F72D8)
    static let mac = NSColor(hex: 0x5C4BD9)
    static let charge = NSColor(hex: 0x12833F)
    static let drain = NSColor(hex: 0xC8540C)
    static let low = NSColor(hex: 0xC8262E)
    static let adapterToCharge = NSColor(hex: 0x0B7F86)
    static let drainToMac = NSColor(hex: 0xB5425F)
    static let lowToMac = NSColor(hex: 0xA32F66)
}

internal class PowerFlowView: NSView {
    private struct Node {
        let symbols: [String]
        let title: String
        let y: CGFloat
        var total: Double? = nil // W, on the end that two ribbons share
    }
    
    private struct Ribbon {
        let path: CGPath
        let colors: [NSColor] // from left to right
        let watts: Double?
        let y: CGFloat
        let height: CGFloat
    }
    
    private struct Scene {
        var ribbons: [Ribbon] = []
        var outline: CGPath
        var joint: NSColor? // colour of the end that two ribbons share
        var left: [Node] = []
        var right: [Node] = []
    }
    
    static let size = NSSize(width: 256, height: 104)
    /// Room around the picture for the soft glow.
    static let inset = NSSize(width: 12, height: 8)
    
    private static let node: CGFloat = 50
    private static let gap: CGFloat = 10
    private static let radius: CGFloat = 15
    private static let minRibbon: CGFloat = 42
    private static let step: CGFloat = 22
    
    private var flow: PowerFlow? = nil
    private var level: Double = 0
    private var scene: Scene? = nil
    private let marks = CALayer()
    
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: PowerFlowView.size.width + PowerFlowView.inset.width*2, height: PowerFlowView.size.height + PowerFlowView.inset.height*2)
    }
    
    init() {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.image)
        
        self.marks.frame = CGRect(origin: CGPoint(x: PowerFlowView.inset.width, y: PowerFlowView.inset.height), size: PowerFlowView.size)
        let fade = CAGradientLayer()
        fade.frame = self.marks.bounds
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        let (clear, solid) = (NSColor.clear.cgColor, NSColor.black.cgColor)
        fade.colors = [clear, solid, solid, clear, clear, solid, solid, clear]
        fade.locations = [0.20, 0.28, 0.33, 0.38, 0.62, 0.67, 0.72, 0.80]
        self.marks.mask = fade
        self.layer?.addSublayer(self.marks)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func setValue(_ flow: PowerFlow, level: Double) {
        guard flow != self.flow || level != self.level else { return }
        let changed = self.flow.map { $0.state != flow.state } ?? false
        self.flow = flow
        self.level = level
        
        let scene = self.makeScene(flow)
        self.scene = scene
        self.updateMarks(scene)
        let total = (scene.left + scene.right).compactMap { node in node.total.map { "\(node.title): \(self.formatTotal($0))" } }
        self.setAccessibilityLabel((total + scene.ribbons.enumerated().map { (index, ribbon) in
            let from = scene.left[min(index, scene.left.count-1)].title
            let to = scene.right[min(index, scene.right.count-1)].title
            return "\(from) → \(to)" + (ribbon.watts.map { ": \(self.format($0)) W" } ?? "")
        }).joined(separator: ", "))
        
        if changed && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            self.layer?.add(fade, forKey: "state")
        }
        self.needsDisplay = true
    }
    
    private func format(_ watts: Double) -> String {
        String(format: watts >= 99.95 ? "%.0f" : "%.1f", watts)
    }
    
    private func formatTotal(_ watts: Double) -> String {
        String(format: "%.0f W", watts)
    }
    
    // MARK: - Geometry
    
    private func makeScene(_ flow: PowerFlow) -> Scene {
        let (width, height, gap) = (PowerFlowView.size.width, PowerFlowView.size.height, PowerFlowView.gap)
        let low = self.level <= 0.2
        let drain = low ? Paint.low : Paint.drain
        let drainToMac = low ? Paint.lowToMac : Paint.drainToMac
        
        let adapter = { (y: CGFloat) in Node(symbols: ["powerplug.fill", "bolt.fill"], title: localizedString("Adapter"), y: y) }
        let battery = { (y: CGFloat) in Node(symbols: self.batterySymbols(charging: flow.state == .charging), title: localizedString("Battery"), y: y) }
        let mac = { (y: CGFloat) in Node(symbols: ["laptopcomputer"], title: "Mac", y: y) }
        
        guard flow.split else {
            let watts = flow.state == .charging ? flow.battery : flow.mac
            let thickness = 60 + 40*CGFloat(pow(min((watts ?? 10)/100, 1), 0.6))
            let rect = CGRect(x: 0, y: (height - thickness)/2, width: width, height: thickness)
            let path = CGPath(roundedRect: rect, cornerWidth: PowerFlowView.radius, cornerHeight: PowerFlowView.radius, transform: nil)
            let colors: [NSColor]
            switch flow.state {
            case .battery: colors = [drain, drainToMac, Paint.mac]
            case .charging: colors = [Paint.adapter, Paint.adapterToCharge, Paint.charge]
            default: colors = [Paint.adapter, Paint.mac]
            }
            return Scene(
                ribbons: [Ribbon(path: path, colors: colors, watts: watts, y: rect.midY, height: thickness)],
                outline: path,
                left: [flow.state == .battery ? battery(rect.midY) : adapter(rect.midY)],
                right: [flow.state == .charging ? battery(rect.midY) : mac(rect.midY)]
            )
        }
        
        // Two ribbons share the height by their power, but both stay high enough for a number.
        let space = height - gap
        let (top, bottom) = flow.state == .charging ? (flow.battery, flow.mac) : (flow.adapter, flow.battery)
        var first = space/2
        if let top, let bottom, top + bottom > 0 {
            let (a, b) = (pow(top, 0.6), pow(bottom, 0.6))
            first = min(max(space*CGFloat(a/(a+b)), PowerFlowView.minRibbon), space - PowerFlowView.minRibbon)
        }
        let second = space - first
        // The far ends stand apart by the gap, the joined ends touch: each ribbon runs through a middle line in between.
        let (firstMiddle, secondMiddle) = (gap/4 + first/2, gap/4 + first + gap/2 + second/2)
        let (firstEnd, secondEnd) = (first/2, first + gap + second/2)
        
        // Drawn with the joined end on the left. A weak adapter is the same picture mirrored.
        let mirror = flow.state == .assisted
        var flip = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0)
        let place = { (path: CGPath) -> CGPath in mirror ? (path.copy(using: &flip) ?? path) : path }
        let firstPath = place(self.splitPath(joined: gap/2...(gap/2 + first), top: 0...first, bottom: nil))
        let secondPath = place(self.splitPath(joined: (gap/2 + first - 1)...(height - gap/2), top: nil, bottom: (first + gap)...height))
        let outline = place(self.splitPath(joined: gap/2...(height - gap/2), top: 0...first, bottom: (first + gap)...height, joint: gap/2 + first))
        
        if mirror {
            var target = mac(height/2)
            target.total = flow.total
            return Scene(
                ribbons: [
                    Ribbon(path: firstPath, colors: [Paint.adapter, Paint.mac], watts: flow.adapter, y: firstMiddle, height: first),
                    Ribbon(path: secondPath, colors: [drain, drainToMac, Paint.mac], watts: flow.battery, y: secondMiddle, height: second)
                ],
                outline: outline, joint: Paint.mac, left: [adapter(firstEnd), battery(secondEnd)], right: [target]
            )
        }
        var source = adapter(height/2)
        source.total = flow.total
        return Scene(
            ribbons: [
                Ribbon(path: firstPath, colors: [Paint.adapter, Paint.adapterToCharge, Paint.charge], watts: flow.battery, y: firstMiddle, height: first),
                Ribbon(path: secondPath, colors: [Paint.adapter, Paint.mac], watts: flow.mac, y: secondMiddle, height: second)
            ],
            outline: outline, joint: Paint.adapter, left: [source], right: [battery(firstEnd), mac(secondEnd)]
        )
    }
    
    /// One or both ribbons that leave the joined end on the left. Only the outer corners are round.
    private func splitPath(joined: ClosedRange<CGFloat>, top: ClosedRange<CGFloat>?, bottom: ClosedRange<CGFloat>?, joint: CGFloat? = nil) -> CGPath {
        let width = PowerFlowView.size.width
        let (from, to) = (PowerFlowView.node, width - PowerFlowView.node)
        let middle = width/2
        let radius = PowerFlowView.radius
        let path = CGMutablePath()
        
        func right(_ y: CGFloat) {
            let start = path.currentPoint.y
            path.addCurve(to: CGPoint(x: to, y: y), control1: CGPoint(x: middle, y: start), control2: CGPoint(x: middle, y: y))
        }
        func left(_ y: CGFloat) {
            let start = path.currentPoint.y
            path.addCurve(to: CGPoint(x: from, y: y), control1: CGPoint(x: middle, y: start), control2: CGPoint(x: middle, y: y))
        }
        func end(_ range: ClosedRange<CGFloat>) {
            path.addArc(tangent1End: CGPoint(x: width, y: range.lowerBound), tangent2End: CGPoint(x: width, y: range.upperBound), radius: radius)
            path.addArc(tangent1End: CGPoint(x: width, y: range.upperBound), tangent2End: CGPoint(x: to, y: range.upperBound), radius: radius)
            path.addLine(to: CGPoint(x: to, y: range.upperBound))
        }
        
        path.move(to: CGPoint(x: from, y: joined.lowerBound))
        if let top {
            right(top.lowerBound)
            end(top)
            left(joint ?? joined.upperBound)
        }
        if let bottom {
            right(bottom.lowerBound)
            end(bottom)
            left(joined.upperBound)
        }
        if bottom != nil {
            path.addArc(tangent1End: CGPoint(x: 0, y: joined.upperBound), tangent2End: CGPoint(x: 0, y: joined.lowerBound), radius: radius)
        } else {
            path.addLine(to: CGPoint(x: 0, y: joined.upperBound))
        }
        if top != nil {
            path.addArc(tangent1End: CGPoint(x: 0, y: joined.lowerBound), tangent2End: CGPoint(x: from, y: joined.lowerBound), radius: radius)
        } else {
            path.addLine(to: CGPoint(x: 0, y: joined.lowerBound))
        }
        path.closeSubpath()
        return path
    }
    
    private func batterySymbols(charging: Bool) -> [String] {
        if charging { return ["battery.100percent.bolt", "battery.100.bolt"] }
        let step: Int
        switch self.level {
        case 0.88...: step = 100
        case 0.62..<0.88: step = 75
        case 0.37..<0.62: step = 50
        case 0.10..<0.37: step = 25
        default: step = 0
        }
        return ["battery.\(step)percent", "battery.\(step)", "battery.100"]
    }
    
    // MARK: - Drawing
    
    public override func draw(_ dirtyRect: NSRect) {
        guard let scene = self.scene, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let (width, height) = (PowerFlowView.size.width, PowerFlowView.size.height)
        
        ctx.saveGState()
        ctx.translateBy(x: PowerFlowView.inset.width, y: PowerFlowView.inset.height)
        
        let glow: CGFloat = self.isDarkMode ? 0.30 : 0.24
        scene.ribbons.forEach { ribbon in
            let color = ribbon.colors[ribbon.colors.count/2]
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 9, color: color.withAlphaComponent(glow).cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.addPath(ribbon.path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        
        if let joint = scene.joint {
            ctx.setFillColor(joint.cgColor)
            ctx.addPath(scene.outline)
            ctx.fillPath()
        }
        scene.ribbons.forEach { ribbon in
            ctx.saveGState()
            ctx.addPath(ribbon.path)
            ctx.clip()
            self.gradient(ctx, ribbon.colors, ribbon.colors.count == 3 ? [0.20, 0.52, 0.80] : [0.20, 0.80], to: CGPoint(x: width, y: 0))
            ctx.restoreGState()
        }
        
        ctx.saveGState()
        ctx.addPath(scene.outline)
        ctx.clip()
        self.gradient(ctx, [.white.withAlphaComponent(0.13), .white.withAlphaComponent(0), .black.withAlphaComponent(0.08)], [0, 0.5, 1], to: CGPoint(x: 0, y: height))
        ctx.restoreGState()
        
        ctx.saveGState()
        ctx.addPath(scene.outline)
        ctx.setLineWidth(0.75)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        self.gradient(ctx, [.white.withAlphaComponent(0.30), .white.withAlphaComponent(0.06)], [0, 1], to: CGPoint(x: 0, y: height))
        ctx.restoreGState()
        
        scene.ribbons.forEach { ribbon in
            guard let watts = ribbon.watts else { return }
            let text = NSMutableAttributedString(string: self.format(watts), attributes: [.font: roundedFont(18, .bold), .foregroundColor: NSColor.white])
            text.append(NSAttributedString(string: " W", attributes: [.font: roundedFont(12, .semibold), .foregroundColor: NSColor.white]))
            let size = text.size()
            text.draw(at: CGPoint(x: (width - size.width)/2, y: ribbon.y - size.height/2))
        }
        scene.left.forEach { self.draw($0, x: 26) }
        scene.right.forEach { self.draw($0, x: width - 26) }
        ctx.restoreGState()
    }
    
    private func gradient(_ ctx: CGContext, _ colors: [NSColor], _ stops: [CGFloat], to end: CGPoint) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: stops) else { return }
        ctx.drawLinearGradient(gradient, start: .zero, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    
    private func draw(_ node: Node, x: CGFloat) {
        // Long names get a smaller font and may reach into the ribbon, but not over the edge.
        func text(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: node.title, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white])
        }
        var title = text(10)
        if title.size().width > 48 {
            title = text(max(10*48/title.size().width, 8))
        }
        let size = title.size()
        let total = node.total.map { NSAttributedString(string: self.formatTotal($0), attributes: [.font: roundedFont(12, .bold), .foregroundColor: NSColor.white]) }
        let totalSize = total?.size() ?? .zero
        let (box, line): (CGFloat, CGFloat) = (17, ceil(size.height))
        let top = node.y - (box + 2 + line + ceil(totalSize.height))/2
        total?.draw(at: CGPoint(x: x - totalSize.width/2, y: top + box + 2 + line))
        title.draw(at: CGPoint(x: min(max(x - size.width/2, 4), PowerFlowView.size.width - 4 - size.width), y: top + box + 2))
        
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold).applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let image = node.symbols.lazy.compactMap({ NSImage(systemSymbolName: $0, accessibilityDescription: nil) }).first?.withSymbolConfiguration(config) else { return }
        image.draw(
            in: NSRect(x: x - image.size.width/2, y: top + (box - image.size.height)/2, width: image.size.width, height: image.size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
    }
    
    // MARK: - Direction marks
    
    /// Chevrons that travel with the power. Core Animation moves them, the app itself stays idle.
    private func updateMarks(_ scene: Scene) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        
        let layers = (self.marks.sublayers ?? []).filter { $0 is CAShapeLayer }
        if layers.count != scene.ribbons.count {
            layers.forEach { $0.removeFromSuperlayer() }
            scene.ribbons.forEach { _ in
                let clip = CAShapeLayer()
                clip.frame = self.marks.bounds
                clip.fillColor = nil
                clip.mask = CAShapeLayer()
                let chevrons = CAShapeLayer()
                chevrons.fillColor = NSColor.white.withAlphaComponent(0.20).cgColor
                clip.addSublayer(chevrons)
                self.marks.addSublayer(clip)
            }
        }
        for (clip, ribbon) in zip((self.marks.sublayers ?? []).compactMap({ $0 as? CAShapeLayer }), scene.ribbons) {
            (clip.mask as? CAShapeLayer)?.path = ribbon.path
            (clip.sublayers?.first as? CAShapeLayer)?.path = self.chevrons(ribbon)
        }
        self.animateMarks()
    }
    
    private func chevrons(_ ribbon: Ribbon) -> CGPath {
        let path = CGMutablePath()
        let height = ribbon.height + 10
        let (top, tip, line) = (ribbon.y - height/2, min(13, height*0.2), CGFloat(7))
        var x = -PowerFlowView.step*2
        while x < PowerFlowView.size.width + PowerFlowView.step {
            path.addLines(between: [
                CGPoint(x: x, y: top), CGPoint(x: x + line, y: top), CGPoint(x: x + line + tip, y: ribbon.y),
                CGPoint(x: x + line, y: top + height), CGPoint(x: x, y: top + height), CGPoint(x: x + tip, y: ribbon.y)
            ])
            path.closeSubpath()
            x += PowerFlowView.step
        }
        return path
    }
    
    private func animateMarks() {
        (self.marks.sublayers ?? []).compactMap { $0.sublayers?.first }.forEach { chevrons in
            guard self.window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                chevrons.removeAllAnimations()
                return
            }
            guard chevrons.animation(forKey: "move") == nil else { return }
            let move = CABasicAnimation(keyPath: "transform.translation.x")
            move.fromValue = 0
            move.toValue = PowerFlowView.step
            move.duration = 1.2
            move.repeatCount = .infinity
            move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            chevrons.add(move, forKey: "move")
        }
    }
    
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        self.animateMarks()
    }
    
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }
    
    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        self.needsDisplay = true
    }
}

internal func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
}
