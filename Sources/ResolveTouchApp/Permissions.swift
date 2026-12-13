import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 系统权限检查与引导。应用只需要“辅助功能”权限即可发送模拟滚轮事件；
/// 读取原始触控数据不需要额外权限。
enum Permissions {
    static var accessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// macOS 27.3 起，跨应用发送模拟事件由“系统与 App 保护覆盖”控制。
    /// CGPreflightPostEventAccess 是系统提供的、与发送事件能力对应的检查。
    static var postEventTrusted: Bool {
        CGPreflightPostEventAccess()
    }

    @discardableResult
    static func requestControlAccess() -> Bool {
        let granted = CGRequestPostEventAccess()
        if !granted {
            openControlSettings()
        }
        return granted
    }

    static func openControlSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static var inputMonitoringTrusted: Bool {
        CGPreflightListenEventAccess()
    }

    static var screenCaptureTrusted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openInputMonitoringSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    static func openScreenRecordingSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private static func open(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
