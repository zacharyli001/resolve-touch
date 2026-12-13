import AppKit
import ResolveTouchCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, StatusMenuActions {
    private var settingsStore: SettingsStore!
    private var settingsModel: SettingsModel!
    private var controller: GestureController!
    private var calibration: CalibrationController!
    private var statusMenu: StatusMenuController!
    private var diagnosticsWindow: DiagnosticsWindowController!
    private var settingsWindow: SettingsWindowController!
    private var statusItem: NSStatusItem!
    private var lastAXPrompt: TimeInterval = 0

    private func launchArguments() -> [String] {
        var args = CommandLine.arguments
        // 开发调试用：open 启动时不方便传参，允许在应用旁的 .debug-flags 文件中读取。
        let flagFile = URL(fileURLWithPath: "/tmp/resolve-touch-debug-flags")
        if let text = try? String(contentsOf: flagFile, encoding: .utf8) {
            args.append(contentsOf: text.split(whereSeparator: { $0 == "\n" || $0 == " " }).map(String.init))
        }
        return args
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchArgs = launchArguments()
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = nil

        let store = SettingsStore(directory: SettingsStoreDirectory.defaultDirectory)
        settingsStore = store
        settingsModel = SettingsModel(store: store)
        controller = GestureController(settingsModel: settingsModel)
        calibration = CalibrationController()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusMenu = StatusMenuController(statusItem: statusItem, controller: controller, settingsModel: settingsModel, actions: self)
        diagnosticsWindow = DiagnosticsWindowController(
            controller: controller,
            settingsModel: settingsModel,
            handlers: DiagnosticsActionHandlers(
                calibrate: { [weak self] in self?.calibrate(page: .edit) },
                exportAXTree: { [weak self] in self?.exportAXTree() },
                openSettings: { [weak self] in self?.openSettings() },
                openAccessibility: { [weak self] in self?.requestPermissions() }
            )
        )
        settingsWindow = SettingsWindowController(
            controller: controller,
            settingsModel: settingsModel,
            handlers: SettingsActionHandlers(
                calibrate: { [weak self] page in self?.calibrate(page: page) },
                openAccessibility: { [weak self] in self?.requestPermissions() },
                resetDefaults: { [weak self] in self?.resetDefaults() }
            )
        )

        controller.start()

        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.statusMenu.refreshIcon() }
        }

        let defaults = UserDefaults.standard
        let shownWelcome = defaults.bool(forKey: "ResolveTouch.hasShownWelcome")
        if !shownWelcome {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.showWelcome()
            }
        } else if !Permissions.accessibilityTrusted && UserDefaults.standard.bool(forKey: "ResolveTouch.shouldOpenDiagnosticsOnPermissionLoss") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.openDiagnostics()
            }
        }

        if settingsModel.settings.showDiagnosticsOnLaunch || launchArgs.contains("--diagnostics") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.openDiagnostics()
            }
        }
        if launchArgs.contains("--settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.openSettings()
            }
        }
        if launchArgs.contains("--open-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.statusItem.button?.performClick(nil)
            }
        }
        if launchArgs.contains("--request-accessibility") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.requestPermissions()
            }
        }
        if launchArgs.contains("--key-command") {
            settingsModel.update {
                $0.zoomInKey = KeyCombo(keyCode: 0x18, command: true)
                $0.zoomOutKey = KeyCombo(keyCode: 0x1B, command: true)
            }
        }
        if let variantArg = launchArgs.first(where: { $0.hasPrefix("--variant=") }),
           let variant = ScrollVariant(rawValue: String(variantArg.dropFirst("--variant=".count))) {
            settingsModel.update { $0.scrollVariant = variant }
        }
        if launchArgs.contains("--raise-resolve") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, let pid = self.controller.tracker.resolvePID else { return }
                _ = WindowRaiser.raise(pid: pid)
                self.controller.tracker.resolveApp?.activate(options: [.activateIgnoringOtherApps])
                DiagnosticsLogger.shared.log("raise-resolve pid=\(pid) ax=\(Permissions.accessibilityTrusted)")
            }
        }
        if launchArgs.contains("--probe") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self else { return }
                self.controller.runOutputProbe(variant: self.settingsModel.settings.scrollVariant, increase: !launchArgs.contains("--probe-out"), middleFocus: launchArgs.contains("--middle-focus"), leftFocus: launchArgs.contains("--left-focus"))
            }
        }
        if launchArgs.contains("--request-control") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                let granted = Permissions.requestControlAccess()
                DiagnosticsLogger.shared.log("requestControlAccess granted=\(granted) post=\(Permissions.postEventTrusted)")
                _ = self
            }
        }
        if launchArgs.contains("--tcc-prompt") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                _ = Permissions.requestAccessibility()
            }
        }
        if launchArgs.contains("--autoregion") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self else { return }
                self.controller.tracker.refresh(force: true)
                if let main = self.controller.tracker.mainWindow, self.settingsModel.settings.editRegion == nil {
                    let region = NormalizedRect(x: 0.33, y: 0.52, width: 0.66, height: 0.46)
                    self.controller.setRegion(region, page: .edit)
                    self.settingsModel.update { $0.editEnabled = true }
                    DiagnosticsLogger.shared.log("autoregion applied to window \(main.frame)")
                }
            }
        }
        if launchArgs.contains("--autotest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self else { return }
                guard Permissions.postEventTrusted else {
                    DiagnosticsLogger.shared.log("autotest skipped: control permission missing")
                    return
                }
                DiagnosticsLogger.shared.log("autotest starting")
                self.controller.runOutputTest(increase: true)
            }
        }
        if launchArgs.contains("--calibrate") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.calibrate(page: .edit)
            }
        }
        DiagnosticsLogger.shared.log("app launched; ax=\(Permissions.accessibilityTrusted) post=\(Permissions.postEventTrusted) version=1.0.0 argv=\(launchArgs.joined(separator: " "))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let frame = self.statusItem.button?.window?.frame ?? .zero
            DiagnosticsLogger.shared.log("status item visible=\(self.statusItem.isVisible) windowFrame=\(frame) buttonFrame=\(self.statusItem.button?.frame ?? .zero)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.output.releaseOption()
        controller.stop()
        settingsModel.saveNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { settingsWindow.show() }
        return true
    }

    // MARK: - 首次启动

    private func showWelcome() {
        UserDefaults.standard.set(true, forKey: "ResolveTouch.hasShownWelcome")
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "欢迎使用 Resolve Touch"
        alert.informativeText = """
        用双指捏合直接缩放达芬奇时间线，效果类似 Premiere Pro。

        开始前需要两步：
        1. 授予“系统与 App 保护覆盖”权限（用于向达芬奇发送 Option+滚轮缩放事件）
        2. 在达芬奇剪辑页框选一次时间线区域

        所有处理都在本机完成，不联网、不记录输入内容。
        """
        alert.addButton(withTitle: "开始设置")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if Permissions.postEventTrusted {
                calibrate(page: .edit)
            } else {
                requestPermissions()
            }
        }
    }

    // MARK: - StatusMenuActions

    func toggleEnabled() {
        settingsModel.update { $0.enabled.toggle() }
        if !settingsModel.settings.enabled {
            controller.cancelGesture(reason: "已暂停")
        }
        statusMenu.refreshIcon()
    }

    func setOutputMode(_ mode: OutputMode) {
        settingsModel.update { $0.outputMode = mode }
        controller.cancelGesture(reason: "已切换输出方式")
    }

    func calibrate(page: CalibrationPage) {
        controller.tracker.refresh(force: true)
        guard controller.tracker.isRunning else {
            showAlert(title: "达芬奇未运行", message: "请先打开 DaVinci Resolve，进入剪辑页面并打开一个项目，然后重新校准。")
            return
        }
        guard let main = controller.tracker.mainWindow else {
            showAlert(title: "未找到达芬奇主窗口", message: "请确认达芬奇窗口没有最小化，然后重试。")
            return
        }
        guard let resolve = controller.tracker.resolveApp else { return }

        // 先切回达芬奇，让用户看到要框选的界面，再弹出覆盖层。
        resolve.activate(options: [.activateIgnoringOtherApps])
        let initial = settingsModel.settings.region(for: page).map { RegionMath.globalRect(for: $0, in: main.frame) }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.controller.tracker.refresh(force: true)
            guard let mainNow = self.controller.tracker.mainWindow else { return }
            guard let screen = self.screen(for: mainNow) else {
                self.showAlert(title: "无法定位显示器", message: "请把达芬奇窗口移动到一个可用的显示器上。")
                return
            }
            self.calibration.begin(initialRect: initial, on: screen) { rect in
                guard let rect else { return }
                self.controller.tracker.refresh(force: true)
                let frame = self.controller.tracker.mainWindow?.frame ?? mainNow.frame
                let normalized = RegionMath.normalize(rect, in: frame)
                guard RegionMath.isValid(normalized) else {
                    self.showAlert(title: "区域无效", message: "选择区域太小或超出窗口。请重新框选时间线标尺和轨道部分。")
                    return
                }
                if normalized.width > 0.99 && normalized.height > 0.92 {
                    let confirm = NSAlert()
                    confirm.messageText = "区域看起来覆盖了整个窗口"
                    confirm.informativeText = "这会把监视器、素材池等区域也纳入缩放范围。建议只框选时间线标尺与轨道。\n\n仍要使用这个区域吗？"
                    confirm.addButton(withTitle: "重新框选")
                    confirm.addButton(withTitle: "仍然使用")
                    if confirm.runModal() != .alertSecondButtonReturn {
                        self.calibrate(page: page)
                        return
                    }
                }
                self.controller.setRegion(normalized, page: page)
                self.settingsModel.update { settings in
                    switch page {
                    case .edit: settings.editEnabled = true
                    case .cut: settings.cutEnabled = true
                    case .fairlight: settings.fairlightEnabled = true
                    }
                }
                self.showToast(title: "已保存\(page.shortName)时间线区域", message: "将鼠标放在该区域，双指捏合即可缩放。若没有反应，请打开手势测试页面排查。")
            }
        }
    }

    func openDiagnostics() {
        diagnosticsWindow.show()
    }

    func openSettings() {
        settingsWindow.show()
    }

    func requestPermissions() {
        if Permissions.postEventTrusted {
            showAlert(title: "辅助功能权限已授予", message: "Resolve Touch 已可以向达芬奇发送缩放事件。\n\n如果仍然没有反应，请打开“手势测试页面”，确认区域识别和输出计数。")
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要“系统与 App 保护覆盖”权限"
        alert.informativeText = """
        macOS 27.3 起，向达芬奇发送模拟滚轮事件需要“系统与 App 保护覆盖”权限。

        授权方法：
        1. 系统设置 → 隐私与安全性 → 系统与 App 保护覆盖
        2. 点左下角“+”，选择 Resolve Touch.app
        3. 选择“选取 App”，只勾选 DaVinci Resolve（推荐，权限最小）
           或选择“绕过系统保护”
        4. 回到达芬奇，双指捏合测试

        本应用只向达芬奇发送 Option+滚轮缩放事件，不读取、不记录键盘输入或文本。
        """
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            _ = Permissions.requestControlAccess()
            Permissions.openControlSettings()
            lastAXPrompt = ProcessInfo.processInfo.systemUptime
        }
    }

    func resetDefaults() {
        let alert = NSAlert()
        alert.messageText = "恢复默认设置？"
        alert.informativeText = "将恢复灵敏度、平滑度、页面开关、输出方式等默认值。已校准的时间线区域会保留。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        settingsModel.resetToDefaults()
        controller.cancelGesture(reason: "已恢复默认设置")
        statusMenu.refreshIcon()
    }

    func toggleLaunchAtLogin() {
        let target = !LaunchAtLogin.isEnabled
        do {
            try LaunchAtLogin.setEnabled(target)
            if LaunchAtLogin.status == .requiresApproval {
                showAlert(title: "已添加登录项", message: "请在“系统设置 → 通用 → 登录项”中允许 Resolve Touch。")
            }
        } catch {
            showAlert(title: "无法修改开机启动", message: "\(error.localizedDescription)\n\n你也可以在“系统设置 → 通用 → 登录项与扩展”中手动添加。")
        }
    }

    func quit() {
        controller.output.releaseOption()
        controller.stop()
        settingsModel.saveNow()
        NSApp.terminate(nil)
    }

    // MARK: - DiagnosticsActions

    func calibrateFromDiagnostics() {
        calibrate(page: .edit)
    }

    func exportAXTree() {
        controller.exportAXTree { url in
            if url == nil {
                self.showAlert(title: "AX 树导出失败", message: "请确认已授予辅助功能权限并正在运行达芬奇。")
            }
        }
    }

    // MARK: - Helpers

    private func screen(for window: WindowRecord) -> NSScreen? {
        // WindowRecord 使用 CG 全局坐标（左上原点），NSScreen 使用 Cocoa 坐标（左下原点）。
        let screens = NSScreen.screens
        guard let mainHeight = screens.first?.frame.height else { return nil }
        let cocoaRect = CGRect(x: window.frame.minX,
                               y: mainHeight - window.frame.maxY,
                               width: window.frame.width,
                               height: window.frame.height)
        return screens.max { a, b in
            let ra = a.frame.intersection(cocoaRect)
            let rb = b.frame.intersection(cocoaRect)
            return (ra.width * ra.height) < (rb.width * rb.height)
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showToast(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        if let resolve = controller.tracker.resolveApp {
            resolve.activate(options: [])
        }
    }
}

