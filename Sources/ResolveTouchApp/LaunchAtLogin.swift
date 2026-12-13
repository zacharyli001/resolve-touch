import Foundation
import ServiceManagement

enum LaunchAtLogin {
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        status == .enabled
    }

    static var statusText: String {
        switch status {
        case .enabled: return "已启用"
        case .notRegistered: return "未启用"
        case .requiresApproval: return "等待系统批准"
        case .notFound: return "未找到应用"
        @unknown default: return "未知"
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) throws -> Bool {
        if enabled {
            if status == .enabled { return true }
            try SMAppService.mainApp.register()
        } else {
            if status == .notRegistered { return true }
            try SMAppService.mainApp.unregister()
        }
        return true
    }
}
