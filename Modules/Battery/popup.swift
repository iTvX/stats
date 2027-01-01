//
//  popup.swift
//  Battery
//
//  Created by Serhiy Mytrovtsiy on 06/06/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class Popup: PopupWrapper {
    private static let maxFlowAge: TimeInterval = 10
    
    private var titleField: NSTextField? = nil
    private var timeField: NSTextField? = nil
    private var levelField: NSTextField? = nil
    private var levelBar: BarView? = nil
    private var flowView: PowerFlowView? = nil
    private var captionField: NSTextField? = nil
    
    private var healthField: NSTextField? = nil
    private var cyclesField: NSTextField? = nil
    private var temperatureField: NSTextField? = nil
    
    private var processesView: NSView? = nil
    private var processes: [AppRow] = []
    
    private var detailsView: NSView? = nil
    private var detailsArrow: NSImageView? = nil
    private var powerField: NSTextField? = nil
    private var currentField: NSTextField? = nil
    private var voltageField: NSTextField? = nil
    private var maxCapacityField: NSTextField? = nil
    private var designedCapacityField: NSTextField? = nil
    private var adapterView: NSView? = nil
    private var adapterPowerField: NSTextField? = nil
    private var adapterCurrentField: NSTextField? = nil
    private var adapterVoltageField: NSTextField? = nil
    
    private let usageCache = PopupCache<Battery_Usage>()
    private let flowCache = PopupCache<PowerFlow>()
    private var flowTime: TimeInterval = 0
    private let processesCache = PopupCache<[TopProcess]>()
    
    private let duration: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        return formatter
    }()
    
    private var numberOfProcesses: Int {
        Store.shared.int(key: "\(self.title)_processes", defaultValue: 3)
    }
    private var detailsState: Bool {
        get { Store.shared.bool(key: "\(self.title)_popupDetails", defaultValue: false) }
        set { Store.shared.set(key: "\(self.title)_popupDetails", value: newValue) }
    }
    
    public init(_ module: ModuleType) {
        super.init(module, frame: NSRect(x: 0, y: 0, width: Constants.Popup.width, height: 0))
        
        self.spacing = Constants.Popup.margins
        self.orientation = .vertical
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func loadContent() {
        self.addSection(self.initState())
        self.addSection(self.initHealth())
        if let view = self.initProcesses() {
            self.addSection(view)
        }
        self.addSection(self.initDetails())
        
        self.resizeToFitContent()
    }
    
    public override func unloadContent() {
        self.titleField = nil
        self.timeField = nil
        self.levelField = nil
        self.levelBar = nil
        self.flowView = nil
        self.captionField = nil
        self.healthField = nil
        self.cyclesField = nil
        self.temperatureField = nil
        self.processesView = nil
        self.processes = []
        self.detailsView = nil
        self.detailsArrow = nil
        self.powerField = nil
        self.currentField = nil
        self.voltageField = nil
        self.maxCapacityField = nil
        self.designedCapacityField = nil
        self.adapterView = nil
        self.adapterPowerField = nil
        self.adapterCurrentField = nil
        self.adapterVoltageField = nil
    }
    
    public override func appear() {
        self.replay(self.processesCache, render: self.renderProcesses)
        self.replay(self.usageCache, render: self.render)
    }
    
    public override func disappear() {
        self.processes.forEach { $0.setLock(false) }
    }
    
    // MARK: - Views
    
    private func initState() -> NSView {
        let card = CardView()
        let margin = CardView.margin
        
        let title = self.label(size: 18, weight: .bold)
        let time = self.label(size: 12, weight: .medium)
        let level = self.label(size: 30, weight: .bold)
        level.setContentCompressionResistancePriority(.required, for: .horizontal)
        level.setContentHuggingPriority(.required, for: .horizontal)
        
        let state = NSStackView(views: [title, time])
        state.orientation = .vertical
        state.alignment = .leading
        state.spacing = 1
        
        let header = NSStackView(views: [state, level])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .fill
        header.spacing = 6
        
        let bar = BarView()
        bar.heightAnchor.constraint(equalToConstant: 6).isActive = true
        
        let flow = PowerFlowView()
        
        let caption = self.label(size: 11, color: .secondaryLabelColor)
        caption.alignment = .center
        
        card.stack.addArrangedSubview(header)
        card.stack.addArrangedSubview(bar)
        card.stack.addArrangedSubview(flow)
        card.stack.addArrangedSubview(caption)
        card.stack.setCustomSpacing(8, after: header)
        card.stack.setCustomSpacing(margin - PowerFlowView.inset.height, after: bar)
        card.stack.setCustomSpacing(margin - PowerFlowView.inset.height, after: flow)
        [header, bar, caption].forEach {
            $0.widthAnchor.constraint(equalTo: card.stack.widthAnchor, constant: -margin*2).isActive = true
        }
        
        self.titleField = title
        self.timeField = time
        self.levelField = level
        self.levelBar = bar
        self.flowView = flow
        self.captionField = caption
        
        return card
    }
    
    private func initHealth() -> NSView {
        let card = CardView()
        let row = NSStackView()
        row.orientation = .horizontal
        row.distribution = .fill
        row.spacing = 0
        
        var columns: [NSView] = []
        let fields = ["Health", "Cycles", "Temperature"].map { key -> NSTextField in
            let value = self.label("—", size: 15, weight: .bold)
            let name = self.label(localizedString(key), size: 10, color: .secondaryLabelColor)
            [value, name].forEach { $0.alignment = .center }
            
            let column = NSStackView(views: [value, name])
            column.orientation = .vertical
            column.spacing = 1
            [value, name].forEach { $0.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -2).isActive = true }
            name.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            name.allowsDefaultTighteningForTruncation = true
            
            if !columns.isEmpty {
                let line = ColorBox(.separatorColor)
                line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                line.heightAnchor.constraint(equalToConstant: 26).isActive = true
                row.addArrangedSubview(line)
            }
            row.addArrangedSubview(column)
            columns.append(column)
            return value
        }
        columns.dropFirst().forEach {
            // Equal columns, unless a long name needs more room.
            let width = $0.widthAnchor.constraint(equalTo: columns[0].widthAnchor)
            width.priority = .defaultLow + 1
            width.isActive = true
        }
        
        card.stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: card.stack.widthAnchor, constant: -CardView.margin*2).isActive = true
        
        (self.healthField, self.cyclesField, self.temperatureField) = (fields[0], fields[1], fields[2])
        
        return card
    }
    
    private func initProcesses() -> NSView? {
        let count = self.numberOfProcesses
        guard count > 0 else { return nil }
        
        let card = CardView(spacing: 4)
        card.stack.alignment = .leading
        card.stack.addArrangedSubview(self.label(localizedString("Using the most power"), size: 11, weight: .medium, color: .secondaryLabelColor))
        self.processes = (0..<count).map { _ in
            let row = AppRow()
            card.stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: card.stack.widthAnchor, constant: -CardView.margin*2).isActive = true
            return row
        }
        
        self.processesView = card
        return card
    }
    
    private func initDetails() -> NSView {
        let card = CardView(spacing: 10)
        
        let title = self.label(localizedString("Voltage, current, capacity, adapter"), size: 11, color: .secondaryLabelColor)
        let arrow = NSImageView()
        arrow.contentTintColor = .secondaryLabelColor
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)
        
        let header = NSStackView(views: [title, arrow])
        header.orientation = .horizontal
        header.distribution = .fill
        card.stack.addArrangedSubview(header)
        
        let content = NSStackView()
        content.orientation = .vertical
        content.spacing = 12
        
        let battery = self.detailsSection(localizedString("Battery"), ["Power", "Current", "Voltage", "Max capacity", "Designed capacity"])
        self.powerField = battery.fields[0]
        self.currentField = battery.fields[1]
        self.voltageField = battery.fields[2]
        self.maxCapacityField = battery.fields[3]
        self.designedCapacityField = battery.fields[4]
        
        let adapter = self.detailsSection(localizedString("Power adapter"), ["Power", "Current", "Voltage"])
        self.adapterPowerField = adapter.fields[0]
        self.adapterCurrentField = adapter.fields[1]
        self.adapterVoltageField = adapter.fields[2]
        
        [battery.view, adapter.view].forEach {
            content.addArrangedSubview($0)
            $0.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        card.stack.addArrangedSubview(content)
        [header, content].forEach {
            $0.widthAnchor.constraint(equalTo: card.stack.widthAnchor, constant: -CardView.margin*2).isActive = true
        }
        
        // The whole row is the button.
        let button = NSButton(title: title.stringValue, target: self, action: #selector(self.toggleDetails))
        button.isTransparent = true
        button.focusRingType = .none
        button.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            button.topAnchor.constraint(equalTo: card.topAnchor),
            button.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: 6)
        ])
        
        self.detailsView = content
        self.adapterView = adapter.view
        self.detailsArrow = arrow
        self.showDetails(self.detailsState)
        
        return card
    }
    
    private func detailsSection(_ title: String, _ keys: [String]) -> (view: NSView, fields: [NSTextField]) {
        let view = NSStackView()
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 4
        view.addArrangedSubview(self.label(title, size: 11, weight: .semibold))
        
        let fields = keys.map { key -> NSTextField in
            let name = self.label(localizedString(key), size: 11, color: .secondaryLabelColor)
            let value = self.label("—", size: 11, weight: .medium)
            value.setContentCompressionResistancePriority(.required, for: .horizontal)
            value.setContentHuggingPriority(.required, for: .horizontal)
            let row = NSStackView(views: [name, value])
            row.orientation = .horizontal
            row.distribution = .fill
            view.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
            return value
        }
        return (view, fields)
    }
    
    private func label(_ text: String = "", size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }
    
    // MARK: - Updates
    
    public func usageCallback(_ value: Battery_Usage) {
        self.apply(value, to: self.usageCache, render: self.render)
    }
    
    public func powerCallback(_ value: PowerFlow) {
        let time = ProcessInfo.processInfo.systemUptime
        self.apply(value, to: self.flowCache) { [weak self] _ in
            guard let self, let usage = self.usageCache.value else { return }
            self.flowTime = time
            self.render(usage)
        }
    }
    
    private func render(_ value: Battery_Usage) {
        // The live readings start with the popup. Until the first one arrives the regular readings are used.
        var flow = PowerFlow(PowerReading(value))
        if let live = self.flowCache.value, ProcessInfo.processInfo.systemUptime - self.flowTime < Popup.maxFlowAge {
            flow = live
        }
        
        self.renderState(value, flow)
        self.renderDetails(value, flow)
        
        let known = value.designedCapacity > 1 && value.maxCapacity > 1
        self.healthField?.stringValue = known ? "\(value.health)%" : "—"
        self.cyclesField?.stringValue = known ? "\(value.cycles)" : "—"
        self.temperatureField?.stringValue = value.temperature.map { temperature($0) } ?? "—"
    }
    
    private func renderState(_ value: Battery_Usage, _ flow: PowerFlow) {
        let level = min(abs(value.level), 1)
        let low = flow.draining && level <= 0.2
        
        let title: String
        let time: String
        let caption: String
        let color: NSColor
        switch flow.state {
        case .battery, .assisted:
            title = localizedString("Discharging")
            // macOS gives no time while an adapter is connected, the battery itself does.
            let minutes = value.timeToEmpty != 0 ? value.timeToEmpty : flow.timeToEmpty ?? 0
            time = self.time(minutes).map { localizedString("Time left", $0) } ?? localizedString("Calculating")
            if flow.state == .assisted {
                caption = localizedString("Charger too weak, the battery helps out")
            } else if flow.connected {
                caption = localizedString("Plugged in, but running on battery")
            } else {
                caption = localizedString(low ? "Low battery, connect power" : "Not plugged in")
            }
            color = low ? .batteryLow : .batteryDrain
        case .charging:
            title = localizedString("Charging")
            time = self.time(value.timeToCharge).map { localizedString("Time until full", $0) } ?? localizedString("Calculating")
            caption = localizedString("Power runs the Mac and charges the battery")
            color = .batteryCharge
        case .external:
            title = localizedString("On power")
            time = localizedString(value.isCharged && level >= 1 ? "Fully charged" : "Level stays the same")
            caption = localizedString("The battery is resting")
            color = .batteryExternal
        }
        
        self.titleField?.stringValue = title
        self.titleField?.textColor = color
        self.timeField?.stringValue = time
        
        let percentage = NSMutableAttributedString(string: "\(level.percent)", attributes: [.font: roundedFont(30, .bold), .foregroundColor: NSColor.labelColor])
        percentage.append(NSAttributedString(string: "%", attributes: [.font: roundedFont(16, .semibold), .foregroundColor: NSColor.labelColor]))
        self.levelField?.attributedStringValue = percentage
        self.levelField?.toolTip = value.currentCapacity > 0 ? "\(value.currentCapacity) mAh" : nil
        self.levelBar?.setValue(level, color: color)
        
        self.flowView?.setValue(flow, level: level)
        
        self.captionField?.stringValue = caption
        self.captionField?.toolTip = caption
        self.captionField?.textColor = low ? color : .secondaryLabelColor
        self.captionField?.font = .systemFont(ofSize: 11, weight: low ? .semibold : .regular)
    }
    
    private func renderDetails(_ value: Battery_Usage, _ flow: PowerFlow) {
        self.powerField?.stringValue = flow.battery.map { "\($0.roundTo(decimalPlaces: 1)) W" } ?? "—"
        self.currentField?.stringValue = "\(value.current) mA"
        self.voltageField?.stringValue = "\(value.voltage.roundTo(decimalPlaces: 2)) V"
        self.maxCapacityField?.stringValue = "\(value.maxCapacity) mAh"
        self.designedCapacityField?.stringValue = "\(value.designedCapacity) mAh"
        
        let connected = flow.connected
        if self.adapterView?.isHidden != !connected {
            self.adapterView?.isHidden = !connected
            if self.contentLoaded { self.resizeToFitContent() }
        }
        guard connected else { return }
        
        let adapter = flow.state == .battery ? value.adapterPower : flow.adapter ?? value.adapterPower
        var power: [String] = adapter > 0 || flow.state == .battery ? ["\(adapter.roundTo(decimalPlaces: 1)) W"] : []
        if value.ACwatts > 0 {
            power.append("\(value.ACwatts) W")
        }
        self.adapterPowerField?.stringValue = power.isEmpty ? "—" : power.joined(separator: " / ")
        self.adapterCurrentField?.stringValue = value.adapterVoltage > 0 ? "\(Int(adapter/value.adapterVoltage*1000)) mA" : "—"
        self.adapterCurrentField?.toolTip = "\(localizedString("Charging")): \(value.chargingCurrent) mA"
        self.adapterVoltageField?.stringValue = value.adapterVoltage > 0 ? "\(value.adapterVoltage.roundTo(decimalPlaces: 2)) V" : "—"
        self.adapterVoltageField?.toolTip = "\(localizedString("Charging")): \((Double(value.chargingVoltage)/1000).roundTo(decimalPlaces: 2)) V"
    }
    
    private func time(_ minutes: Int) -> String? {
        minutes > 0 ? self.duration.string(from: TimeInterval(minutes*60)) : nil
    }
    
    public func processCallback(_ list: [TopProcess]) {
        self.apply(list, to: self.processesCache, render: self.renderProcesses)
    }
    
    private func renderProcesses(_ list: [TopProcess]) {
        // A quiet Mac must not show full bars, so the scale never gets too small.
        let scale = max(list.map { $0.usage }.max() ?? 0, 5)
        for (index, row) in self.processes.enumerated() {
            row.set(index < list.count ? list[index] : nil, scale: scale)
        }
    }
    
    public func numberOfProcessesUpdated() {
        DispatchQueue.main.async(execute: {
            guard self.contentLoaded, self.processes.count != self.numberOfProcesses else { return }
            let index = self.processesView.flatMap { self.arrangedSubviews.firstIndex(of: $0) } ?? 2
            self.processesView?.removeFromSuperview()
            self.processesView = nil
            self.processes = []
            if let view = self.initProcesses() {
                self.addSection(view, at: index)
            }
            self.processesCache.initialized = false
            self.resizeToFitContent()
        })
    }
    
    @objc private func toggleDetails() {
        self.detailsState.toggle()
        self.showDetails(self.detailsState)
        self.resizeToFitContent()
    }
    
    private func showDetails(_ state: Bool) {
        self.detailsView?.isHidden = !state
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        self.detailsArrow?.image = NSImage(systemSymbolName: state ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        let view = SettingsContainerView()
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Keyboard shortcut"), component: KeyboardShartcutView(
                callback: self.setKeyboardShortcut,
                value: self.keyboardShortcut
            ))
        ]))
        
        return view
    }
}

private extension PowerReading {
    init(_ value: Battery_Usage) {
        let power = abs(value.batteryPower)
        self.init(
            connected: !value.isBatteryPowered && value.powerSource != "UPS Power",
            charging: value.isCharging,
            current: value.current,
            voltage: value.voltage,
            adapter: value.adapterPower > 0 ? value.adapterPower : nil,
            battery: value.isCharging || power == 0 ? nil : power,
            charge: value.isCharging && power > 0 ? power : nil
        )
    }
}

private extension NSColor {
    static let batteryExternal = NSColor.state(dark: 0x3BA7FF, light: 0x0A74DA)
    static let batteryCharge = NSColor.state(dark: 0x34D073, light: 0x107A3C)
    static let batteryDrain = NSColor.state(dark: 0xFF9533, light: 0xBF4E06)
    static let batteryLow = NSColor.state(dark: 0xFF6259, light: 0xCF222B)
    // The window is translucent, so the card brings its own ground. Only the light window before macOS 26 is solid white.
    static let card = NSColor(name: nil) {
        if #available(macOS 26.0, *) {
            return $0.isDark ? .black.withAlphaComponent(0.34) : .white.withAlphaComponent(0.55)
        }
        return $0.isDark ? NSColor(hex: 0x232326).withAlphaComponent(0.75) : .black.withAlphaComponent(0.04)
    }
    static let cardBorder = NSColor(name: nil) {
        if $0.isDark { return .white.withAlphaComponent(0.10) }
        if #available(macOS 26.0, *) { return .white.withAlphaComponent(0.55) }
        return .black.withAlphaComponent(0.06)
    }
    static let track = NSColor(name: nil) { $0.isDark ? .white.withAlphaComponent(0.10) : .black.withAlphaComponent(0.08) }
    
    private static func state(dark: Int, light: Int) -> NSColor {
        NSColor(name: nil) { NSColor(hex: $0.isDark ? dark : light) }
    }
}

private extension NSAppearance {
    var isDark: Bool {
        self.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

private class CardView: NSView {
    static let margin: CGFloat = 12
    
    let stack = NSStackView()
    
    init(spacing: CGFloat = 8) {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer?.cornerRadius = 14
        self.layer?.cornerCurve = .continuous
        self.layer?.borderWidth = 0.5
        
        self.stack.orientation = .vertical
        self.stack.spacing = spacing
        self.stack.edgeInsets = NSEdgeInsets(top: CardView.margin, left: CardView.margin, bottom: CardView.margin, right: CardView.margin)
        self.stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.stack)
        NSLayoutConstraint.activate([
            self.stack.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.stack.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.stack.topAnchor.constraint(equalTo: self.topAnchor),
            self.stack.bottomAnchor.constraint(equalTo: self.bottomAnchor)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var wantsUpdateLayer: Bool { true }
    
    override func updateLayer() {
        self.layer?.backgroundColor = NSColor.card.cgColor
        self.layer?.borderColor = NSColor.cardBorder.cgColor
    }
}

private class ColorBox: NSView {
    private let color: NSColor
    
    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        self.wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var wantsUpdateLayer: Bool { true }
    
    override func updateLayer() {
        self.layer?.backgroundColor = self.color.cgColor
    }
}

private class BarView: NSView {
    private var value: Double = 0
    private var color: NSColor = .tertiaryLabelColor
    
    func setValue(_ value: Double, color: NSColor) {
        guard value != self.value || color != self.color else { return }
        self.value = value
        self.color = color
        self.needsDisplay = true
    }
    
    override func draw(_ dirtyRect: NSRect) {
        let radius = self.bounds.height/2
        NSColor.track.setFill()
        NSBezierPath(roundedRect: self.bounds, xRadius: radius, yRadius: radius).fill()
        
        guard self.value > 0 else { return }
        var fill = self.bounds
        fill.size.width = max(self.bounds.width*min(self.value, 1), self.bounds.height)
        if isRTL {
            fill.origin.x = self.bounds.maxX - fill.width
        }
        self.color.setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }
}

/// An app and how much power it uses. A click holds the row and offers to quit the app, as in the other popups.
private class AppRow: NSView {
    private var pid: Int? = nil
    private var lock: Bool = false
    
    private let icon = NSImageView()
    private let kill = NSButton()
    private let name = NSTextField(labelWithString: "")
    private let bar = BarView()
    
    init() {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer?.cornerRadius = 5
        
        self.icon.imageScaling = .scaleProportionallyUpOrDown
        self.kill.image = iconFromSymbol(name: "xmark", scale: .small)
        self.kill.contentTintColor = .secondaryLabelColor
        self.kill.isBordered = false
        self.kill.focusRingType = .none
        self.kill.toolTip = localizedString("Kill process")
        self.kill.target = self
        self.kill.action = #selector(self.killProcess)
        self.kill.isHidden = true
        self.name.font = .systemFont(ofSize: 12)
        self.name.lineBreakMode = .byTruncatingTail
        self.name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.bar.isHidden = true
        
        [self.icon, self.kill, self.name, self.bar].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            self.addSubview($0)
        }
        NSLayoutConstraint.activate([
            self.heightAnchor.constraint(equalToConstant: 22),
            self.icon.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.icon.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.icon.widthAnchor.constraint(equalToConstant: 18),
            self.icon.heightAnchor.constraint(equalToConstant: 18),
            self.kill.centerXAnchor.constraint(equalTo: self.icon.centerXAnchor),
            self.kill.centerYAnchor.constraint(equalTo: self.icon.centerYAnchor),
            self.kill.widthAnchor.constraint(equalToConstant: 18),
            self.kill.heightAnchor.constraint(equalToConstant: 18),
            self.name.leadingAnchor.constraint(equalTo: self.icon.trailingAnchor, constant: 8),
            self.name.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.bar.leadingAnchor.constraint(equalTo: self.name.trailingAnchor, constant: 8),
            self.bar.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.bar.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.bar.widthAnchor.constraint(equalToConstant: 90),
            self.bar.heightAnchor.constraint(equalToConstant: 4)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var wantsUpdateLayer: Bool { true }
    
    override func updateLayer() {
        self.layer?.backgroundColor = self.lock ? NSColor.track.cgColor : NSColor.clear.cgColor
    }
    
    override func mouseDown(with event: NSEvent) {
        self.setLock(!self.lock)
    }
    
    func set(_ process: TopProcess?, scale: Double) {
        if self.lock && process?.pid != self.pid { return }
        if process?.pid != self.pid {
            self.icon.image = process?.icon
        }
        self.pid = process?.pid
        self.name.stringValue = process?.name ?? ""
        self.toolTip = process.map { "\($0.name) (PID: \($0.pid))" }
        self.bar.isHidden = process == nil
        self.bar.setValue((process?.usage ?? 0)/scale, color: .secondaryLabelColor)
    }
    
    func setLock(_ state: Bool) {
        self.lock = state && self.pid != nil
        self.icon.isHidden = self.lock
        self.kill.isHidden = !self.lock
        self.needsDisplay = true
    }
    
    @objc private func killProcess() {
        guard let pid = self.pid, pid > 0 else { return }
        _ = syncShell("kill -9 \(pid)")
        self.setLock(false)
        self.set(nil, scale: 1)
    }
}

internal class BatteryView: NSView {
    private var percentage: Double = 0
    private var connected: Bool = false
    private var charging: Bool = false
    
    public override init(frame: NSRect = NSRect.zero) {
        super.init(frame: frame)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        let scale: CGFloat = Swift.min(self.frame.width/130, self.frame.height/60, 1)
        let w: CGFloat = 130 * scale
        let h: CGFloat = 60 * scale
        let x: CGFloat = (self.frame.width - w)/2
        let y: CGFloat = (self.frame.size.height - h) / 2
        let lineWidth: CGFloat = Swift.max(1, 2*scale)
        let pointWidth: CGFloat = 7 * scale
        let batteryFrame = NSBezierPath(roundedRect: NSRect(
            x: x + lineWidth/2,
            y: y + lineWidth/2,
            width: w - pointWidth - lineWidth,
            height: h - lineWidth
        ), xRadius: 16*scale, yRadius: 16*scale)
        
        NSColor.secondaryLabelColor.set()
        
        let bPX: CGFloat = batteryFrame.bounds.origin.x + batteryFrame.bounds.width
        let bPY: CGFloat = batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2) - (12*scale)
        let batteryPoint = NSBezierPath(roundedRect: NSRect(x: bPX, y: bPY, width: pointWidth, height: 24*scale), xRadius: 6*scale, yRadius: 6*scale)
        batteryPoint.fill()
        
        let batteryPointSeparator = NSBezierPath()
        batteryPointSeparator.move(to: CGPoint(x: bPX, y: batteryFrame.bounds.origin.y))
        batteryPointSeparator.line(to: CGPoint(x: bPX, y: batteryFrame.bounds.origin.y + batteryFrame.bounds.height))
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        NSColor.textColor.set()
        batteryPointSeparator.lineWidth = 6*scale
        batteryPointSeparator.stroke()
        ctx.restoreGState()
        
        batteryFrame.lineWidth = lineWidth
        batteryFrame.stroke()
        
        if self.percentage == 0 {
            return
        }
        
        let innerPadding: CGFloat = 5 * scale
        let innerHeight: CGFloat = h - (innerPadding*2)
        let minWidth: CGFloat = 8 * scale
        let track: CGFloat = w - (16*scale)
        var fillWidth: CGFloat = 0
        if self.percentage > 0 {
            fillWidth = minWidth + (track - minWidth) * CGFloat(self.percentage)
        }
        let fillRadius: CGFloat = Swift.min(12*scale, fillWidth/2, innerHeight/2)
        let inner = NSBezierPath(roundedRect: NSRect(
            x: x + innerPadding,
            y: y + innerPadding,
            width: fillWidth,
            height: innerHeight
        ), xRadius: fillRadius, yRadius: fillRadius)
        self.percentage.batteryColorV2().set()
        inner.lineWidth = 0
        inner.stroke()
        inner.close()
        inner.fill()
        
        if self.connected {
            let center = CGPoint(
                x: batteryFrame.bounds.origin.x + (batteryFrame.bounds.width/2),
                y: batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2)
            )
            let symbolName: String = self.charging ? "bolt.fill" : "powerplug.fill"
            let symbolSize: CGFloat = 24 * scale
            
            if self.percentage > 0.55 {
                guard let body = self.coloredSymbol(symbolName, color: .white, size: symbolSize) else { return }
                let size: NSSize = body.size
                body.draw(in: NSRect(x: center.x - (size.width/2), y: center.y - (size.height/2), width: size.width, height: size.height))
                return
            }
            
            guard let outline = self.coloredSymbol(symbolName, color: .black, size: symbolSize),
                  let body = self.coloredSymbol(symbolName, color: self.percentage.batteryColorV2(), size: symbolSize) else { return }
            
            let size: NSSize = body.size
            let border: CGFloat = Swift.max(1, 2*scale)
            let origin = CGPoint(x: center.x - (size.width/2), y: center.y - (size.height/2))
            
            let steps: Int = 24
            for i in 0..<steps {
                let angle: CGFloat = (CGFloat(i) / CGFloat(steps)) * 2 * .pi
                outline.draw(in: NSRect(
                    x: origin.x + (cos(angle) * border),
                    y: origin.y + (sin(angle) * border),
                    width: size.width,
                    height: size.height
                ), from: .zero, operation: .destinationOut, fraction: 1.0)
            }
            body.draw(in: NSRect(origin: origin, size: size))
        }
    }
    
    public func setValue(_ value: Double, connected: Bool, charging: Bool) {
        if self.percentage == value && self.connected == connected && self.charging == charging { return }
        
        self.percentage = value
        self.connected = connected
        self.charging = charging
        
        DispatchQueue.main.async(execute: {
            self.display()
        })
    }
    
    private func coloredSymbol(_ name: String, color: NSColor, size: CGFloat) -> NSImage? {
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
        config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        image?.isTemplate = false
        return image
    }
}
