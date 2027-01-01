//
//  settings.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 13/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public protocol Settings_v: NSView {
    func load(widgets: [widget_t])
}

open class PreviewWrapper: NSStackView {
    public let module: ModuleType
    public var contentLoaded: Bool = false
    
    public init(type: ModuleType) {
        self.module = type
        super.init(frame: NSRect.zero)
        
        self.orientation = .vertical
        self.distribution = .gravityAreas
        self.setHuggingPriority(.required, for: .horizontal)
        self.translatesAutoresizingMaskIntoConstraints = false
        self.spacing = Constants.Settings.margin
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.windowVisibilityChanged), name: .openWindow, object: nil)
    }
    
    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
        guard let window = self.window else {
            self.releaseContent()
            return
        }
        NotificationCenter.default.addObserver(self, selector: #selector(self.windowWillClose), name: NSWindow.willCloseNotification, object: window)
        self.prepareForDisplay()
    }
    
    // build preview controls when attached or reopened
    public final func prepareForDisplay() {
        guard !self.contentLoaded else { return }
        self.contentLoaded = true
        self.loadContent()
    }
    
    // release preview controls while retaining the latest readings
    public final func releaseContent() {
        guard self.contentLoaded else { return }
        self.contentLoaded = false
        self.unloadContent()
    }
    
    open func loadContent() {}
    open func unloadContent() {}
    
    @objc private func windowVisibilityChanged(_ notification: Notification) {
        if notification.userInfo?["state"] as? Bool == true && notification.userInfo?["module"] as? String == self.module.stringValue {
            self.prepareForDisplay()
        } else {
            self.releaseContent()
        }
    }
    
    @objc private func windowWillClose() {
        self.releaseContent()
    }
}

// pages of settings with a line that explains what the selected page is for
public class SettingsTabs: NSStackView {
    public struct Tab {
        public let id: String
        public let label: String
        public let hint: String
        public let view: NSView
        
        public init(id: String, label: String, hint: String, view: NSView) {
            self.id = id
            self.label = label
            self.hint = hint
            self.view = view
        }
    }
    
    private let tabs: [Tab]
    private let segmentedControl: NSSegmentedControl
    private let hintField: NSTextField = LabelField("", size: 11)
    private let tabView: NSTabView = NSTabView()
    
    public init(_ tabs: [Tab]) {
        self.tabs = tabs
        self.segmentedControl = NSSegmentedControl(labels: tabs.map({ $0.label }), trackingMode: .selectOne, target: nil, action: nil)
        
        super.init(frame: .zero)
        
        self.orientation = .vertical
        self.spacing = Constants.Settings.margin
        self.translatesAutoresizingMaskIntoConstraints = false
        
        self.segmentedControl.target = self
        self.segmentedControl.action = #selector(self.switchTabs)
        self.segmentedControl.segmentDistribution = .fillEqually
        self.segmentedControl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        self.hintField.alignment = .center
        self.hintField.lineBreakMode = .byTruncatingTail
        self.hintField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        self.tabView.tabViewType = .noTabsNoBorder
        self.tabView.tabViewBorderType = .none
        self.tabView.drawsBackground = false
        for tab in tabs {
            let container = NSView()
            tab.view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(tab.view)
            NSLayoutConstraint.activate([
                tab.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                tab.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                tab.view.topAnchor.constraint(equalTo: container.topAnchor),
                tab.view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            
            let item = NSTabViewItem(identifier: tab.id)
            item.label = tab.label
            item.view = container
            self.tabView.addTabViewItem(item)
        }
        
        for view in [self.segmentedControl, self.hintField, self.tabView] {
            self.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
        }
        
        if let tab = tabs.first {
            self.select(tab.id)
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func select(_ id: String) {
        guard let index = self.tabs.firstIndex(where: { $0.id == id }) else { return }
        self.segmentedControl.selectedSegment = index
        self.hintField.stringValue = self.tabs[index].hint
        self.tabView.selectTabViewItem(at: index)
    }
    
    @objc private func switchTabs(_ sender: NSSegmentedControl) {
        guard self.tabs.indices.contains(sender.selectedSegment) else { return }
        self.select(self.tabs[sender.selectedSegment].id)
    }
}

open class Window: NSStackView {
    private var config: module_c
    private var widgets: [SWidget]
    
    private var tabs: SettingsTabs?
    
    private var modulePreview: PreviewWrapper?
    private var moduleSettings: Settings_v?
    private var popupSettings: Popup_p?
    private var notificationsSettings: NotificationsWrapper?
    
    private var moduleSettingsContainer: NSStackView?
    private var widgetSettingsContainer: NSStackView?
    
    private var enableControl: NSControl?
    private var oneViewBtn: NSSwitch?
    
    private let noPopupSettingsView: EmptyView = EmptyView(msg: localizedString("No options to configure for the popup in this module"))
    private let noNotificationsView: EmptyView = EmptyView(msg: localizedString("No notifications available in this module"))
    
    private var globalOneView: Bool {
        Store.shared.bool(key: "OneView", defaultValue: false)
    }
    private var oneViewState: Bool {
        get { Store.shared.bool(key: "\(self.config.name)_oneView", defaultValue: false) }
        set { Store.shared.set(key: "\(self.config.name)_oneView", value: newValue) }
    }
    
    // macOS decides where separate menu bar items go
    private var canReorder: Bool {
        self.oneViewState || self.globalOneView || Store.shared.bool(key: "CombinedModules", defaultValue: false)
    }
    
    private var isPreviewAvailable: Bool
    private var isPopupSettingsAvailable: Bool
    private var isNotificationsSettingsAvailable: Bool
    
    private var menuBarPreview: MenuBarPreview?
    private var previewScrollView: ScrollableStackView? = nil
    private var disabledPreviewView: NSView? = nil
    
    init(
        config: module_c,
        widgets: [SWidget],
        modulePreview: PreviewWrapper?,
        moduleSettings: Settings_v?,
        popupSettings: Popup_p?,
        notificationsSettings: NotificationsWrapper?
    ) {
        self.config = config
        self.widgets = widgets
        self.modulePreview = modulePreview
        self.moduleSettings = moduleSettings
        self.popupSettings = popupSettings
        self.notificationsSettings = notificationsSettings
        
        self.isPreviewAvailable = config.previewConfig["available"] as? Bool ?? false
        
        self.isPopupSettingsAvailable = config.settingsConfig["popup"] as? Bool ?? false
        self.isNotificationsSettingsAvailable = config.settingsConfig["notifications"] as? Bool ?? false
        
        super.init(frame: NSRect.zero)
        
        self.orientation = .vertical
        self.alignment = .centerX
        self.distribution = .fill
        self.setHuggingPriority(.required, for: .horizontal)
        self.spacing = Constants.Settings.margin
        self.edgeInsets = NSEdgeInsets(
            top: 0,
            left: Constants.Settings.margin,
            bottom: 0,
            right: Constants.Settings.margin
        )
        
        let header = ModuleHeader(module: config.name, icon: config.icon)
        self.enableControl = header.control
        self.add(header)
        
        if config.name == "Remote" {
            let view = self.menuBarTab()
            self.moduleSettingsContainer = NSStackView()
            self.moduleSettingsContainer?.orientation = .vertical
            if let container = self.moduleSettingsContainer {
                view.stackView.addArrangedSubview(container)
            }
            self.loadModuleSettings()
            self.add(view)
        } else {
            self.initTabs()
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.listenForOneView), name: .toggleOneView, object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .toggleOneView, object: nil)
    }
    
    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func setState(_ newState: Bool) {
        toggleNSControlState(self.enableControl, state: newState ? .on : .off)
        self.menuBarPreview?.enabled = newState
        self.previewScrollView?.setAccessibilityHidden(!newState)
        self.disabledPreviewView?.isHidden = newState
    }
    
    private func add(_ view: NSView) {
        self.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: self.widthAnchor, constant: -(Constants.Settings.margin*2)).isActive = true
    }
    
    // MARK: - Tabs
    
    private func initTabs() {
        var tabs: [SettingsTabs.Tab] = [SettingsTabs.Tab(
            id: "menuBar",
            label: localizedString("Menu bar"),
            hint: localizedString("Click a style to show or hide it. You can choose more than one."),
            view: self.menuBarTab()
        )]
        
        if self.isPopupSettingsAvailable {
            tabs.append(SettingsTabs.Tab(
                id: "popup",
                label: localizedString("Popup"),
                hint: localizedString("Options for the window that opens when you click the menu bar item."),
                view: self.scrollView(with: self.popupSettings?.settings() ?? self.noPopupSettingsView)
            ))
        }
        
        if self.isNotificationsSettingsAvailable {
            tabs.append(SettingsTabs.Tab(
                id: "notifications",
                label: localizedString("Notifications"),
                hint: localizedString("Choose when to get a notification."),
                view: self.scrollView(with: self.notificationsSettings ?? self.noNotificationsView)
            ))
        }
        
        let dataView = ScrollableStackView()
        self.moduleSettingsContainer = dataView.stackView
        self.loadModuleSettings()
        tabs.append(SettingsTabs.Tab(
            id: "data",
            label: localizedString("Data"),
            hint: localizedString("Choose what is measured and how it is shown."),
            view: dataView
        ))
        
        if self.isPreviewAvailable, let preview = self.preview() {
            tabs.append(SettingsTabs.Tab(
                id: "live",
                label: localizedString("Live data"),
                hint: localizedString("Current readings and history."),
                view: preview
            ))
        }
        
        let view = SettingsTabs(tabs)
        self.tabs = view
        self.add(view)
    }
    
    private func scrollView(with view: NSView) -> ScrollableStackView {
        let scrollView = ScrollableStackView()
        scrollView.stackView.spacing = 0
        scrollView.stackView.addArrangedSubview(view)
        return scrollView
    }
    
    private func menuBarTab() -> ScrollableStackView {
        let view = ScrollableStackView()
        view.stackView.spacing = Constants.Settings.margin
        
        let preview = MenuBarPreview(widgets: self.widgets)
        self.menuBarPreview = preview
        
        let options = NSStackView()
        options.orientation = .vertical
        options.spacing = Constants.Settings.margin
        options.translatesAutoresizingMaskIntoConstraints = false
        self.widgetSettingsContainer = options
        
        view.stackView.addArrangedSubview(preview)
        view.stackView.addArrangedSubview(StyleGallery(module: self.config.name, widgets: self.widgets, callback: { [weak self] in
            self?.loadModuleSettings()
            self?.loadWidgetSettings()
        }))
        view.stackView.addArrangedSubview(options)
        self.loadWidgetSettings()
        
        return view
    }
    
    private func loadModuleSettings() {
        guard let container = self.moduleSettingsContainer, let settingsView = self.moduleSettings else { return }
        container.subviews.forEach{ $0.removeFromSuperview() }
        settingsView.load(widgets: self.widgets.filter{ $0.isActive }.map{ $0.type })
        container.addArrangedSubview(settingsView)
        settingsView.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true
    }
    
    private func loadWidgetSettings() {
        guard let container = self.widgetSettingsContainer else { return }
        container.subviews.forEach{ $0.removeFromSuperview() }
        self.oneViewBtn = nil
        
        let active = self.widgets.filter({ $0.isActive }).sorted(by: { $0.position < $1.position })
        if active.count > 1 {
            let btn = self.switchView(
                action: #selector(self.toggleOneView),
                state: self.oneViewState
            )
            btn.isEnabled = !self.globalOneView
            self.oneViewBtn = btn
            self.addOptions(PreferencesSection([
                PreferencesRow(
                    localizedString("Merge widgets"),
                    localizedString("The chosen styles stay together and you can change their order."),
                    component: btn
                )
            ]))
        }
        
        for (i, widget) in active.enumerated() {
            self.addOptions(StyleOptions(
                widget: widget,
                canMoveLeft: self.canReorder && i > 0,
                canMoveRight: self.canReorder && i < active.count - 1,
                move: { [weak self] step in self?.move(widget, by: step) },
                openData: { [weak self] in self?.tabs?.select("data") }
            ))
        }
    }
    
    private func addOptions(_ view: NSView) {
        guard let container = self.widgetSettingsContainer else { return }
        container.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true
    }
    
    private func move(_ widget: SWidget, by step: Int) {
        var active = self.widgets.filter({ $0.isActive }).sorted(by: { $0.position < $1.position })
        guard let index = active.firstIndex(where: { $0.type == widget.type }), active.indices.contains(index + step) else { return }
        active.swapAt(index, index + step)
        StyleGallery.save(active, of: self.widgets)
        NotificationCenter.default.post(name: .widgetRearrange, object: nil, userInfo: ["module": self.config.name])
        self.loadWidgetSettings()
    }
    
    private func preview() -> NSView? {
        guard let v = self.modulePreview else { return nil }
        
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        
        let scrollView: ScrollableStackView = ScrollableStackView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.stackView.edgeInsets = NSEdgeInsets(
            top: 0,
            left: 0,
            bottom: Constants.Settings.margin,
            right: 0
        )
        scrollView.stackView.addArrangedSubview(v)
        view.addSubview(scrollView)
        self.previewScrollView = scrollView
        
        let overlay = NSView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        self.disabledPreviewView = overlay
        
        let background = NSVisualEffectView()
        background.translatesAutoresizingMaskIntoConstraints = false
        background.blendingMode = .withinWindow
        background.material = .windowBackground
        background.state = .active
        background.alphaValue = 0.85
        overlay.addSubview(background)
        
        let messageBackground = NSBox()
        messageBackground.translatesAutoresizingMaskIntoConstraints = false
        messageBackground.boxType = .custom
        messageBackground.titlePosition = .noTitle
        messageBackground.borderWidth = 0
        messageBackground.cornerRadius = Constants.Settings.margin
        messageBackground.fillColor = .windowBackgroundColor
        overlay.addSubview(messageBackground)
        
        let message = NSStackView()
        message.translatesAutoresizingMaskIntoConstraints = false
        message.orientation = .vertical
        message.alignment = .centerX
        message.spacing = Constants.Settings.margin
        
        let title = NSTextField(wrappingLabelWithString: localizedString("Preview is unavailable while module is disabled."))
        title.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        title.textColor = .labelColor
        title.alignment = .center
        message.addArrangedSubview(title)
        
        let button = NSButton(title: localizedString("Enable"), target: self, action: #selector(self.enableModule))
        button.bezelStyle = .rounded
        message.addArrangedSubview(button)
        overlay.addSubview(message)
        
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            background.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            background.topAnchor.constraint(equalTo: overlay.topAnchor),
            background.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
            
            messageBackground.leadingAnchor.constraint(equalTo: message.leadingAnchor, constant: -(Constants.Settings.margin*2)),
            messageBackground.trailingAnchor.constraint(equalTo: message.trailingAnchor, constant: Constants.Settings.margin*2),
            messageBackground.topAnchor.constraint(equalTo: message.topAnchor, constant: -(Constants.Settings.margin*2)),
            messageBackground.bottomAnchor.constraint(equalTo: message.bottomAnchor, constant: Constants.Settings.margin*2),
            
            message.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, constant: -(Constants.Settings.margin*6))
        ])
        
        return view
    }
    
    @objc private func enableModule() {
        NotificationCenter.default.post(name: .toggleModule, object: nil, userInfo: ["module": self.config.name, "state": true])
    }
    
    @objc private func toggleOneView(_ sender: NSControl) {
        guard !self.globalOneView else { return }
        self.oneViewState = controlState(sender)
        NotificationCenter.default.post(name: .toggleOneView, object: nil, userInfo: ["module": self.config.name])
        DispatchQueue.main.async { [weak self] in
            self?.loadWidgetSettings()
        }
    }
    
    @objc private func listenForOneView(_ notification: Notification) {
        guard notification.userInfo?["module"] == nil else { return }
        self.loadWidgetSettings()
    }
}
