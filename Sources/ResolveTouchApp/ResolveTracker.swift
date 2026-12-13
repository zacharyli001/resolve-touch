import AppKit
import CoreGraphics
import Foundation

struct WindowRecord {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    let title: String
    let layer: Int
    let alpha: Double
    let ownerName: String
}

/// 追踪达芬奇主窗口、前台状态、鼠标下方的最顶层窗口。
/// 只读取窗口元数据，不修改任何应用状态。
final class ResolveTracker {
    static let bundleIdentifier = "com.blackmagic-design.DaVinciResolve"

    private(set) var resolveApp: NSRunningApplication?
    private(set) var frontmostApp: NSRunningApplication?
    private(set) var mainWindow: WindowRecord?
    private(set) var orderedWindows: [WindowRecord] = []
    private(set) var lastRefreshTime: TimeInterval = 0
    private(set) var lastError: String?

    private let refreshInterval: TimeInterval = 0.15

    var isRunning: Bool { resolveApp != nil }
    var isFrontmost: Bool {
        guard let resolveApp, let frontmostApp else { return false }
        return frontmostApp.processIdentifier == resolveApp.processIdentifier
    }

    var resolvePID: pid_t? { resolveApp?.processIdentifier }

    func refresh(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastRefreshTime < refreshInterval { return }
        lastRefreshTime = now

        frontmostApp = NSWorkspace.shared.frontmostApplication
        resolveApp = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == ResolveTracker.bundleIdentifier
        }
        guard let app = resolveApp else {
            mainWindow = nil
            orderedWindows = []
            return
        }
        let pid = app.processIdentifier

        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            lastError = "无法读取窗口列表"
            return
        }

        var windows: [WindowRecord] = []
        windows.reserveCapacity(rawList.count)
        for raw in rawList {
            guard let windowPID = (raw[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { continue }
            let layer = (raw[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (raw[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            let boundsDict = raw[kCGWindowBounds as String] as? NSDictionary
            var frame = CGRect.zero
            if let boundsDict {
                CGRectMakeWithDictionaryRepresentation(boundsDict as CFDictionary, &frame)
            }
            let title = raw[kCGWindowName as String] as? String ?? ""
            let owner = raw[kCGWindowOwnerName as String] as? String ?? ""
            let number = (raw[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            windows.append(WindowRecord(id: number, pid: windowPID, frame: frame, title: title,
                                        layer: layer, alpha: alpha, ownerName: owner))
        }
        orderedWindows = windows

        // 主窗口选择（多显示器关键）：
        // 1. 优先“鼠标所在、且窗口标题非空”的窗口（真正的项目主窗口）
        // 2. 否则选标题非空窗口中面积最大的
        // 3. 只有在没有标题窗口时才退回面积最大
        // 这样不会把第二显示器上的全屏/辅助窗口误当成时间线窗口。
        let candidates = windows.filter {
            $0.pid == pid && $0.layer == 0 && $0.alpha > 0.01 && $0.frame.width > 300 && $0.frame.height > 200
        }
        let titled = candidates.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let mouse = CGEvent(source: nil)?.location
        // 鼠标所在的窗口优先，无论标题是否为空：第二显示器上的达芬奇项目窗口
        // 可能没有标题，但仍然是用户正在操作的时间线窗口。
        let underMouse = mouse.flatMap { point in candidates.first(where: { $0.frame.contains(point) }) }
        let primary = underMouse
            ?? titled.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            ?? candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        mainWindow = primary
        if mainWindow == nil {
            lastError = "未找到达芬奇主窗口"
        } else {
            lastError = nil
        }
    }

    /// 系统界面窗口：Dock、菜单栏、状态栏、控制中心等。
    /// macOS 27 的 Dock 会报告一个覆盖整块屏幕的 layer 20 窗口；如果不排除，
    /// 会把时间线上的每个点都误判为“被其他窗口遮挡”，导致手势永远被门控。
    private func isSystemChrome(_ window: WindowRecord) -> Bool {
        if window.layer == 20 || window.layer == 24 || window.layer == 25 { return true }
        let owner = window.ownerName.lowercased()
        if owner == "window server" || owner.contains("dock") || owner.contains("程序坞") { return true }
        if owner.contains("control center") || owner.contains("控制中心") { return true }
        if owner.contains("notification center") || owner.contains("通知中心") { return true }
        return false
    }

    /// 鼠标所在位置最顶层的可见应用窗口（用于避免在弹窗、菜单、浮动面板上触发）。
    func topmostWindow(at point: CGPoint) -> WindowRecord? {
        for window in orderedWindows {
            guard window.alpha > 0.01 else { continue }
            guard window.frame.width > 1, window.frame.height > 1 else { continue }
            guard !isSystemChrome(window) else { continue }
            if window.frame.contains(point) {
                return window
            }
        }
        return nil
    }

    /// 当前点是否位于达芬奇主窗口内，且没有被其他窗口遮挡。
    func isPointOnResolveMainWindow(_ point: CGPoint) -> Bool {
        guard let main = mainWindow else { return false }
        guard main.frame.contains(point) else { return false }
        guard let top = topmostWindow(at: point) else { return false }
        return top.pid == main.pid && top.id == main.id
    }

    func isPointInsideAnyResolveWindow(_ point: CGPoint) -> Bool {
        guard let pid = resolvePID else { return false }
        if let top = topmostWindow(at: point) {
            return top.pid == pid
        }
        return false
    }
}
