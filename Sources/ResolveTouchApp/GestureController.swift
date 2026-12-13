import AppKit
import Combine
import CoreGraphics
import Foundation
import ResolveTouchCore

/// 手势 → 区域判定 → 输出的总协调器。所有方法均在主线程运行。
@MainActor
final class GestureController {
    let settingsModel: SettingsModel
    let diagnostics = DiagnosticsModel()
    let tracker = ResolveTracker()
    let pageDetector = ResolvePageDetector()
    let output = OutputEngine()

    private let mt = MultitouchSource.shared
    private let pageQueue = DispatchQueue(label: "com.zachary.resolvetouch.ax", qos: .utility)

    private var pinch = PinchProcessor()
    private var planner = OutputPlanner()
    private var currentPage: ResolvePageDetector.PageKind = .unknown
    private var pageDetectionStatus = "未启用"
    private var pageDetectionError: String?
    private var lastPageRefresh: TimeInterval = 0
    private var pageRefreshInFlight = false

    private var drainTimer: Timer?
    private var maintenanceTimer: Timer?
    private var testTimer: Timer?
    private var probeTimer: Timer?
    private var testOriginalMouse: CGPoint?
    private var probeOriginalMouse: CGPoint?

    private var lastTouchFrameTime: TimeInterval = 0
    private var previousTouchFrameTime: TimeInterval = 0
    private var lastSentPixels = 0
    private var lastFrameFingerCount = 0
    private var lastFrameDistance: Double = 0

    private var velocityHistory: [Double] = []
    private var gestureStartCount: UInt64 = 0
    private var lastDeltaLog: Double = 0
    private var lastDirection: PinchDirection?
    private var lastCumulativeLog: Double = 0
    private var lastSpeed: Double = 0
    private var lastOutputGestureActive = false
    private var lastSnapshotTime: TimeInterval = 0
    private var lastEligibility = Eligibility.denied("尚未就绪", point: .zero)
    private var lastErrorText = "—"
    private var isTestingOutput = false
    private var frameCount: UInt64 = 0
    private var testRemaining = 0

    private var magnifyMonitor: Any?
    private var magnifyEventCount: UInt64 = 0
    private var magnifyActive = false
    private var lastMagnifyTime: TimeInterval = 0
    private var systemGestureDeltaAccum: Double = 0

    private var observers: [NSObjectProtocol] = []
    private var started = false

    init(settingsModel: SettingsModel) {
        self.settingsModel = settingsModel
    }

    // MARK: - 生命周期

    func start() {
        guard !started else { return }
        started = true

        settingsModel.onChange = { [weak self] settings in
            MainActor.assumeIsolated { self?.apply(settings) }
        }
        apply(settingsModel.settings)

        mt.onFrame = { [weak self] frame in
            MainActor.assumeIsolated { self?.handleTouchFrame(frame) }
        }
        mt.onError = { [weak self] message in
            MainActor.assumeIsolated {
                self?.lastErrorText = message
                self?.publish(force: true)
            }
        }
        output.releaseOption()
        let startedMT = mt.start()
        if !startedMT {
            lastErrorText = mt.lastError ?? "触控板监听启动失败"
        }
        DiagnosticsLogger.shared.log("gesture controller started; mt=\(startedMT) devices=\(mt.deviceDescription) ax=\(Permissions.accessibilityTrusted)")

        installMagnifyMonitor()
        startMaintenance()
        installWorkspaceObservers()
        refreshPage(force: true)
        publish(force: true)
    }

    func stop() {
        guard started else { return }
        started = false
        cancelGesture(reason: "应用退出")
        stopTimers()
        mt.onFrame = nil
        mt.onError = nil
        mt.stop()
        if let magnifyMonitor {
            NSEvent.removeMonitor(magnifyMonitor)
            self.magnifyMonitor = nil
        }
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer, name: nil, object: nil)
        }
        observers.removeAll()
        settingsModel.saveNow()
    }

    private func apply(_ settings: AppSettings) {
        pinch.apply(settings)
        planner.basePixelsPerLog = settings.basePixelsPerLog
        planner.invert = settings.invert
        planner.maxEventsPerSecond = settings.maxEventsPerSecond
        if !settings.enabled {
            cancelGesture(reason: "已暂停")
        }
        if settings.pageGuard {
            refreshPage(force: true)
        } else {
            pageDetectionStatus = "已关闭"
            currentPage = .unknown
        }
        publish(force: true)
    }

    private func startMaintenance() {
        maintenanceTimer?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.maintenanceTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        maintenanceTimer = timer
    }

    private func stopTimers() {
        maintenanceTimer?.invalidate()
        maintenanceTimer = nil
        drainTimer?.invalidate()
        drainTimer = nil
        testTimer?.invalidate()
        testTimer = nil
    }

    private func installWorkspaceObservers() {
        let center = NotificationCenter.default
        let activate = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.tracker.refresh(force: true)
                if !self.tracker.isFrontmost {
                    self.cancelGesture(reason: "达芬奇已失去前台")
                }
                self.refreshPage(force: true)
                self.publish(force: true)
            }
        }
        let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cancelGesture(reason: "系统唤醒")
                self.pinch.reset()
                _ = self.mt.start()
                self.tracker.refresh(force: true)
                self.refreshPage(force: true)
                self.publish(force: true)
            }
        }
        let sleep = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cancelGesture(reason: "系统睡眠")
            }
        }
        let screens = center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tracker.refresh(force: true)
                self?.publish(force: true)
            }
        }
        observers = [activate, wake, sleep, screens]
    }

    // MARK: - 手势输入

    private func handleTouchFrame(_ frame: MultitouchSource.Frame) {
        lastTouchFrameTime = frame.timestamp
        frameCount &+= 1
        lastFrameFingerCount = frame.rawFingerCount
        if frame.points.count == 2 {
            lastFrameDistance = frame.points[0].distance(to: frame.points[1])
        } else {
            lastFrameDistance = 0
        }

        guard settingsModel.settings.enabled, settingsModel.settings.inputSource == .rawTouch else {
            if pinch.state != .idle { cancelGesture(reason: "输入源已切换") }
            publishIfNeeded()
            return
        }

        let now = frame.timestamp
        let frameDT = max(now - previousTouchFrameTime, 1.0 / 240.0)
        previousTouchFrameTime = now
        let point = currentMouseLocation()
        tracker.refresh()
        let eligibility = evaluateEligibility(point: point, now: now)
        lastEligibility = eligibility

        guard eligibility.allowed else {
            if pinch.state != .idle {
                DiagnosticsLogger.shared.log("gesture cancelled by gate: \(eligibility.reason)")
                cancelGesture(reason: eligibility.reason)
            }
            publishIfNeeded()
            return
        }

        let result = pinch.update(points: frame.points, now: now)
        lastCumulativeLog = result.cumulativeLog

        if result.didStart {
            gestureStartCount &+= 1
            DiagnosticsLogger.shared.log("gesture started; fingers=\(result.fingerCount) distance=\(String(format: "%.3f", result.fingerDistance)) page=\(currentPage.rawValue) region=\(eligibility.page?.rawValue ?? "-")")
            planner.reset()
            output.resetGesture()
            lastOutputGestureActive = true
            startDrainTimer()
        }

        if result.deltaLog != 0 {
            if Int(frameCount) % 6 == 0 {
                DiagnosticsLogger.shared.log("delta=\(String(format: "%+.5f", result.deltaLog)) distance=\(String(format: "%.3f", result.fingerDistance)) speed=\(String(format: "%.1f", lastSpeed))")
            }
            lastDeltaLog = result.deltaLog
            lastDirection = result.direction
            lastSpeed = result.deltaLog / min(max(frameDT, 1.0 / 240.0), 1.0 / 20.0)
            recordVelocity(result.deltaLog)
            if settingsModel.settings.outputMode != .diagnosticsOnly {
                planner.enqueue(logDelta: result.deltaLog)
            }
        } else if result.isStatic {
            lastSpeed = 0
            // 手指停止：立即丢弃尚未发送的余量，避免手势结束后继续缩放。
            if pinch.state == .active {
                planner.reset()
            }
        }

        if result.didEnd {
            DiagnosticsLogger.shared.log("gesture ended; cumulative=\(String(format: "%.4f", result.cumulativeLog)) events=\(output.sentEventCount)")
            finishGesture(reason: "手势结束")
        }
        publishIfNeeded()
    }

    private func installMagnifyMonitor() {
        let mask: NSEvent.EventTypeMask = [.magnify, .swipe, .rotate]
        magnifyMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handleGlobalGesture(event) }
        }
    }

    /// 全局 NSEvent 监听器在 macOS 上通常收不到其他应用的 magnify 事件。
    /// 这里保留它用于诊断和“实验性系统捏合”输入源，并如实显示事件计数。
    private func handleGlobalGesture(_ event: NSEvent) {
        guard event.type == .magnify else { return }
        magnifyEventCount &+= 1
        guard settingsModel.settings.inputSource == .systemGesture,
              settingsModel.settings.enabled else {
            publishIfNeeded()
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let point = currentMouseLocation()
        tracker.refresh()
        let eligibility = evaluateEligibility(point: point, now: now)
        lastEligibility = eligibility
        guard eligibility.allowed else {
            if magnifyActive { finishSystemGesture() }
            publishIfNeeded()
            return
        }

        if event.phase == .began {
            magnifyActive = true
            systemGestureDeltaAccum = 0
            gestureStartCount &+= 1
            planner.reset()
            output.resetGesture()
            lastOutputGestureActive = true
            startDrainTimer()
        }
        if magnifyActive {
            lastMagnifyTime = now
            let delta = log(max(0.05, 1.0 + Double(event.magnification))) * settingsModel.settings.sensitivity
            if abs(delta) > 0 {
                systemGestureDeltaAccum += delta
                lastDeltaLog = delta
                lastDirection = delta >= 0 ? .zoomIn : .zoomOut
                recordVelocity(delta)
                if settingsModel.settings.outputMode != .diagnosticsOnly {
                    planner.enqueue(logDelta: delta)
                }
            }
            if event.phase == .ended || event.phase == .cancelled {
                finishSystemGesture()
            }
        }
        publishIfNeeded()
    }

    private func finishSystemGesture() {
        magnifyActive = false
        lastOutputGestureActive = false
        planner.reset()
        output.endGesture(at: currentMouseLocation(), resolvePID: tracker.resolvePID, variant: settingsModel.settings.scrollVariant)
        output.resetGesture()
        stopDrainTimer()
        publish(force: true)
    }

    // MARK: - 输出

    private func startDrainTimer() {
        guard drainTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 100.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.drainTick() }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        drainTimer = timer
    }

    private func stopDrainTimer() {
        drainTimer?.invalidate()
        drainTimer = nil
    }

    private func drainTick() {
        guard lastOutputGestureActive else {
            stopDrainTimer()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let point = currentMouseLocation()

        tracker.refresh()
        let eligibility = evaluateEligibility(point: point, now: now)
        lastEligibility = eligibility
        guard eligibility.allowed else {
            cancelGesture(reason: eligibility.reason)
            return
        }

        let settings = settingsModel.settings
        let variant = settings.scrollVariant

        if variant == .keyCommandEqual {
            if let step = planner.takeKeyStep(now: now) {
                let combo = step > 0 ? settings.zoomInKey : settings.zoomOutKey
                _ = output.sendKeyZoom(increase: step > 0, combo: combo)
                lastSentPixels = step
                publish(force: true)
                return
            }
        } else if variant.isLine {
            if let sign = planner.takeLine(now: now) {
                _ = output.send(pixels: sign * 8, at: point, resolvePID: tracker.resolvePID, variant: variant)
                lastSentPixels = sign * 8
                publish(force: true)
                return
            }
        } else if let pixels = planner.take(now: now) {
            _ = output.send(pixels: pixels, at: point, resolvePID: tracker.resolvePID, variant: variant)
            lastSentPixels = pixels
            if output.sentEventCount % 20 == 0 {
                DiagnosticsLogger.shared.log("output sent=\(output.sentEventCount) pxTotal=\(output.sentPixelTotal)")
            }
            publish(force: true)
            return
        }

        if pinch.state != .active && !magnifyActive {
            // 手势已经结束但仍然有排队像素：直接丢弃，避免结束后继续缩放。
            planner.reset()
            lastOutputGestureActive = false
            output.endGesture(at: point, resolvePID: tracker.resolvePID, variant: settingsModel.settings.scrollVariant)
            output.resetGesture()
            stopDrainTimer()
            publish(force: true)
        }
    }

    private func finishGesture(reason: String) {
        output.releaseOption()
        let point = currentMouseLocation()
        planner.reset()
        lastOutputGestureActive = false
        output.endGesture(at: point, resolvePID: tracker.resolvePID, variant: settingsModel.settings.scrollVariant)
        output.resetGesture()
        stopDrainTimer()
        lastSpeed = 0
        publish(force: true)
    }

    func cancelGesture(reason: String) {
        output.releaseOption()
        if pinch.state != .idle {
            _ = pinch.cancel()
        }
        magnifyActive = false
        planner.reset()
        if lastOutputGestureActive {
            output.endGesture(at: currentMouseLocation(), resolvePID: tracker.resolvePID, variant: settingsModel.settings.scrollVariant)
            output.resetGesture()
        }
        lastOutputGestureActive = false
        isTestingOutput = false
        testRemaining = 0
        testTimer?.invalidate()
        testTimer = nil
        probeTimer?.invalidate()
        probeTimer = nil
        stopDrainTimer()
        lastSpeed = 0
        if !reason.isEmpty {
            lastErrorText = reason
        }
        publish(force: true)
    }

    /// 诊断用：在已校准时间线区域的中心连续发送一段 Option+滚轮，验证达芬奇是否响应。
    /// 因为点击诊断按钮会让本应用成为前台应用，所以这里会先激活达芬奇再发送。
    func runOutputTest(increase: Bool) {
        guard !isTestingOutput else { return }
        tracker.refresh(force: true)
        guard tracker.isRunning else {
            lastErrorText = "达芬奇未运行，无法测试输出"
            publish(force: true)
            return
        }
        guard let main = tracker.mainWindow else {
            lastErrorText = "未找到达芬奇主窗口"
            publish(force: true)
            return
        }
        guard let region = settingsModel.settings.editRegion ?? settingsModel.settings.cutRegion ?? settingsModel.settings.fairlightRegion else {
            lastErrorText = "请先校准时间线区域，再发送测试输出"
            publish(force: true)
            return
        }
        let target = RegionMath.globalRect(for: region, in: main.frame)
        let point = CGPoint(x: target.midX, y: target.midY)
        guard let resolve = tracker.resolveApp else { return }
        testOriginalMouse = currentMouseLocation()
        CGWarpMouseCursorPosition(point)

        isTestingOutput = true
        testRemaining = 30
        lastErrorText = "正在激活达芬奇并发送测试滚轮…"
        publish(force: true)
        resolve.activate(options: [.activateIgnoringOtherApps])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            guard self.tracker.isFrontmost else {
                self.isTestingOutput = false
                self.lastErrorText = "达芬奇没有成为前台应用，测试取消"
                self.publish(force: true)
                return
            }
            self.lastErrorText = "正在发送测试滚轮…"
            self.testTimer?.invalidate()
            let step = increase ? 4 : -4
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    guard self.testRemaining > 0 else {
                        timer.invalidate()
                        self.testTimer = nil
                        self.isTestingOutput = false
                        self.output.endGesture(at: point, resolvePID: self.tracker.resolvePID, variant: self.settingsModel.settings.scrollVariant)
                        self.output.resetGesture()
                        if let original = self.testOriginalMouse {
                            CGWarpMouseCursorPosition(original)
                            self.testOriginalMouse = nil
                        }
                        self.lastErrorText = "测试输出完成（\(increase ? "放大" : "缩小")）"
                        self.publish(force: true)
                        return
                    }
                    self.testRemaining -= 1
                    _ = self.output.send(pixels: step, at: point, resolvePID: self.tracker.resolvePID, variant: self.settingsModel.settings.scrollVariant)
                    self.lastSentPixels = step
                    self.publish(force: true)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.testTimer = timer
        }
    }

    // MARK: - 输出变体探针

    /// 自动向时间线中心发送一组滚轮/按键事件，用于判断哪种注入方式真正被达芬奇接受。
    /// 不依赖当前是否有手势，也不检查 postEvent 预检，仅用于诊断。
    func runOutputProbe(variant: ScrollVariant, increase: Bool = true, middleFocus: Bool = false, leftFocus: Bool = false) {
        probeTimer?.invalidate()
        probeTimer = nil
        tracker.refresh(force: true)
        guard tracker.isRunning, let main = tracker.mainWindow else {
            DiagnosticsLogger.shared.log("probe \(variant.rawValue) aborted: resolve/window missing")
            return
        }
        let settings = settingsModel.settings
        guard let region = settings.editRegion ?? settings.cutRegion ?? settings.fairlightRegion else {
            DiagnosticsLogger.shared.log("probe \(variant.rawValue) aborted: no region")
            return
        }
        let rect = RegionMath.globalRect(for: region, in: main.frame)
        let point = CGPoint(x: rect.midX, y: rect.midY)
        guard let resolve = tracker.resolveApp else { return }
        probeOriginalMouse = currentMouseLocation()
        CGWarpMouseCursorPosition(point)

        resolve.activate(options: [.activateIgnoringOtherApps])
        DiagnosticsLogger.shared.log("probe \(variant.rawValue) requesting frontmost ax=\(Permissions.accessibilityTrusted) post=\(Permissions.postEventTrusted)")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            guard self.tracker.isFrontmost else {
                DiagnosticsLogger.shared.log("probe \(variant.rawValue) aborted: resolve not frontmost")
                return
            }
            let count = variant == .keyCommandEqual ? 12 : 24
            var remaining = count
            let interval: TimeInterval = variant == .keyCommandEqual ? 0.10 : (variant.isLine ? 0.06 : 0.03)
            if leftFocus {
                let focusPoint = CGPoint(x: rect.minX + 14, y: rect.midY)
                self.output.sendLeftClick(at: focusPoint)
                DiagnosticsLogger.shared.log("probe left-click track header at \(focusPoint)")
            }
            if middleFocus {
                self.output.sendMiddleClick(at: point)
                DiagnosticsLogger.shared.log("probe middle-click focus at \(point)")
            }
            DiagnosticsLogger.shared.log("probe \(variant.rawValue) start count=\(count) interval=\(interval) increase=\(increase)")
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    guard remaining > 0 else {
                        timer.invalidate()
                        self.probeTimer = nil
                        self.output.endGesture(at: point, resolvePID: self.tracker.resolvePID, variant: variant)
                        self.output.resetGesture()
                        if let original = self.probeOriginalMouse {
                            CGWarpMouseCursorPosition(original)
                            self.probeOriginalMouse = nil
                        }
                        DiagnosticsLogger.shared.log("probe \(variant.rawValue) end events=\(self.output.sentEventCount) px=\(self.output.sentPixelTotal)")
                        self.publish(force: true)
                        return
                    }
                    remaining -= 1
                    if variant == .keyCommandEqual {
                        _ = self.output.sendKeyZoom(increase: true, combo: self.settingsModel.settings.zoomInKey)
                    } else {
                        _ = self.output.send(pixels: increase ? 8 : -8, at: point, resolvePID: self.tracker.resolvePID, variant: variant)
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.probeTimer = timer
        }
    }

    // MARK: - 判定

    private struct Eligibility {
        var allowed: Bool
        var reason: String
        var page: CalibrationPage?
        var region: NormalizedRect?
        var point: CGPoint

        static func denied(_ reason: String, point: CGPoint) -> Eligibility {
            Eligibility(allowed: false, reason: reason, page: nil, region: nil, point: point)
        }
    }

    private func evaluateEligibility(point: CGPoint, now: TimeInterval) -> Eligibility {
        let settings = settingsModel.settings
        guard settings.enabled else {
            return .denied("已暂停", point: point)
        }
        guard let resolve = tracker.resolveApp else {
            return .denied("达芬奇未运行", point: point)
        }
        guard tracker.isFrontmost else {
            return .denied("达芬奇不在前台", point: point)
        }
        guard let main = tracker.mainWindow else {
            return .denied("未找到达芬奇主窗口", point: point)
        }
        guard main.frame.contains(point) else {
            return .denied("光标不在达芬奇窗口内", point: point)
        }
        guard tracker.isPointOnResolveMainWindow(point) else {
            return .denied("光标被弹窗或浮动面板遮挡", point: point)
        }

        var page: CalibrationPage?
        if settings.pageGuard {
            if let detected = currentPage.calibrationPage {
                page = detected
                if !settings.isPageEnabled(detected) {
                    return .denied("当前页面（\(detected.shortName)）未启用", point: point)
                }
            } else if currentPage == .unknown {
                if settings.strictPageGuard {
                    return .denied("无法识别达芬奇当前页面（严格模式）", point: point)
                }
                page = .edit
            } else {
                return .denied("当前为\(currentPage.displayName)页面，不处理手势", point: point)
            }
        } else {
            page = firstRegionContaining(point: point, mainFrame: main.frame, settings: settings)
        }

        guard let page else {
            return .denied("未识别到可用时间线区域", point: point)
        }
        guard settings.isPageEnabled(page) else {
            return .denied("\(page.shortName)时间线未启用", point: point)
        }
        guard let region = settings.region(for: page) else {
            return .denied("尚未校准\(page.shortName)时间线区域", point: point)
        }
        guard RegionMath.contains(point: point, region: region, in: main.frame) else {
            return .denied("光标不在\(page.shortName)时间线区域", point: point)
        }
        _ = resolve
        return Eligibility(allowed: true, reason: "有效", page: page, region: region, point: point)
    }

    private func firstRegionContaining(point: CGPoint, mainFrame: CGRect, settings: AppSettings) -> CalibrationPage? {
        for page in [CalibrationPage.edit, .cut, .fairlight] {
            guard settings.isPageEnabled(page), let region = settings.region(for: page) else { continue }
            if RegionMath.contains(point: point, region: region, in: mainFrame) {
                return page
            }
        }
        return nil
    }

    private func currentMouseLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func recordVelocity(_ delta: Double) {
        velocityHistory.append(delta)
        if velocityHistory.count > 120 {
            velocityHistory.removeFirst(velocityHistory.count - 120)
        }
    }

    // MARK: - 周期任务

    private func maintenanceTick() {
        tracker.refresh()
        let now = ProcessInfo.processInfo.systemUptime

        if settingsModel.settings.enabled && !tracker.isFrontmost && lastOutputGestureActive {
            cancelGesture(reason: "达芬奇已失去前台")
        }

        if pinch.state != .idle {
            if let ended = pinch.tick(now: now), ended.didEnd {
                finishGesture(reason: "手势停止")
            }
        }
        if magnifyActive && now - lastMagnifyTime > 0.25 {
            finishSystemGesture()
        }
        if pinch.state == .idle && !lastOutputGestureActive {
            lastSpeed = 0
        }

        if settingsModel.settings.pageGuard {
            refreshPage(force: false)
        }

        publishIfNeeded()
    }

    private func refreshPage(force: Bool) {
        guard settingsModel.settings.pageGuard else {
            currentPage = .unknown
            pageDetectionStatus = "已关闭"
            return
        }
        guard AXIsProcessTrusted() else {
            currentPage = .unknown
            pageDetectionStatus = "需要辅助功能权限"
            return
        }
        guard let pid = tracker.resolvePID else {
            currentPage = .unknown
            pageDetectionStatus = "达芬奇未运行"
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastPageRefresh < 1.2 { return }
        if pageRefreshInFlight { return }
        lastPageRefresh = now
        pageRefreshInFlight = true
        pageDetector.refresh(pid: pid, queue: pageQueue) { [weak self] page in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pageRefreshInFlight = false
                self.currentPage = page
                if self.pageDetector.isAvailable {
                    self.pageDetectionStatus = "AX 已识别"
                    self.pageDetectionError = nil
                } else {
                    self.pageDetectionStatus = "AX 不可用（按区域保护）"
                    self.pageDetectionError = self.pageDetector.lastError
                }
                self.publish(force: true)
            }
        }
    }

    // MARK: - 诊断快照

    private func publishIfNeeded() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastSnapshotTime < 0.08 { return }
        publish(force: true)
    }

    private func publish(force: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastSnapshotTime < 0.08 { return }
        lastSnapshotTime = now

        let settings = settingsModel.settings
        var snap = DiagnosticsSnapshot()
        snap.enabled = settings.enabled
        snap.resolveRunning = tracker.isRunning
        snap.resolveFrontmost = tracker.isFrontmost
        snap.resolvePage = currentPage.displayName
        if let error = pageDetectionError, !pageDetector.isAvailable {
            snap.pageDetection = "\(pageDetectionStatus)：\(error)"
        } else {
            snap.pageDetection = pageDetectionStatus
        }
        snap.gestureState = pinch.state
        snap.direction = lastDirection
        snap.deltaLog = lastDeltaLog
        snap.speedPxPerSecond = lastSpeed * planner.basePixelsPerLog
        snap.fingerCount = lastFrameFingerCount
        snap.fingerDistance = lastFrameDistance
        snap.cumulativeLog = lastCumulativeLog
        snap.frontmostApp = tracker.frontmostApp?.localizedName ?? "—"
        let mouse = currentMouseLocation()
        snap.mouseLocationText = String(format: "%.0f, %.0f", mouse.x, mouse.y)
        snap.inRegion = lastEligibility.allowed
        snap.regionStatus = lastEligibility.reason
        snap.regionPageName = lastEligibility.page?.shortName ?? "—"
        snap.eventsSent = output.sentEventCount
        snap.pixelsSent = output.sentPixelTotal
        snap.lastEventPixels = lastSentPixels
        snap.pendingPixels = planner.pendingPixels
        snap.axTrusted = Permissions.accessibilityTrusted
        snap.postEventTrusted = Permissions.postEventTrusted
        snap.inputMonitoring = Permissions.inputMonitoringTrusted
        snap.outputMode = settings.outputMode.displayName + " · " + settings.scrollVariant.displayName
        snap.inputSource = settings.inputSource.displayName
        snap.mtRunning = mt.isRunning
        snap.mtDevices = mt.deviceDescription.isEmpty ? "—" : mt.deviceDescription
        snap.mtFrames = mt.frameCount
        snap.mtStride = mt.decodedStride.map { "\($0) 字节" } ?? "—"
        snap.systemMagnifyCount = magnifyEventCount
        snap.lastError = lastErrorText
        snap.velocityHistory = velocityHistory
        snap.gestureStartCount = gestureStartCount
        var pages: [String] = []
        if settings.editRegion != nil { pages.append("剪辑") }
        if settings.cutRegion != nil { pages.append("快编") }
        if settings.fairlightRegion != nil { pages.append("Fairlight") }
        snap.calibratedPages = pages
        snap.outputTestRunning = isTestingOutput
        snap.uptime = now
        diagnostics.snapshot = snap
    }

    // MARK: - 校准后刷新

    func setRegion(_ region: NormalizedRect?, page: CalibrationPage) {
        settingsModel.update { $0.setRegion(region, for: page) }
        tracker.refresh(force: true)
        lastEligibility = .denied("区域已更新", point: currentMouseLocation())
        publish(force: true)
    }

    /// 导出一份达芬奇 AX 树摘要，便于排查页面识别失败原因。
    func exportAXTree(completion: @escaping (URL?) -> Void) {
        guard AXIsProcessTrusted() else {
            lastErrorText = "辅助功能权限未授予，无法导出 AX 树"
            publish(force: true)
            completion(nil)
            return
        }
        guard let pid = tracker.resolvePID else {
            lastErrorText = "达芬奇未运行"
            publish(force: true)
            completion(nil)
            return
        }
        let detector = pageDetector
        let directory = settingsModel.store.fileURL.deletingLastPathComponent()
        pageQueue.async {
            let text = detector.dumpTree(pid: pid)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = directory.appendingPathComponent("ax-tree-\(formatter.string(from: Date())).txt")
            let ok = (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
            DispatchQueue.main.async {
                if ok {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    completion(url)
                } else {
                    completion(nil)
                }
            }
        }
    }
}
