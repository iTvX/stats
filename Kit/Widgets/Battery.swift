//
//  Battery.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 06/06/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public class BatteryWidget: WidgetWrapper {
    private let textCache = WidgetTextCache()
    private var additional: String = "none"
    private var timeFormat: String = "short"
    private var iconState: Bool = true
    private var colorState: Bool = false
    private var hideAdditionalWhenFull: Bool = true
    private var xlSizeState: Bool = false
    private var solidState: Bool = false
    private var chargerIconInside: Bool = true
    
    private weak var settingsSection: PreferencesSection?
    
    private var _percentage: Double? = nil
    private var _time: Int = 0
    private var _charging: Bool = false
    private var _ACStatus: Bool = false
    private var _optimizedCharging: Bool = false
    private var _lowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    
    public init(title: String, preview: Bool = false) {
        let widgetTitle: String = title
        
        super.init(.battery, title: widgetTitle, frame: CGRect(
            x: Constants.Widget.margin.x,
            y: Constants.Widget.margin.y,
            width: 30 + (2*Constants.Widget.margin.x),
            height: Constants.Widget.height - (2*Constants.Widget.margin.y)
        ))
        
        self.canDrawConcurrently = true
        
        if !preview {
            self.additional = Store.shared.string(key: "\(self.title)_\(self.type.rawValue)_additional", defaultValue: self.additional)
            self.timeFormat = Store.shared.string(key: "\(self.title)_timeFormat", defaultValue: self.timeFormat)
            self.iconState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_icon", defaultValue: self.iconState)
            self.colorState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_color", defaultValue: self.colorState)
            self.hideAdditionalWhenFull = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_hideAdditionalWhenFull", defaultValue: self.hideAdditionalWhenFull)
            self.xlSizeState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_xlSize", defaultValue: self.xlSizeState)
            self.chargerIconInside = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_chargerInside", defaultValue: self.chargerIconInside)
            self.solidState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_solid", defaultValue: self.solidState)
            
            NotificationCenter.default.addObserver(self, selector: #selector(self.powerStateChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        }
        
        if preview {
            self._percentage = 0.72
            self.additional = "none"
            self.iconState = true
            self.colorState = false
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        var percentage: Double? = nil
        var time: Int = 0
        var charging: Bool = false
        var ACStatus: Bool = false
        var optimizedCharging: Bool = false
        var timeFormat: String = "short"
        self.queue.sync {
            percentage = self._percentage
            time = self._time
            charging = self._charging
            ACStatus = self._ACStatus
            optimizedCharging = self._optimizedCharging
            timeFormat = self.timeFormat
        }
        
        var width: CGFloat = 0
        var x: CGFloat = 0
        let isShortTimeFormat: Bool = timeFormat == "short"
        
        if !self.hideAdditionalWhenFull || (self.hideAdditionalWhenFull && percentage != 1 && !optimizedCharging) {
            switch self.additional {
            case "percentage":
                var value = "n/a"
                if let percentage {
                    value = "\(percentage.percent)%"
                }
                let rowWidth = self.drawOneRow(value: value, x: x).rounded(.up)
                width += rowWidth
                x += rowWidth + Constants.Widget.spacing
            case "time":
                let rowWidth = self.drawOneRow(
                    value: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                    x: x
                ).rounded(.up)
                width += rowWidth
                x += rowWidth + Constants.Widget.spacing
            case "percentageAndTime":
                var value = "n/a"
                if let percentage {
                    value = "\(percentage.percent)%"
                }
                let rowWidth = self.drawTwoRows(
                    first: value,
                    second: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                    x: x
                ).rounded(.up)
                width += rowWidth
                x += rowWidth + Constants.Widget.spacing
            case "timeAndPercentage":
                var value = "n/a"
                if let percentage {
                    value = "\(percentage.percent)%"
                }
                let rowWidth = self.drawTwoRows(
                    first: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                    second: value,
                    x: x
                ).rounded(.up)
                width += rowWidth
                x += rowWidth + Constants.Widget.spacing
            default: break
            }
        }
        
        let batterySize: CGSize = self.xlSizeState ? CGSize(width: 26, height: 14) : CGSize(width: 22, height: 12)
        
        if ACStatus && !self.chargerIconInside {
            if x != 0 {
                width += Constants.Widget.spacing
                x += Constants.Widget.spacing
            }
            self.drawACIcon(
                ctx: ctx,
                center: CGPoint(x: x+3, y: self.frame.size.height/2),
                height: 12,
                charging: charging
            )
            width += 6
            x += 6 + Constants.Widget.spacing
        }
        
        if self.solidState {
            if x != 0 {
                width += Constants.Widget.spacing
                x += Constants.Widget.spacing
            }
            self.setWidth(width + self.drawSolidBattery(ctx: ctx, x: x))
            return
        }
        
        let borderWidth: CGFloat = 1
        let batteryRadius: CGFloat = self.xlSizeState ? 3 : 2
        let offset: CGFloat = 0.5 // contant!
        width += batterySize.width + borderWidth*2 // add battery width
        if x != 0 {
            width += Constants.Widget.spacing
            x += Constants.Widget.spacing
        }
        
        let batteryFrame = NSBezierPath(roundedRect: NSRect(
            x: x + borderWidth + offset,
            y: ((self.frame.size.height - batterySize.height)/2) + offset,
            width: batterySize.width - borderWidth,
            height: batterySize.height - borderWidth
        ), xRadius: batteryRadius, yRadius: batteryRadius)
        
        NSColor.textColor.withAlphaComponent(0.5).set()
        batteryFrame.lineWidth = borderWidth
        batteryFrame.stroke()
        
        let bPX: CGFloat = batteryFrame.bounds.origin.x + batteryFrame.bounds.width + 1
        let bPY: CGFloat = batteryFrame.bounds.origin.y + batteryFrame.bounds.height/2 - 2
        let bPr: CGFloat = 1
        let bPRect = NSRect(x: bPX, y: bPY, width: 2, height: 4)
        let batteryPoint = NSBezierPath()
        batteryPoint.move(to: CGPoint(x: bPRect.minX, y: bPRect.minY))
        batteryPoint.line(to: CGPoint(x: bPRect.maxX - bPr, y: bPRect.minY))
        batteryPoint.appendArc(withCenter: CGPoint(x: bPRect.maxX - bPr, y: bPRect.minY + bPr), radius: bPr, startAngle: -90, endAngle: 0)
        batteryPoint.line(to: CGPoint(x: bPRect.maxX, y: bPRect.maxY - bPr))
        batteryPoint.appendArc(withCenter: CGPoint(x: bPRect.maxX - bPr, y: bPRect.maxY - bPr), radius: bPr, startAngle: 0, endAngle: 90)
        batteryPoint.line(to: CGPoint(x: bPRect.minX, y: bPRect.maxY))
        batteryPoint.close()
        batteryPoint.fill()
        width += 2 // add battery point width
        
        if let percentage {
            let maxWidth = batterySize.width - offset*2 - borderWidth*2 - 1
            let innerWidth: CGFloat = max(1, maxWidth * CGFloat(percentage))
            let innerOffset: CGFloat = -offset + borderWidth + 1
            let innerRadius: CGFloat = self.xlSizeState ? 2 : 1
            var colorState = self.colorState
            let color = percentage.batteryColor(color: colorState)
            let innerPercentage = self.additional == "innerPercentage" && (!ACStatus || !self.chargerIconInside)
            
            if innerPercentage {
                colorState = false
                let innerUnderground = NSBezierPath(roundedRect: NSRect(
                    x: batteryFrame.bounds.origin.x + innerOffset,
                    y: batteryFrame.bounds.origin.y + innerOffset,
                    width: maxWidth,
                    height: batterySize.height - offset*2 - borderWidth*2 - 1
                ), xRadius: innerRadius, yRadius: innerRadius)
                (self.colorState ? color : NSColor.textColor).withAlphaComponent(0.5).set()
                innerUnderground.fill()
            }
            
            let inner = NSBezierPath(roundedRect: NSRect(
                x: batteryFrame.bounds.origin.x + innerOffset,
                y: batteryFrame.bounds.origin.y + innerOffset,
                width: innerWidth,
                height: batterySize.height - offset*2 - borderWidth*2 - 1
            ), xRadius: innerRadius, yRadius: innerRadius)
            
            color.set()
            inner.fill()
            
            if innerPercentage {
                let fontSize: CGFloat = self.xlSizeState ? 9 : 8
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                let attributes = [
                    NSAttributedString.Key.font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
                    NSAttributedString.Key.foregroundColor: NSColor.clear,
                    NSAttributedString.Key.paragraphStyle: style
                ]
                
                let value = "\(percentage.percent)"
                let rect = CGRect(x: inner.bounds.origin.x, y: (Constants.Widget.height-(fontSize+2))/2, width: maxWidth, height: fontSize)
                let str = NSAttributedString.init(string: value, attributes: attributes)
                
                ctx.saveGState()
                ctx.setBlendMode(.destinationIn)
                str.draw(with: rect)
                ctx.restoreGState()
            }
        } else {
            let attributes = [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 11, weight: .regular),
                NSAttributedString.Key.foregroundColor: self.isDarkMode ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
            ]
            
            let batteryCenter: CGPoint = CGPoint(
                x: batteryFrame.bounds.origin.x + (batteryFrame.bounds.width/2),
                y: batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2)
            )
            
            let rect = CGRect(x: batteryCenter.x-3, y: batteryCenter.y-4, width: 8, height: 12)
            NSAttributedString.init(string: "?", attributes: attributes).draw(with: rect)
        }
        
        if ACStatus && self.chargerIconInside {
            let batteryCenter: CGPoint = CGPoint(
                x: batteryFrame.bounds.origin.x + (batteryFrame.bounds.width/2),
                y: batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2)
            )
            self.drawACIcon(
                ctx: ctx,
                center: batteryCenter,
                height: 12,
                charging: charging
            )
        }
        
        self.setWidth(width)
    }
    
    // a filled body without the outer frame, the text and the charger state are cut out of it
    private func drawSolidBattery(ctx: CGContext, x: CGFloat) -> CGFloat {
        let (percentage, charging, ACStatus, lowPowerMode) = self.queue.sync {
            (self._percentage, self._charging, self._ACStatus, self._lowPowerMode)
        }
        
        let size: CGSize = self.xlSizeState ? CGSize(width: 27, height: 14) : CGSize(width: 23, height: 12)
        let radius: CGFloat = self.xlSizeState ? 4 : 3.5
        let body = NSRect(x: x + 1, y: (self.frame.size.height - size.height)/2, width: size.width, height: size.height)
        let point = NSRect(x: body.maxX + 1, y: body.midY - 2, width: 1.5, height: 4)
        
        NSColor.textColor.withAlphaComponent(0.5).set()
        NSBezierPath(roundedRect: point, xRadius: 0.75, yRadius: 0.75).fill()
        
        ctx.saveGState()
        NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius).addClip()
        NSBezierPath(rect: body).fill()
        if let percentage, percentage > 0 {
            let level = max(2, body.width * CGFloat(min(percentage, 1)))
            (lowPowerMode ? NSColor.systemYellow : percentage.batteryColor(color: self.colorState)).set()
            NSBezierPath(rect: NSRect(x: body.minX, y: body.minY, width: level, height: body.height)).fill()
        }
        ctx.restoreGState()
        
        var text: String = ""
        if let percentage {
            text = self.additional == "innerPercentage" ? "\(percentage.percent)" : ""
        } else {
            text = "?"
        }
        let iconInside = ACStatus && self.chargerIconInside
        
        var fontSize: CGFloat = self.xlSizeState ? 11.5 : 10
        var iconSize: CGSize = .zero
        if iconInside {
            iconSize = text.isEmpty ? CGSize(width: body.height*0.6, height: body.height*0.85) : CGSize(width: fontSize*0.5, height: fontSize*0.8)
        }
        
        var textWidth = self.solidText(text, size: fontSize).width
        let fit = min(1, (body.width - 3) / max(1, textWidth + iconSize.width))
        if fit < 1 {
            fontSize *= fit
            iconSize = CGSize(width: iconSize.width*fit, height: iconSize.height*fit)
            textWidth = self.solidText(text, size: fontSize).width
        }
        let contentX = body.midX - (textWidth + iconSize.width)/2
        
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        if !text.isEmpty {
            let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            self.solidText(text, size: fontSize).string.draw(with: NSRect(x: contentX, y: body.midY - font.capHeight/2, width: 0, height: 0))
        }
        if iconInside {
            NSColor.black.set()
            self.chargerPath(charging: charging, in: NSRect(
                x: contentX + textWidth,
                y: body.midY - iconSize.height/2,
                width: iconSize.width,
                height: iconSize.height
            )).fill()
        }
        ctx.restoreGState()
        
        return size.width + 4
    }
    
    private func solidText(_ value: String, size: CGFloat) -> WidgetTextCache.Entry {
        self.textCache.entry(value, key: "solid\(size)") {
            [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: size, weight: .semibold),
                NSAttributedString.Key.foregroundColor: NSColor.black
            ]
        }
    }
    
    private func chargerPath(charging: Bool, in rect: NSRect) -> NSBezierPath {
        let bolt: [(CGFloat, CGFloat)] = [(0.17, 0), (1, 0.58), (0.61, 0.58), (0.83, 1), (0, 0.42), (0.39, 0.42)]
        let plug: [(CGFloat, CGFloat)] = [
            (0.42, 0), (0.58, 0), (0.58, 0.22), (0.92, 0.42), (0.92, 0.72), (0.8, 0.72), (0.8, 1), (0.6, 1),
            (0.6, 0.72), (0.4, 0.72), (0.4, 1), (0.2, 1), (0.2, 0.72), (0.08, 0.72), (0.08, 0.42), (0.42, 0.22)
        ]
        
        let path = NSBezierPath()
        for (i, p) in (charging ? bolt : plug).enumerated() {
            let point = NSPoint(x: rect.minX + p.0*rect.width, y: rect.minY + p.1*rect.height)
            if i == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }
        path.close()
        return path
    }
    
    private func drawOneRow(value: String, x: CGFloat) -> CGFloat {
        let dark = self.isDarkMode
        let entry = self.textCache.entry(value, key: "one\(dark)") {
            [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 12, weight: .regular),
                NSAttributedString.Key.foregroundColor: dark ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
            ]
        }
        
        let rect = CGRect(x: x, y: (Constants.Widget.height-13)/2, width: entry.width, height: 12)
        entry.string.draw(with: rect)
        
        return entry.width
    }
    
    private func drawTwoRows(first: String, second: String, x: CGFloat) -> CGFloat {
        let attributes: () -> [NSAttributedString.Key: Any] = {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            return [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 9, weight: .regular),
                NSAttributedString.Key.foregroundColor: NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: style
            ]
        }
        let rowHeight: CGFloat = self.frame.height / 2
        
        let top = self.textCache.entry(first, key: "two", attributes: attributes)
        let bottom = self.textCache.entry(second, key: "two", attributes: attributes)
        let rowWidth = max(top.width, bottom.width)
        
        top.string.draw(with: CGRect(x: x, y: rowHeight+1, width: rowWidth, height: rowHeight))
        bottom.string.draw(with: CGRect(x: x, y: 1, width: rowWidth, height: rowHeight))
        
        return rowWidth
    }
    
    private func drawACIcon(ctx: CGContext, center batteryCenter: CGPoint, height: CGFloat, charging: Bool) {
        var points: [CGPoint] = []
        
        if charging {
            let iconSize: CGSize = CGSize(width: 9, height: height + 6)
            let min = CGPoint(
                x: batteryCenter.x - (iconSize.width/2),
                y: batteryCenter.y - (iconSize.height/2)
            )
            let max = CGPoint(
                x: batteryCenter.x + (iconSize.width/2),
                y: batteryCenter.y + (iconSize.height/2)
            )
            
            points = [
                CGPoint(x: batteryCenter.x-3, y: min.y), // bottom
                CGPoint(x: max.x, y: batteryCenter.y+1.5),
                CGPoint(x: batteryCenter.x+1, y: batteryCenter.y+1.5),
                CGPoint(x: batteryCenter.x+3, y: max.y), // top
                CGPoint(x: min.x, y: batteryCenter.y-1.5),
                CGPoint(x: batteryCenter.x-1, y: batteryCenter.y-1.5)
            ]
        } else {
            let iconSize: CGSize = CGSize(width: 9, height: height + 2)
            let minY = batteryCenter.y - (iconSize.height/2)
            let maxY = batteryCenter.y + (iconSize.height/2)
            
            points = [
                CGPoint(x: batteryCenter.x-1.5, y: minY+0.5),
                
                CGPoint(x: batteryCenter.x+1.5, y: minY+0.5),
                CGPoint(x: batteryCenter.x+1.5, y: batteryCenter.y - 2.5),
                
                CGPoint(x: batteryCenter.x+4, y: batteryCenter.y + 0.5),
                CGPoint(x: batteryCenter.x+4, y: batteryCenter.y + 4.25),
                
                // right
                CGPoint(x: batteryCenter.x+2.75, y: batteryCenter.y + 4.25),
                CGPoint(x: batteryCenter.x+2.75, y: maxY-0.25),
                CGPoint(x: batteryCenter.x+0.25, y: maxY-0.25),
                CGPoint(x: batteryCenter.x+0.25, y: batteryCenter.y + 4.25),
                
                // left
                CGPoint(x: batteryCenter.x-0.25, y: batteryCenter.y + 4.25),
                CGPoint(x: batteryCenter.x-0.25, y: maxY-0.25),
                CGPoint(x: batteryCenter.x-2.75, y: maxY-0.25),
                CGPoint(x: batteryCenter.x-2.75, y: batteryCenter.y + 4.25),
                
                CGPoint(x: batteryCenter.x-4, y: batteryCenter.y + 4.25),
                CGPoint(x: batteryCenter.x-4, y: batteryCenter.y + 0.5),
                
                CGPoint(x: batteryCenter.x-1.5, y: batteryCenter.y - 2.5),
                CGPoint(x: batteryCenter.x-1.5, y: minY+0.5)
            ]
        }
        
        let linePath = NSBezierPath()
        linePath.move(to: CGPoint(x: points[0].x, y: points[0].y))
        for i in 1..<points.count {
            linePath.line(to: CGPoint(x: points[i].x, y: points[i].y))
        }
        linePath.line(to: CGPoint(x: points[0].x, y: points[0].y))
        
        NSColor.textColor.set()
        linePath.fill()
        
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        
        NSColor.textColor.set()
        linePath.lineWidth = 1
        linePath.stroke()
        
        ctx.restoreGState()
    }
    
    public func setValue(percentage: Double? = nil, ACStatus: Bool? = nil, isCharging: Bool? = nil, optimizedCharging: Bool? = nil, time: Int? = nil) {
        let updated = self.queue.sync { () -> Bool in
            var updated: Bool = false
            let timeFormat: String = Store.shared.string(key: "\(self.title)_timeFormat", defaultValue: self.timeFormat)
            
            if self._percentage != percentage {
                self._percentage = percentage
                updated = true
            }
            if let status = ACStatus, self._ACStatus != status {
                self._ACStatus = status
                updated = true
            }
            if let charging = isCharging, self._charging != charging {
                self._charging = charging
                updated = true
            }
            if let time = time, self._time != time {
                self._time = time
                updated = true
            }
            if self.timeFormat != timeFormat {
                self.timeFormat = timeFormat
                updated = true
            }
            if let state = optimizedCharging, self._optimizedCharging != state {
                self._optimizedCharging = state
                updated = true
            }
            
            return updated
        }
        
        if updated {
            DispatchQueue.main.async(execute: {
                self.needsDisplay = true
            })
        }
    }
    
    @objc private func powerStateChanged() {
        let state = ProcessInfo.processInfo.isLowPowerModeEnabled
        let updated = self.queue.sync { () -> Bool in
            guard self._lowPowerMode != state else { return false }
            self._lowPowerMode = state
            return true
        }
        if updated {
            self.redraw()
        }
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView {
        let view = SettingsContainerView()
        
        var additionalOptions = BatteryAdditionals
        if self.title == "Bluetooth" {
            additionalOptions = additionalOptions.filter({ $0.key == "none" || $0.key == "percentage" })
        }
        
        let section = PreferencesSection([
            PreferencesRow(
                localizedString("Solid icon"),
                localizedString("A filled battery without an outline."),
                component: self.switchView(
                    action: #selector(self.toggleSolid),
                    state: self.solidState
                )
            ),
            PreferencesRow(localizedString("Additional information"), component: self.selectView(
                action: #selector(self.toggleAdditional),
                items: additionalOptions,
                selected: self.additional
            )),
            PreferencesRow(localizedString("Hide additional information when full"), id: "hideWhenFull", component: self.switchView(
                action: #selector(self.toggleHideAdditionalWhenFull),
                state: self.hideAdditionalWhenFull
            )),
            PreferencesRow(localizedString("Colorize"), component: self.switchView(
                action: #selector(self.toggleColor),
                state: self.colorState
            )),
            PreferencesRow(localizedString("Larger icon"), component: self.switchView(
                action: #selector(self.toggleXLSize),
                state: self.xlSizeState
            )),
            PreferencesRow(localizedString("Charger state inside the battery"), component: self.switchView(
                action: #selector(self.toggleChargerIconInside),
                state: self.chargerIconInside
            ))
        ])
        self.settingsSection = section
        self.updateSettingsRows()
        view.addArrangedSubview(section)
        
        return view
    }
    
    // hide the option that changes nothing with the current choice
    private func updateSettingsRows() {
        self.settingsSection?.setRowVisibility("hideWhenFull", newState: self.additional != "none")
    }
    
    @objc private func toggleAdditional(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.additional = key
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_additional", value: key)
        self.updateSettingsRows()
        self.display()
    }
    
    @objc private func toggleHideAdditionalWhenFull(_ sender: NSControl) {
        self.hideAdditionalWhenFull = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_hideAdditionalWhenFull", value: self.hideAdditionalWhenFull)
        self.display()
    }
    
    @objc private func toggleColor(_ sender: NSControl) {
        self.colorState = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_color", value: self.colorState)
        self.display()
    }
    
    @objc private func toggleXLSize(_ sender: NSControl) {
        self.xlSizeState = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_xlSize", value: self.xlSizeState)
        self.display()
    }
    
    @objc private func toggleSolid(_ sender: NSControl) {
        self.solidState = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_solid", value: self.solidState)
        self.display()
    }
    
    @objc private func toggleChargerIconInside(_ sender: NSControl) {
        self.chargerIconInside = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_chargerInside", value: self.chargerIconInside)
        self.display()
    }
}

public class BatteryDetailsWidget: WidgetWrapper {
    private let textCache = WidgetTextCache()
    private var mode: String = "percentage"
    private var timeFormat: String = "short"
    
    private var percentage: Double? = nil
    private var time: Int = 0
    
    public init(title: String, preview: Bool = false) {
        super.init(.batteryDetails, title: title, frame: CGRect(
            x: Constants.Widget.margin.x,
            y: Constants.Widget.margin.y,
            width: 20 + (2*Constants.Widget.margin.x),
            height: Constants.Widget.height - (2*Constants.Widget.margin.y)
        ))
        
        self.canDrawConcurrently = true
        
        if preview {
            self.percentage = 0.72
            self.time = 415
            self.mode = "percentageAndTime"
        } else {
            self.mode = Store.shared.string(key: "\(self.title)_\(self.type.rawValue)_mode", defaultValue: self.mode)
            self.timeFormat = Store.shared.string(key: "\(self.title)_timeFormat", defaultValue: self.timeFormat)
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        var width: CGFloat = Constants.Widget.margin.x*2
        let x: CGFloat = Constants.Widget.margin.x
        
        var mode: String = "percentage"
        var timeFormat: String = "short"
        var percentage: Double? = nil
        var time: Int = 0
        self.queue.sync {
            mode = self.mode
            timeFormat = self.timeFormat
            percentage = self.percentage
            time = self.time
        }
        let isShortTimeFormat: Bool = timeFormat == "short"
        
        switch mode {
        case "percentage":
            var value = "n/a"
            if let percentage {
                value = "\(percentage.percent)%"
            }
            width = self.drawOneRow(value: value, x: x).rounded(.up)
        case "time":
            width = self.drawOneRow(
                value: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                x: x
            ).rounded(.up)
        case "percentageAndTime":
            var value = "n/a"
            if let percentage {
                value = "\(percentage.percent)%"
            }
            if time > 0 {
                width = self.drawTwoRows(
                    first: value,
                    second: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                    x: x
                ).rounded(.up)
            } else {
                width = self.drawOneRow(value: value, x: x).rounded(.up)
            }
        case "timeAndPercentage":
            var value = "n/a"
            if let percentage {
                value = "\(percentage.percent)%"
            }
            if time > 0 {
                width = self.drawTwoRows(
                    first: Double(time*60).printSecondsToHoursMinutesSeconds(short: isShortTimeFormat),
                    second: value,
                    x: x
                ).rounded(.up)
            } else {
                width = self.drawOneRow(value: value, x: x).rounded(.up)
            }
        default: break
        }
        
        self.setWidth(width)
    }
    
    private func drawOneRow(value: String, x: CGFloat) -> CGFloat {
        let dark = self.isDarkMode
        let entry = self.textCache.entry(value, key: "one\(dark)") {
            [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 12, weight: .regular),
                NSAttributedString.Key.foregroundColor: dark ? NSColor.white : NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
            ]
        }
        
        let rect = CGRect(x: x, y: (Constants.Widget.height-12)/2, width: entry.width, height: 12)
        entry.string.draw(with: rect)
        
        return entry.width
    }
    
    private func drawTwoRows(first: String, second: String, x: CGFloat) -> CGFloat {
        let attributes: () -> [NSAttributedString.Key: Any] = {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            return [
                NSAttributedString.Key.font: NSFont.systemFont(ofSize: 9, weight: .regular),
                NSAttributedString.Key.foregroundColor: NSColor.textColor,
                NSAttributedString.Key.paragraphStyle: style
            ]
        }
        let rowHeight: CGFloat = self.frame.height / 2
        
        let top = self.textCache.entry(first, key: "two", attributes: attributes)
        let bottom = self.textCache.entry(second, key: "two", attributes: attributes)
        let rowWidth = max(top.width, bottom.width)
        
        top.string.draw(with: CGRect(x: x, y: rowHeight+1, width: rowWidth, height: rowHeight))
        bottom.string.draw(with: CGRect(x: x, y: 1, width: rowWidth, height: rowHeight))
        
        return rowWidth
    }
    
    public func setValue(percentage: Double? = nil, time: Int? = nil) {
        let updated = self.queue.sync { () -> Bool in
            var updated: Bool = false
            let timeFormat: String = Store.shared.string(key: "\(self.title)_timeFormat", defaultValue: self.timeFormat)
            
            if self.percentage != percentage {
                self.percentage = percentage
                updated = true
            }
            if let time = time, self.time != time {
                self.time = time
                updated = true
            }
            if self.timeFormat != timeFormat {
                self.timeFormat = timeFormat
                updated = true
            }
            
            return updated
        }
        
        if updated {
            DispatchQueue.main.async(execute: {
                self.needsDisplay = true
            })
        }
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView {
        let view = SettingsContainerView()
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Details"), component: self.selectView(
                action: #selector(self.toggleMode),
                items: BatteryInfo,
                selected: self.mode
            ))
        ]))
        
        return view
    }
    
    @objc private func toggleMode(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.queue.sync {
            self.mode = key
        }
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_mode", value: key)
        self.display()
    }
}
