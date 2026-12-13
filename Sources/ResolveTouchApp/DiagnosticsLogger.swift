import Foundation

/// 轻量本地诊断日志。仅在发生手势/输出/错误时写入，不记录文本输入或原始触点坐标。
final class DiagnosticsLogger {
    static let shared = DiagnosticsLogger()

    let fileURL: URL
    private let queue = DispatchQueue(label: "com.zachary.resolvetouch.log", qos: .utility)
    private let formatter: ISO8601DateFormatter

    private init() {
        let dir = SettingsStoreDirectory.defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("diagnostics.log")
        formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func log(_ message: String) {
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        queue.async { [fileURL] in
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                let size = (try? handle.seekToEnd()) ?? 0
                if size > 1_500_000 {
                    try? handle.truncate(atOffset: 0)
                }
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
}

enum SettingsStoreDirectory {
    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ResolveTouch", isDirectory: true)
    }
}
