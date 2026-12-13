import AppKit
import ApplicationServices

/// 通过 Accessibility 把达芬奇主窗口取消最小化并置前。仅用于诊断/校准流程，
/// 不会修改达芬奇工程内容。
enum WindowRaiser {
    @discardableResult
    static func raise(pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement], !windows.isEmpty else { return false }
        var raised = false
        for window in windows {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            if AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue) == .success {
                raised = true
            }
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        return raised
    }
}
