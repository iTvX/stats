//
//  menubar.swift
//  Kit
//
//  Views for choosing how a module looks in the menu bar.
//

import Cocoa

public func moduleDescription(_ name: String) -> String {
    switch name {
    case "CPU": return localizedString("Processor load and the apps that use it most.")
    case "GPU": return localizedString("Graphics load and temperature.")
    case "RAM": return localizedString("Memory use and memory pressure.")
    case "Disk": return localizedString("Free space, read speed and write speed.")
    case "Sensors": return localizedString("Temperatures, power and fan speed.")
    case "Network": return localizedString("Download speed, upload speed and addresses.")
    case "Battery": return localizedString("Charge level, time left and battery health.")
    case "Bluetooth": return localizedString("Battery level of connected devices.")
    case "Clock": return localizedString("Date, time and other time zones.")
    case "Remote": return localizedString("Other devices monitored with System Stats.")
    default: return ""
    }
}

// MARK: - Header

// explains what the module shows and turns it on or off
internal class ModuleHeader: NSStackView {
    internal let control: NSSwitch = NSSwitch()
    private let module: String
    
    internal init(module: String, icon: NSImage?) {
        self.module = module
        super.init(frame: .zero)
        
        self.orientation = .horizontal
        self.alignment = .centerY
        self.spacing = Constants.Settings.margin
        self.edgeInsets = NSEdgeInsets(
            top: Constants.Settings.margin,
            left: Constants.Settings.margin,
            bottom: Constants.Settings.margin,
            right: Constants.Settings.margin
        )
        self.wantsLayer = true
        self.layer?.cornerRadius = Constants.Settings.margin
        self.updateLayer()
        
        let iconView = NSImageView()
        iconView.image = icon
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        iconView.contentTintColor = .controlAccentColor
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.widthAnchor.constraint(equalToConstant: 28).isActive = true
        
        let title = LabelField(localizedString("Show in the menu bar"), size: 13)
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .labelColor
        let description = LabelField(moduleDescription(module), size: 11)
        description.lineBreakMode = .byTruncatingTail
        description.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        let text = NSStackView(views: [title, description])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        
        self.control.controlSize = .regular
        self.control.target = self
        self.control.action = #selector(self.toggle)
        self.control.setAccessibilityLabel("\(localizedString(module)): \(localizedString("Show in the menu bar"))")
        
        self.addArrangedSubview(iconView)
        self.addArrangedSubview(text)
        self.addArrangedSubview(NSView())
        self.addArrangedSubview(self.control)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateLayer() {
        self.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.025).cgColor
    }
    
    @objc private func toggle(_ sender: NSSwitch) {
        NotificationCenter.default.post(name: .toggleModule, object: nil, userInfo: ["module": self.module, "state": sender.state == .on])
    }
}

// MARK: - Preview

// draws the active styles with their current values on a strip that looks like the menu bar
internal class MenuBarPreview: NSView {
    internal var enabled: Bool = true {
        didSet { self.needsDisplay = true }
    }
    
    private let widgets: [SWidget]
    private var timer: Timer?
    
    internal init(widgets: [SWidget]) {
        self.widgets = widgets
        super.init(frame: .zero)
        
        self.translatesAutoresizingMaskIntoConstraints = false
        self.heightAnchor.constraint(equalToConstant: 38).isActive = true
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.image)
        self.setAccessibilityLabel(localizedString("Preview"))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        self.timer?.invalidate()
    }
    
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        self.timer?.invalidate()
        self.timer = nil
        guard self.window != nil else { return }
        
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.window?.occlusionState.contains(.visible) == true else { return }
            self.needsDisplay = true
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        let active = self.enabled ? self.activeWidgets() : []
        let appearance = active.first?.item.effectiveAppearance ?? self.effectiveAppearance
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let ink: NSColor = isDark ? .white : .black
        
        let strip = NSBezierPath(roundedRect: self.bounds, xRadius: 8, yRadius: 8)
        let colors: [NSColor] = isDark ? [
            NSColor(srgbRed: 0.16, green: 0.24, blue: 0.42, alpha: 1), NSColor(srgbRed: 0.31, green: 0.24, blue: 0.45, alpha: 1)
        ] : [
            NSColor(srgbRed: 0.80, green: 0.88, blue: 0.97, alpha: 1), NSColor(srgbRed: 0.90, green: 0.86, blue: 0.97, alpha: 1)
        ]
        NSGradient(colors: colors)?.draw(in: strip, angle: 0)
        
        var x = self.bounds.maxX - 14
        for name in ["switch.2", "magnifyingglass", "wifi"] {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium).applying(.init(paletteColors: [ink.withAlphaComponent(0.35)]))
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { continue }
            x -= image.size.width
            image.draw(in: NSRect(x: x, y: (self.bounds.height - image.size.height)/2, width: image.size.width, height: image.size.height))
            x -= 12
        }
        
        let message = !self.enabled ?
            localizedString("This is turned off, so nothing is shown in the menu bar.") :
            (active.isEmpty ? localizedString("Nothing is shown in the menu bar yet. Choose a style below.") : localizedString("Preview"))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: ink.withAlphaComponent(active.isEmpty ? 0.8 : 0.45)
        ]
        let size = message.size(withAttributes: attributes)
        message.draw(at: NSPoint(x: 14, y: (self.bounds.height - size.height)/2), withAttributes: attributes)
        
        for widget in active.reversed() {
            guard let image = self.snapshot(widget.item, appearance: appearance) else { continue }
            x -= image.size.width
            guard x > 14 + size.width else { break }
            image.draw(in: NSRect(x: x, y: (self.bounds.height - image.size.height)/2, width: image.size.width, height: image.size.height))
            x -= 4
        }
    }
    
    // separate menu bar items are listed in the order they have on the screen
    private func activeWidgets() -> [SWidget] {
        let list = self.widgets.filter({ $0.isActive }).sorted(by: { $0.position < $1.position })
        let windows = list.compactMap({ $0.item.window })
        guard windows.count == list.count, Set(windows.map({ $0.frame.minX })).count == list.count else { return list }
        return list.sorted(by: { ($0.item.window?.frame.minX ?? 0) < ($1.item.window?.frame.minX ?? 0) })
    }
    
    // a separate bitmap, because some widgets cut their text out of what is already drawn
    private func snapshot(_ view: NSView, appearance: NSAppearance) -> NSImage? {
        let size = view.bounds.size
        let scale = self.window?.backingScaleFactor ?? 2
        guard size.width >= 1, size.height >= 1, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(ceil(size.width * scale)),
            pixelsHigh: Int(ceil(size.height * scale)),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = size
        
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        appearance.performAsCurrentDrawingAppearance {
            self.render(view)
        }
        
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
    
    // some widgets draw with subviews
    private func render(_ view: NSView) {
        view.draw(view.bounds)
        for subview in view.subviews where !subview.isHidden {
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: subview.frame.origin.x - subview.bounds.origin.x, yBy: subview.frame.origin.y - subview.bounds.origin.y)
            transform.concat()
            self.render(subview)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

// MARK: - Styles

// all styles of the module as named tiles, a click shows or hides the style
internal class StyleGallery: NSStackView {
    private static let columns: Int = 4
    
    private let module: String
    private let widgets: [SWidget]
    private let callback: () -> Void
    
    internal init(module: String, widgets: [SWidget], callback: @escaping () -> Void) {
        self.module = module
        self.widgets = widgets
        self.callback = callback
        super.init(frame: .zero)
        
        self.orientation = .vertical
        self.spacing = Constants.Settings.margin
        self.translatesAutoresizingMaskIntoConstraints = false
        
        for start in stride(from: 0, to: widgets.count, by: StyleGallery.columns) {
            var views: [NSView] = widgets[start..<min(start + StyleGallery.columns, widgets.count)].map { (w: SWidget) in
                let tile = StyleTile(type: w.type, image: w.image, isActive: w.isActive)
                tile.target = self
                tile.action = #selector(self.toggle)
                return tile
            }
            while views.count < StyleGallery.columns {
                views.append(NSView())
            }
            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = Constants.Settings.margin
            self.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @objc private func toggle(_ sender: StyleTile) {
        guard let widget = self.widgets.first(where: { $0.type == sender.type }) else { return }
        let state = sender.state == .on
        
        var order = self.widgets.filter({ $0.isActive && $0.type != widget.type }).sorted(by: { $0.position < $1.position })
        if state {
            order.append(widget)
        }
        StyleGallery.save(order, of: self.widgets)
        
        widget.toggle(state)
        NotificationCenter.default.post(name: .widgetRearrange, object: nil, userInfo: ["module": self.module])
        self.callback()
    }
    
    // active styles first, in the given order
    internal static func save(_ active: [SWidget], of widgets: [SWidget]) {
        let inactive = widgets.filter({ w in !active.contains(where: { $0.type == w.type }) }).sorted(by: { $0.position < $1.position })
        for (i, widget) in (active + inactive).enumerated() {
            widget.position = i
        }
    }
}

internal class StyleTile: NSButton {
    internal let type: widget_t
    private let preview: NSImage
    private var hovered: Bool = false
    
    internal init(type: widget_t, image: NSImage, isActive: Bool) {
        self.type = type
        self.preview = image
        super.init(frame: .zero)
        
        self.title = type.name()
        self.setButtonType(.pushOnPushOff)
        self.isBordered = false
        self.state = isActive ? .on : .off
        self.translatesAutoresizingMaskIntoConstraints = false
        self.heightAnchor.constraint(equalToConstant: 74).isActive = true
        self.setContentHuggingPriority(.defaultLow, for: .horizontal)
        self.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.setAccessibilityRole(.checkBox)
        self.setAccessibilityLabel(type.name())
        self.addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .mouseEnteredAndExited, .inVisibleRect], owner: self, userInfo: nil))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var focusRingMaskBounds: NSRect { self.bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: self.bounds, xRadius: 8, yRadius: 8).fill()
    }
    
    override func mouseEntered(with event: NSEvent) {
        self.hovered = true
        self.needsDisplay = true
    }
    
    override func mouseExited(with event: NSEvent) {
        self.hovered = false
        self.needsDisplay = true
    }
    
    override func draw(_ dirtyRect: NSRect) {
        let isOn = self.state == .on
        
        let body = NSBezierPath(roundedRect: self.bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        (isOn ? NSColor.controlAccentColor.withAlphaComponent(0.10) : NSColor.labelColor.withAlphaComponent(self.hovered ? 0.07 : 0.03)).set()
        body.fill()
        (isOn ? NSColor.controlAccentColor : NSColor.separatorColor).set()
        body.lineWidth = isOn ? 1.5 : 1
        body.stroke()
        
        // the style pictures are made for a white background
        let maxSize = NSSize(width: self.bounds.width - 44, height: 24)
        let scale = min(1, maxSize.width/max(1, self.preview.size.width), maxSize.height/max(1, self.preview.size.height))
        let size = NSSize(width: self.preview.size.width*scale, height: self.preview.size.height*scale)
        let center = NSPoint(x: self.bounds.midX, y: self.isFlipped ? 29 : self.bounds.height - 29)
        let chip = NSRect(x: center.x - size.width/2 - 5, y: center.y - 14, width: size.width + 10, height: 28)
        NSColor.white.set()
        NSBezierPath(roundedRect: chip, xRadius: 4, yRadius: 4).fill()
        self.preview.draw(
            in: NSRect(x: center.x - size.width/2, y: center.y - size.height/2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
        
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        (self.title as NSString).draw(
            in: NSRect(x: 6, y: self.isFlipped ? self.bounds.height - 23 : 7, width: self.bounds.width - 12, height: 16),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: isOn ? .semibold : .regular),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style
            ]
        )
        
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium).applying(
            .init(paletteColors: isOn ? [.white, .controlAccentColor] : [.tertiaryLabelColor])
        )
        if let mark = NSImage(systemSymbolName: isOn ? "checkmark.circle.fill" : "circle", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            mark.draw(
                in: NSRect(
                    x: self.bounds.maxX - mark.size.width - 6,
                    y: self.isFlipped ? 6 : self.bounds.maxY - mark.size.height - 6,
                    width: mark.size.width,
                    height: mark.size.height
                ),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        }
    }
}

// MARK: - Options

// options of one active style
internal class StyleOptions: NSStackView {
    internal init(widget: SWidget, canMoveLeft: Bool, canMoveRight: Bool, move: @escaping (Int) -> Void, openData: @escaping () -> Void) {
        self.move = move
        self.openData = openData
        super.init(frame: .zero)
        
        self.orientation = .vertical
        self.alignment = .leading
        self.spacing = 6
        self.translatesAutoresizingMaskIntoConstraints = false
        
        let title = LabelField(widget.type.name(), size: 13)
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .labelColor
        
        let header = NSStackView(views: [title, NSView()])
        header.orientation = .horizontal
        header.edgeInsets = NSEdgeInsets(top: 6, left: 4, bottom: 0, right: 4)
        if canMoveLeft || canMoveRight {
            header.addArrangedSubview(self.button("chevron.left", localizedString("Move left"), #selector(self.moveEarlier), canMoveLeft))
            header.addArrangedSubview(self.button("chevron.right", localizedString("Move right"), #selector(self.moveLater), canMoveRight))
        }
        self.add(header)
        
        if widget.type == .text {
            self.add(PreferencesSection([
                PreferencesRow(
                    localizedString("Text widget value"),
                    localizedString("You can write the text in the Data tab."),
                    component: self.buttonView(#selector(self.showData), text: localizedString("Data"))
                )
            ]))
            return
        }
        
        let settings = widget.item.settings()
        if settings.subviews.isEmpty {
            self.add(PreferencesSection([
                PreferencesRow(localizedString("This style has no options."), component: NSView())
            ]))
        } else {
            self.add(settings)
        }
    }
    
    private let move: (Int) -> Void
    private let openData: () -> Void
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func add(_ view: NSView) {
        self.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
    }
    
    private func button(_ symbol: String, _ title: String, _ action: Selector, _ isEnabled: Bool) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(), target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.toolTip = title
        button.isEnabled = isEnabled
        return button
    }
    
    @objc private func moveEarlier() { self.move(-1) }
    @objc private func moveLater() { self.move(1) }
    @objc private func showData() { self.openData() }
}
