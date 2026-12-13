import AppKit
import ResolveTouchCore

@MainActor
protocol StatusMenuActions: AnyObject {
    func toggleEnabled()
    func setOutputMode(_ mode: OutputMode)
    func calibrate(page: CalibrationPage)
    func openDiagnostics()
    func openSettings()
    func requestPermissions()
    func resetDefaults()
    func toggleLaunchAtLogin()
    func quit()
}

final class MenuSliderView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    private let slider = NSSlider()
    private let formatter: (Double) -> String
    private let onChange: (Double) -> Void

    init(title: String, value: Double, range: ClosedRange<Double>, formatter: @escaping (Double) -> String, onChange: @escaping (Double) -> Void) {
        self.formatter = formatter
        self.onChange = onChange
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 46))

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .labelColor

        valueLabel.stringValue = formatter(value)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right

        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
        slider.isContinuous = true
        slider.controlSize = .small
        slider.target = self
        slider.action = #selector(sliderChanged)

        addSubview(titleLabel)
        addSubview(valueLabel)
        addSubview(slider)
        autoresizingMask = [.width]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let inset: CGFloat = 14
        titleLabel.frame = NSRect(x: inset, y: bounds.height - 24, width: bounds.width - inset - 72, height: 18)
        valueLabel.frame = NSRect(x: bounds.width - 72, y: bounds.height - 23, width: 56, height: 16)
        slider.frame = NSRect(x: inset - 2, y: 2, width: bounds.width - inset * 2 + 4, height: 20)
    }

    @objc private func sliderChanged() {
        valueLabel.stringValue = formatter(slider.doubleValue)
        onChange(slider.doubleValue)
    }
}

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let controller: GestureController
    private let settingsModel: SettingsModel
    private weak var actions: StatusMenuActions?
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    init(statusItem: NSStatusItem, controller: GestureController, settingsModel: SettingsModel, actions: StatusMenuActions) {
        self.statusItem = statusItem
        self.controller = controller
        self.settingsModel = settingsModel
        self.actions = actions
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.toolTip = "Resolve Touch"
        refreshIcon()
    }

    func refreshIcon() {
        let settings = settingsModel.settings
        let symbol: String
        let description: String
        if !settings.enabled {
            symbol = "pause.circle"
            description = "Resolve Touch 已暂停"
        } else if !Permissions.postEventTrusted {
            symbol = "exclamationmark.triangle"
            description = "Resolve Touch 需要辅助功能权限"
        } else {
            symbol = "hand.draw.fill"
            description = "Resolve Touch"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = description
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        refreshIcon()
        let settings = settingsModel.settings
        let snap = controller.diagnostics.snapshot

        let enable = menuItem(settings.enabled ? "启用 Resolve Touch" : "Resolve Touch 已暂停", action: #selector(toggleEnabled), state: settings.enabled)
        enable.image = symbolImage(settings.enabled ? "checkmark.circle" : "pause.circle")
        menu.addItem(enable)
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: "状态"))
        menu.addItem(statusLine("达芬奇", snap.resolveRunning ? (snap.resolveFrontmost ? "运行中 · 前台" : "运行中 · 后台") : "未运行"))
        let gestureText: String
        switch snap.gestureState {
        case .idle: gestureText = "等待手势"
        case .tracking: gestureText = "双指已捕获"
        case .active:
            gestureText = snap.direction == .zoomIn ? "捏合 · 放大" : (snap.direction == .zoomOut ? "捏合 · 缩小" : "捏合中")
        }
        menu.addItem(statusLine("手势", gestureText))
        menu.addItem(statusLine("区域", snap.inRegion ? "有效 · \(snap.regionPageName)" : snap.regionStatus))
        menu.addItem(statusLine("页面", snap.pageDetection))
        if !Permissions.postEventTrusted {
            let warn = NSMenuItem(title: "⚠️ 缺少“系统与 App 保护覆盖”权限", action: #selector(requestPermissions), keyEquivalent: "")
            warn.target = self
            warn.image = symbolImage("exclamationmark.triangle.fill")
            warn.attributedTitle = NSAttributedString(string: "⚠️ 缺少“系统与 App 保护覆盖”权限，点击授权", attributes: [
                .foregroundColor: NSColor.systemOrange,
                .font: NSFont.systemFont(ofSize: 12, weight: .medium)
            ])
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: "手势调节"))
        let sensitivityView = MenuSliderView(title: "缩放灵敏度", value: settings.sensitivity, range: 0.2...3.0,
                                             formatter: { String(format: "%.2f×", $0) }) { value in
            self.settingsModel.update { $0.sensitivity = value }
        }
        let sensitivityItem = NSMenuItem()
        sensitivityItem.view = sensitivityView
        menu.addItem(sensitivityItem)

        let smoothingView = MenuSliderView(title: "缩放平滑度", value: settings.smoothing, range: 0.0...0.95,
                                           formatter: { String(format: "%.0f%%", $0 * 100) }) { value in
            self.settingsModel.update { $0.smoothing = value }
        }
        let smoothingItem = NSMenuItem()
        smoothingItem.view = smoothingView
        menu.addItem(smoothingItem)

        let invert = menuItem("反转缩放方向", action: #selector(toggleInvert), state: settings.invert)
        invert.image = symbolImage("arrow.left.arrow.right")
        menu.addItem(invert)

        let modeMenu = NSMenu()
        for mode in OutputMode.allCases {
            let item = menuItem(mode.displayName, action: #selector(setOutputMode(_:)), state: settings.outputMode == mode)
            item.representedObject = mode.rawValue
            item.image = symbolImage(mode == .optionScroll ? "scroll" : (mode == .keyZoom ? "keyboard" : "waveform.path.ecg"))
            modeMenu.addItem(item)
        }
        let modeParent = NSMenuItem(title: "缩放实现方式", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        modeParent.image = symbolImage("slider.horizontal.3")
        menu.addItem(modeParent)

        menu.addItem(pageAndRegionMenu(settings: settings))
        menu.addItem(.separator())

        let recalibrate = menuItem("重新校准时间线区域…", action: #selector(calibrateEdit), state: false)
        recalibrate.image = symbolImage("viewfinder")
        menu.addItem(recalibrate)

        let diagnostics = menuItem("手势测试页面…", action: #selector(openDiagnostics), state: false)
        diagnostics.image = symbolImage("waveform.path.ecg.rectangle")
        menu.addItem(diagnostics)

        let settingsItem = menuItem("设置…", action: #selector(openSettings), state: false, key: ",")
        settingsItem.image = symbolImage("gearshape")
        menu.addItem(settingsItem)

        let permission = menuItem("权限检查…", action: #selector(requestPermissions), state: false)
        permission.image = symbolImage(Permissions.postEventTrusted ? "checkmark.shield" : "lock.trianglebadge.exclamationmark")
        menu.addItem(permission)

        let login = menuItem("开机自动启动", action: #selector(toggleLaunchAtLogin), state: LaunchAtLogin.isEnabled)
        login.image = symbolImage("power")
        if LaunchAtLogin.status == .requiresApproval {
            login.title = "开机自动启动（等待系统批准）"
        }
        menu.addItem(login)
        menu.addItem(.separator())

        let reset = menuItem("恢复默认设置…", action: #selector(resetDefaults), state: false)
        reset.image = symbolImage("arrow.counterclockwise")
        menu.addItem(reset)

        let quit = menuItem("退出 Resolve Touch", action: #selector(quit), state: false, key: "q")
        quit.image = symbolImage("power.circle")
        menu.addItem(quit)
    }

    private func pageAndRegionMenu(settings: AppSettings) -> NSMenuItem {
        let submenu = NSMenu()
        let guardItem = menuItem("页面保护", action: #selector(togglePageGuard), state: settings.pageGuard)
        submenu.addItem(guardItem)
        submenu.addItem(menuItem("严格页面校验（识别失败时不缩放）", action: #selector(toggleStrictPageGuard), state: settings.strictPageGuard))
        submenu.addItem(.separator())

        let pages: [(CalibrationPage, Selector, Selector)] = [
            (.edit, #selector(toggleEditPage), #selector(calibrateEdit)),
            (.cut, #selector(toggleCutPage), #selector(calibrateCut)),
            (.fairlight, #selector(toggleFairlightPage), #selector(calibrateFairlight))
        ]
        for (page, toggleSel, calibrateSel) in pages {
            let toggle = menuItem(page.displayName, action: toggleSel, state: settings.isPageEnabled(page))
            submenu.addItem(toggle)
            let hasRegion = settings.hasCalibratedRegion(for: page)
            let cal = menuItem(hasRegion ? "重新校准\(page.shortName)区域…" : "校准\(page.shortName)区域…", action: calibrateSel, state: false)
            cal.indentationLevel = 1
            submenu.addItem(cal)
        }
        submenu.addItem(.separator())
        let note = NSMenuItem(title: "提示：每个页面可单独校准时间线矩形", action: nil, keyEquivalent: "")
        note.isEnabled = false
        submenu.addItem(note)

        let parent = NSMenuItem(title: "页面与区域", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        parent.image = symbolImage("rectangle.3.group")
        return parent
    }

    private func statusLine(_ key: String, _ value: String) -> NSMenuItem {
        let item = NSMenuItem(title: "\(key)：\(value)", action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: "\(key)：\(value)", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        return item
    }

    private func menuItem(_ title: String, action: Selector?, state: Bool = false, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = state ? .on : .off
        return item
    }

    private func symbolImage(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    // MARK: - Actions

    @objc private func toggleEnabled() { actions?.toggleEnabled() }
    @objc private func toggleInvert() {
        settingsModel.update { $0.invert.toggle() }
    }
    @objc private func setOutputMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = OutputMode(rawValue: raw) else { return }
        actions?.setOutputMode(mode)
    }
    @objc private func togglePageGuard() {
        settingsModel.update { $0.pageGuard.toggle() }
    }
    @objc private func toggleStrictPageGuard() {
        settingsModel.update { $0.strictPageGuard.toggle() }
    }
    @objc private func toggleEditPage() {
        settingsModel.update { $0.editEnabled.toggle() }
    }
    @objc private func toggleCutPage() {
        settingsModel.update { $0.cutEnabled.toggle() }
    }
    @objc private func toggleFairlightPage() {
        settingsModel.update { $0.fairlightEnabled.toggle() }
    }
    @objc private func calibrateEdit() { actions?.calibrate(page: .edit) }
    @objc private func calibrateCut() { actions?.calibrate(page: .cut) }
    @objc private func calibrateFairlight() { actions?.calibrate(page: .fairlight) }
    @objc private func openDiagnostics() { actions?.openDiagnostics() }
    @objc private func openSettings() { actions?.openSettings() }
    @objc private func requestPermissions() { actions?.requestPermissions() }
    @objc private func toggleLaunchAtLogin() { actions?.toggleLaunchAtLogin() }
    @objc private func resetDefaults() { actions?.resetDefaults() }
    @objc private func quit() { actions?.quit() }
}
