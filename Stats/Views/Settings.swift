//
//  Settings.swift
//  Stats
//
//  Created by Serhiy Mytrovtsiy on 12/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

class SettingsWindow: NSWindow, NSWindowDelegate, NSToolbarDelegate {
    private static let size: CGSize = CGSize(width: 760, height: 640)
    private static let minimumSize: CGSize = CGSize(width: 720, height: 480)
    private static let frameAutosaveName = "eu.exelban.Stats.Settings.WindowFrame"
    
    internal var onClose: (() -> Void)?
    
    private let mainView: MainView = MainView(frame: NSRect(x: 0, y: 0, width: 540, height: 480))
    private let sidebarView: SidebarView = SidebarView(frame: NSRect(x: 0, y: 0, width: 180, height: 480))
    
    private var dashboard: NSView = Dashboard()
    private var settings: ApplicationSettings = ApplicationSettings()
    
    private var activeModuleName: String? = nil
    private var visibleModuleName: String? = nil
    
    init() {
        super.init(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: SettingsWindow.size.width,
                height: SettingsWindow.size.height
            ),
            styleMask: [.closable, .titled, .miniaturizable, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        
        let sidebarViewController = NSSplitViewController()
        
        let sidebarVC: NSViewController = NSViewController(nibName: nil, bundle: nil)
        sidebarVC.view = self.sidebarView
        let mainVC: NSViewController = NSViewController(nibName: nil, bundle: nil)
        mainVC.view = self.mainView
        
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        let contentItem = NSSplitViewItem(viewController: mainVC)
        
        sidebarItem.canCollapse = false
        contentItem.canCollapse = false
        
        sidebarViewController.addSplitViewItem(sidebarItem)
        sidebarViewController.addSplitViewItem(contentItem)
        
        contentItem.minimumThickness = 540
        
        let newToolbar = NSToolbar(identifier: "eu.exelban.Stats.Settings.Toolbar")
        newToolbar.allowsUserCustomization = false
        newToolbar.autosavesConfiguration = true
        newToolbar.displayMode = .default
        newToolbar.showsBaselineSeparator = true
        newToolbar.delegate = self
        
        self.toolbar = newToolbar
        self.contentViewController = sidebarViewController
        self.titlebarAppearsTransparent = true
        if #unavailable(macOS 26.0) {
            self.backgroundColor = .clear
        }
        self.isRestorable = true
        self.isReleasedWhenClosed = false
        self.delegate = self
        self.setFrameAutosaveName(SettingsWindow.frameAutosaveName)
        if !self.setFrameUsingName(SettingsWindow.frameAutosaveName) {
            self.positionCenter()
        } else if self.frame.height > self.frame.width {
            var frame = self.frame
            frame.origin.y = frame.maxY - SettingsWindow.minimumSize.height
            frame.size.height = SettingsWindow.minimumSize.height
            self.setFrame(frame, display: false)
        }
        self.setIsVisible(false)
        self.minSize = NSSize(width: SettingsWindow.minimumSize.width, height: SettingsWindow.minimumSize.height-Constants.Popup.headerHeight)
        
        let windowController = NSWindowController()
        windowController.window = self
        windowController.loadWindow()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.menuCallback), name: .openModuleSettings, object: nil)
        
        self.sidebarView.setModules(modules)
        self.sidebarView.openMenu("Dashboard")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .openModuleSettings, object: nil)
    }
    
    func windowWillClose(_ notification: Notification) {
        self.updateReaderVisibility(visible: false)
        let onClose = self.onClose
        DispatchQueue.main.async {
            onClose?()
        }
    }
    
    override func setIsVisible(_ flag: Bool) {
        super.setIsVisible(flag)
        self.updateReaderVisibility(visible: flag && !self.isMiniaturized)
    }
    
    func windowDidMiniaturize(_ notification: Notification) {
        self.updateReaderVisibility(visible: false)
    }
    
    func windowDidDeminiaturize(_ notification: Notification) {
        self.updateReaderVisibility()
    }
    
    private func updateReaderVisibility(visible: Bool? = nil) {
        let name = (visible ?? (self.isVisible && !self.isMiniaturized)) ? self.activeModuleName : nil
        guard name != self.visibleModuleName else { return }
        self.visibleModuleName = name
        var info: [String: Any] = ["state": name != nil]
        if let name { info["module"] = name }
        NotificationCenter.default.post(name: .openWindow, object: self, userInfo: info)
    }
    
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == NSEvent.EventType.keyDown && event.modifierFlags.contains(.command) {
            if event.keyCode == 12 || event.keyCode == 13 {
                self.close()
                return true
            } else if event.keyCode == 46 {
                self.miniaturize(event)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
    
    override func mouseUp(with: NSEvent) {
        NotificationCenter.default.post(name: .clickInSettings, object: nil, userInfo: nil)
    }
    
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        nil
    }
    
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return [.flexibleSpace]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return [.flexibleSpace]
    }
    
    internal func open(module: String? = nil) {
        if !self.isVisible {
            self.setIsVisible(true)
        }
        NSApp.activate(ignoringOtherApps: true)
        self.makeKeyAndOrderFront(nil)
        
        if var name = module {
            if name == "Combined modules" { name = "Dashboard" }
            self.sidebarView.openMenu(name)
        }
        self.updateReaderVisibility()
    }
    
    @objc private func menuCallback(_ notification: Notification) {
        if let title = notification.userInfo?["module"] as? String {
            var view: NSView = NSView()
            if let detectedModule = modules.first(where: { $0.config.name == title }) {
                if let v = detectedModule.ensureSettingsWindow() {
                    view = v
                }
                self.activeModuleName = detectedModule.config.name
            } else if title == "Dashboard" {
                self.activeModuleName = nil
                view = self.dashboard
            } else if title == "Settings" {
                self.activeModuleName = nil
                self.settings.viewWillAppear()
                view = self.settings
            }
            
            self.title = localizedString(title == "Settings" ? "General" : title)
            
            self.mainView.setView(view)
            self.sidebarView.openMenu(title)
            self.updateReaderVisibility()
        }
    }
    
    private func positionCenter() {
        guard let screen = NSScreen.main else {
            self.center()
            return
        }
        self.setFrameOrigin(NSPoint(
            x: (screen.frame.width - SettingsWindow.size.width)/2,
            y: ((screen.frame.height - SettingsWindow.size.height)/1.75)
        ))
    }
}

// MARK: - MainView

private class MainView: NSView {
    fileprivate let container: NSStackView = NSStackView()
    
    private let background: NSVisualEffectView = {
        let view = NSVisualEffectView(frame: NSRect.zero)
        view.blendingMode = .withinWindow
        view.material = .contentBackground
        view.state = .active
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }()
    
    override init(frame: NSRect) {
        super.init(frame: NSRect.zero)
        
        self.translatesAutoresizingMaskIntoConstraints = false
        self.container.translatesAutoresizingMaskIntoConstraints = false
        
        self.addSubview(self.background, positioned: .below, relativeTo: .none)
        self.addSubview(self.container)
        
        NSLayoutConstraint.activate([
            self.background.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.background.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.background.topAnchor.constraint(equalTo: self.topAnchor),
            self.background.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            
            self.container.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.container.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.container.topAnchor.constraint(equalTo: self.topAnchor, constant: Constants.Popup.headerHeight*1.4),
            self.container.bottomAnchor.constraint(equalTo: self.bottomAnchor)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    fileprivate func setView(_ view: NSView) {
        self.container.subviews.forEach{ $0.removeFromSuperview() }
        self.container.addArrangedSubview(view)
        
        NSLayoutConstraint.activate([
            view.leftAnchor.constraint(equalTo: self.container.leftAnchor),
            view.rightAnchor.constraint(equalTo: self.container.rightAnchor),
            view.topAnchor.constraint(equalTo: self.container.topAnchor),
            view.bottomAnchor.constraint(equalTo: self.container.bottomAnchor)
        ])
    }
}

// MARK: - Sidebar

private class SidebarView: NSStackView {
    private let scrollView: ScrollableStackView
    
    private let supportPopover = NSPopover()
    private var pauseButton: SidebarAction? = nil
    
    private var pauseState: Bool {
        get { Store.shared.bool(key: "pause", defaultValue: false) }
        set { Store.shared.set(key: "pause", value: newValue) }
    }
    
    private var generalIcon: NSImage { NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)! }
    private var dashboardIcon: NSImage { NSImage(systemSymbolName: "circle.grid.3x3.fill", accessibilityDescription: nil)! }
    private var bugIcon: NSImage { NSImage(systemSymbolName: "ladybug", accessibilityDescription: nil)! }
    private var supportIcon: NSImage { NSImage(systemSymbolName: "heart", accessibilityDescription: nil)! }
    private var pauseIcon: NSImage { NSImage(systemSymbolName: "pause", accessibilityDescription: nil)! }
    private var resumeIcon: NSImage { NSImage(systemSymbolName: "play", accessibilityDescription: nil)! }
    private var closeIcon: NSImage { NSImage(systemSymbolName: "power", accessibilityDescription: nil)! }
    
    override init(frame: NSRect) {
        self.scrollView = ScrollableStackView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        self.scrollView.stackView.spacing = 0
        self.scrollView.stackView.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        
        super.init(frame: frame)
        self.orientation = .vertical
        self.spacing = 0
        self.widthAnchor.constraint(equalToConstant: frame.width).isActive = true
        
        let modulesLabel = LabelField(localizedString("Modules"), size: 11)
        modulesLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let modulesHeader = NSStackView(views: [modulesLabel, NSView()])
        modulesHeader.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        modulesHeader.heightAnchor.constraint(equalToConstant: 34).isActive = true
        modulesHeader.alignment = .bottom
        
        self.scrollView.stackView.addArrangedSubview(MenuItem(icon: self.generalIcon, title: "Settings", label: localizedString("General")))
        self.scrollView.stackView.addArrangedSubview(MenuItem(icon: self.dashboardIcon, title: "Dashboard"))
        self.scrollView.stackView.addArrangedSubview(modulesHeader)
        
        self.supportPopover.behavior = .transient
        self.supportPopover.contentViewController = self.supportView()
        
        let separator = NSBox()
        separator.boxType = .separator
        
        let actions: NSStackView = NSStackView()
        actions.orientation = .vertical
        actions.alignment = .leading
        actions.spacing = 0
        actions.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 8, right: 8)
        
        let pauseButton = SidebarAction(title: "", image: self.pauseIcon, target: self, action: #selector(self.togglePause))
        self.pauseButton = pauseButton
        self.updatePauseButton()
        
        for button in [
            pauseButton,
            SidebarAction(title: localizedString("Report a bug"), image: self.bugIcon, target: self, action: #selector(self.reportBug)),
            SidebarAction(title: localizedString("Support the application"), image: self.supportIcon, target: self, action: #selector(self.donate)),
            SidebarAction(title: localizedString("Close application"), image: self.closeIcon, target: self, action: #selector(self.closeApp))
        ] {
            actions.addArrangedSubview(button)
            button.widthAnchor.constraint(equalTo: actions.widthAnchor, constant: -16).isActive = true
        }
        
        self.addArrangedSubview(self.scrollView)
        self.addArrangedSubview(separator)
        self.addArrangedSubview(actions)
        actions.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.listenForPause), name: .pause, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.listenForModuleToggle), name: .toggleModule, object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .pause, object: nil)
        NotificationCenter.default.removeObserver(self, name: .toggleModule, object: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    fileprivate func openMenu(_ title: String) {
        self.scrollView.stackView.subviews.forEach({ (m: NSView) in
            if let menu = m as? MenuItem {
                if menu.title == title {
                    menu.activate()
                } else {
                    menu.reset()
                }
            }
        })
    }
    
    fileprivate func setModules(_ list: [Module]) {
        list.filter({ $0.available }).forEach { (m: Module) in
            let menu = MenuItem(icon: m.config.icon, title: m.config.name)
            menu.isOn = m.enabled
            self.scrollView.stackView.addArrangedSubview(menu)
        }
    }
    
    private func supportView() -> NSViewController {
        let vc: NSViewController = NSViewController(nibName: nil, bundle: nil)
        let view: NSStackView = NSStackView(frame: NSRect(x: 0, y: 0, width: 220, height: 54))
        view.spacing = 10
        view.edgeInsets = NSEdgeInsets(top: 0, left: 15, bottom: 0, right: 0)
        view.orientation = .horizontal
        
        let systemStats = SupportButtonView(name: "System Stats", image: "Stats", action: {
            NSWorkspace.shared.open(URL(string: "https://www.system-stats.com")!)
        })
        let github = SupportButtonView(name: "GitHub Sponsors", image: "github", action: {
            NSWorkspace.shared.open(URL(string: "https://github.com/sponsors/exelban")!)
        })
        let paypal = SupportButtonView(name: "PayPal", image: "paypal", action: {
            NSWorkspace.shared.open(URL(string: "https://www.paypal.com/donate?hosted_button_id=3DS5JHDBATMTC")!)
        })
        let koFi = SupportButtonView(name: "Ko-fi", image: "ko-fi", action: {
            NSWorkspace.shared.open(URL(string: "https://ko-fi.com/exelban")!)
        })
        let patreon = SupportButtonView(name: "Patreon", image: "patreon", action: {
            NSWorkspace.shared.open(URL(string: "https://patreon.com/exelban")!)
        })
        
        view.addArrangedSubview(systemStats)
        view.addArrangedSubview(github)
        view.addArrangedSubview(paypal)
        view.addArrangedSubview(koFi)
        view.addArrangedSubview(patreon)
        
        vc.view = view
        return vc
    }
    
    @objc private func reportBug() {
        NSWorkspace.shared.open(URL(string: "https://github.com/exelban/stats/issues/new?template=bug_report.yml")!)
    }
    
    @objc private func donate(_ sender: NSButton) {
        self.supportPopover.show(relativeTo: sender.bounds, of: sender, preferredEdge: NSRectEdge.minY)
    }
    
    @objc private func closeApp(_ sender: NSButton) {
        NSApp.terminate(sender)
    }
    
    @objc private func togglePause() {
        self.pauseState = !self.pauseState
        self.updatePauseButton()
        NotificationCenter.default.post(name: .pause, object: nil, userInfo: ["state": self.pauseState])
    }
    
    @objc func listenForPause() {
        self.updatePauseButton()
    }
    
    private func updatePauseButton() {
        self.pauseButton?.title = localizedString(self.pauseState ? "Resume the Stats" : "Pause the Stats")
        self.pauseButton?.setIcon(self.pauseState ? self.resumeIcon : self.pauseIcon)
    }
    
    @objc private func listenForModuleToggle(_ notification: Notification) {
        guard let name = notification.userInfo?["module"] as? String, let state = notification.userInfo?["state"] as? Bool else { return }
        self.scrollView.stackView.subviews.compactMap({ $0 as? MenuItem }).first(where: { $0.title == name })?.isOn = state
    }
}

private class SidebarAction: NSButton {
    init(title: String, image: NSImage, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        
        self.title = title
        self.setIcon(image)
        self.target = target
        self.action = action
        self.isBordered = false
        self.imagePosition = .imageLeading
        self.imageHugsTitle = true
        self.alignment = .left
        self.font = NSFont.systemFont(ofSize: 12)
        self.contentTintColor = .secondaryLabelColor
        self.lineBreakMode = .byTruncatingTail
        self.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.translatesAutoresizingMaskIntoConstraints = false
        self.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }
    
    // all icons take the same space, so that the titles line up
    fileprivate func setIcon(_ icon: NSImage) {
        let size = NSSize(width: 24, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            let scale = min(1, size.height/max(1, icon.size.height))
            let width = icon.size.width * scale, height = icon.size.height * scale
            icon.draw(in: NSRect(x: (18 - width)/2, y: (size.height - height)/2, width: width, height: height))
            return true
        }
        image.isTemplate = true
        self.image = image
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private class MenuItem: NSView {
    fileprivate let title: String
    
    private var active: Bool = false
    private var imageView: NSImageView? = nil
    private var titleView: NSTextField? = nil
    private let stateView: NSTextField = LabelField(localizedString("Off"), size: 11)
    
    private var stateConstraint: NSLayoutConstraint? = nil
    
    fileprivate var isOn: Bool = true {
        didSet { self.updateColors() }
    }
    
    init(icon: NSImage?, title: String, label: String? = nil) {
        self.title = title
        
        super.init(frame: NSRect.zero)
        
        self.wantsLayer = true
        self.layer?.cornerRadius = 5
        
        var toolTip = ""
        if title == "Settings" {
            toolTip = localizedString("Open application settings")
        } else if title == "Dashboard" {
            toolTip = localizedString("Open dashboard")
        } else {
            toolTip = localizedString("Open \(title) settings")
        }
        self.toolTip = toolTip
        
        let imageView = NSImageView()
        if icon != nil {
            imageView.image = icon!
        }
        imageView.frame = NSRect(x: 8, y: (32 - 18)/2, width: 18, height: 18)
        imageView.wantsLayer = true
        imageView.contentTintColor = .labelColor
        self.imageView = imageView
        
        let titleView = TextView()
        titleView.textColor = .labelColor
        titleView.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleView.stringValue = label ?? localizedString(title)
        titleView.lineBreakMode = .byTruncatingTail
        titleView.translatesAutoresizingMaskIntoConstraints = false
        titleView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.titleView = titleView
        
        self.stateView.isHidden = true
        self.stateView.translatesAutoresizingMaskIntoConstraints = false
        
        self.addSubview(imageView)
        self.addSubview(titleView)
        self.addSubview(self.stateView)
        
        NSLayoutConstraint.activate([
            self.heightAnchor.constraint(equalToConstant: 32),
            titleView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 34),
            titleView.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            titleView.trailingAnchor.constraint(lessThanOrEqualTo: self.trailingAnchor, constant: -8),
            self.stateView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -8),
            self.stateView.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
        
        self.stateConstraint = titleView.trailingAnchor.constraint(lessThanOrEqualTo: self.stateView.leadingAnchor, constant: -4)
        
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel(titleView.stringValue)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func mouseDown(with: NSEvent) {
        self.activate()
    }
    
    override func accessibilityPerformPress() -> Bool {
        self.activate()
        return true
    }
    
    fileprivate func activate() {
        guard !self.active else { return }
        self.active = true
        
        NotificationCenter.default.post(name: .openModuleSettings, object: nil, userInfo: ["module": self.title])
        
        self.updateColors()
    }
    
    fileprivate func reset() {
        self.active = false
        self.updateColors()
    }
    
    private func updateColors() {
        let color: NSColor = self.active ? .white : (self.isOn ? .labelColor : .secondaryLabelColor)
        self.layer?.backgroundColor = self.active ? NSColor.selectedContentBackgroundColor.cgColor : .clear
        self.imageView?.contentTintColor = color
        self.titleView?.textColor = color
        self.stateView.textColor = self.active ? .white : .tertiaryLabelColor
        self.stateView.isHidden = self.isOn
        self.stateConstraint?.isActive = !self.isOn
        self.setAccessibilityValue(self.isOn ? nil : self.stateView.stringValue)
    }
}
