import ApplicationServices
import Foundation
import ResolveTouchCore

/// 尝试通过 Accessibility 读取达芬奇当前的页面（剪辑 / 快编 / 调色 / Fairlight…）。
///
/// 达芬奇是 Qt 应用，AX 树是否暴露页面按钮取决于版本。识别失败时返回 nil，
/// 上层会退回“仅区域保护”，并在诊断界面明确显示“页面识别不可用”。
final class ResolvePageDetector {
    private struct Candidate {
        let element: AXUIElement
        let page: PageKind
    }

    enum PageKind: String {
        case media, cut, edit, fusion, color, fairlight, deliver, unknown

        var displayName: String {
            switch self {
            case .media: return "媒体"
            case .cut: return "快编"
            case .edit: return "剪辑"
            case .fusion: return "Fusion"
            case .color: return "调色"
            case .fairlight: return "Fairlight"
            case .deliver: return "交付"
            case .unknown: return "未知"
            }
        }

        var calibrationPage: CalibrationPage? {
            switch self {
            case .cut: return .cut
            case .edit: return .edit
            case .fairlight: return .fairlight
            default: return nil
            }
        }
    }

    private var cachedCandidates: [Candidate] = []
    private var cachedPID: pid_t = 0
    private var lastScanTime: TimeInterval = 0
    private var lastPage: PageKind = .unknown
    private(set) var lastError: String?
    private(set) var isAvailable = false

    var page: PageKind { lastPage }

    /// 扫描一次 AX 树；失败时返回 nil。扫描在后台队列执行，避免阻塞主线程。
    func refresh(pid: pid_t, queue: DispatchQueue, completion: @escaping (PageKind) -> Void) {
        guard AXIsProcessTrusted() else {
            isAvailable = false
            completion(.unknown)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if pid == cachedPID && !cachedCandidates.isEmpty && now - lastScanTime < 1.5 {
            // 快速路径：只刷新已缓存按钮的选中状态。
            let page = readSelected(candidates: cachedCandidates) ?? lastPage
            lastPage = page
            completion(page)
            return
        }
        lastScanTime = now
        cachedPID = pid

        queue.async { [weak self] in
            guard let self else { return }
            let result = self.scan(pid: pid)
            DispatchQueue.main.async {
                self.cachedCandidates = result.candidates
                self.isAvailable = result.available
                self.lastError = result.error
                let selected = self.readSelected(candidates: result.candidates) ?? result.fallbackPage ?? .unknown
                self.lastPage = selected
                completion(selected)
            }
        }
    }

    private func scan(pid: pid_t) -> (candidates: [Candidate], fallbackPage: PageKind?, available: Bool, error: String?) {
        let app = AXUIElementCreateApplication(pid)
        var windowsValue: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsValue)
        guard err == .success, let windows = windowsValue as? [AXUIElement] else {
            return ([], nil, false, "AXWindows 读取失败（\(err.rawValue)）")
        }

        var candidates: [Candidate] = []
        var visited = 0
        let maxNodes = 6000
        let maxDepth = 10

        func walk(_ element: AXUIElement, depth: Int) {
            if visited > maxNodes || depth > maxDepth { return }
            visited += 1

            let role = stringAttr(element, kAXRoleAttribute)
            let title = stringAttr(element, kAXTitleAttribute)
            let description = stringAttr(element, kAXDescriptionAttribute)
            let value = stringAttr(element, kAXValueAttribute)
            let identifier = stringAttr(element, kAXIdentifierAttribute)
            let combined = [title, description, value, identifier].joined(separator: " ")

            if let page = matchPage(combined), isButtonRole(role) {
                candidates.append(Candidate(element: element, page: page))
            }

            var childrenValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
               let children = childrenValue as? [AXUIElement] {
                for child in children {
                    walk(child, depth: depth + 1)
                }
            }
        }

        for window in windows {
            walk(window, depth: 0)
        }

        if candidates.isEmpty {
            return ([], nil, false, "AX 树中未找到页面按钮（已遍历 \(visited) 个节点）")
        }
        return (candidates, nil, true, nil)
    }

    private func readSelected(candidates: [Candidate]) -> PageKind? {
        for candidate in candidates {
            if selectedState(candidate.element) {
                return candidate.page
            }
        }
        return nil
    }

    private func selectedState(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedAttribute as CFString, &value) == .success, let n = value as? NSNumber {
            if n.boolValue { return true }
        }
        if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success {
            if let n = value as? NSNumber, n.intValue != 0 { return true }
            if let s = value as? String, s == "1" || s.lowercased() == "true" { return true }
        }
        if AXUIElementCopyAttributeValue(element, kAXFocusedAttribute as CFString, &value) == .success, let n = value as? NSNumber {
            if n.boolValue { return true }
        }
        return false
    }

    private func matchPage(_ text: String) -> PageKind? {
        let t = text.lowercased()
        if t.contains("fairlight") { return .fairlight }
        if t.contains("剪辑") || t.contains("edit") { return .edit }
        if t.contains("快编") || t.contains("cut") { return .cut }
        if t.contains("调色") || t.contains("color") { return .color }
        if t.contains("fusion") { return .fusion }
        if t.contains("交付") || t.contains("deliver") { return .deliver }
        if t.contains("媒体") || t.contains("media") { return .media }
        return nil
    }

    private func isButtonRole(_ role: String?) -> Bool {
        guard let role else { return false }
        return role == kAXRadioButtonRole as String
            || role == kAXButtonRole as String
            || role == kAXTabGroupRole as String
            || role == "AXTabButton"
            || role == "AXToggleButton"
    }

    private func stringAttr(_ element: AXUIElement, _ key: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return "" }
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return ""
    }

    /// 导出 AX 树摘要，供诊断/反馈使用。
    func dumpTree(pid: pid_t, maxDepth: Int = 12, maxNodes: Int = 8000) -> String {
        guard AXIsProcessTrusted() else { return "辅助功能权限未授予，无法读取 AX 树。" }
        let app = AXUIElementCreateApplication(pid)
        var out = "Resolve AX tree dump (pid \(pid))\n"
        var visited = 0

        func attrSummary(_ element: AXUIElement) -> String {
            let role = stringAttr(element, kAXRoleAttribute)
            let subrole = stringAttr(element, kAXSubroleAttribute)
            let title = stringAttr(element, kAXTitleAttribute)
            let desc = stringAttr(element, kAXDescriptionAttribute)
            let value = stringAttr(element, kAXValueAttribute)
            let ident = stringAttr(element, kAXIdentifierAttribute)
            var s = "role=\(role)"
            if !subrole.isEmpty { s += " subrole=\(subrole)" }
            if !title.isEmpty { s += " title=\(title)" }
            if !desc.isEmpty { s += " desc=\(desc)" }
            if !value.isEmpty { s += " value=\(value)" }
            if !ident.isEmpty { s += " id=\(ident)" }
            return s
        }

        func walk(_ element: AXUIElement, depth: Int) {
            if visited >= maxNodes || depth > maxDepth { return }
            visited += 1
            let indent = String(repeating: "  ", count: depth)
            out += "\(indent)\(attrSummary(element))\n"
            var childrenValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
               let children = childrenValue as? [AXUIElement] {
                for child in children { walk(child, depth: depth + 1) }
            }
        }

        var windowsValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let windows = windowsValue as? [AXUIElement] {
            for w in windows { walk(w, depth: 0) }
        } else {
            out += "(no windows)\n"
        }
        out += "nodes=\(visited)\n"
        return out
    }
}
