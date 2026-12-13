import Foundation

public enum OutputMode: String, Codable, CaseIterable, Sendable {
    case optionScroll
    case keyZoom
    case diagnosticsOnly

    public var displayName: String {
        switch self {
        case .optionScroll: return "Option + 滚轮（推荐）"
        case .keyZoom: return "动态快捷键"
        case .diagnosticsOnly: return "仅诊断（不输出）"
        }
    }
}

public enum ScrollVariant: String, Codable, CaseIterable, Sendable {
    case pixelHID
    case lineHID
    case lineSession
    case lineHIDHardware
    case lineOptionKey
    case pixelOptionKey
    case lineSessionHardware
    case linePID
    case pixelPID
    case keyCommandEqual

    public var displayName: String {
        switch self {
        case .pixelHID: return "像素滚轮 · HID（当前默认）"
        case .lineHID: return "行滚轮 · HID"
        case .lineSession: return "行滚轮 · Session"
        case .lineHIDHardware: return "行滚轮 · HID 硬件源"
        case .lineOptionKey: return "行滚轮 · 合成按住 Option"
        case .pixelOptionKey: return "像素滚轮 · 合成按住 Option"
        case .lineSessionHardware: return "行滚轮 · Session 硬件源"
        case .linePID: return "行滚轮 · 直接发给达芬奇进程"
        case .pixelPID: return "像素滚轮 · 直接发给达芬奇进程"
        case .keyCommandEqual: return "⌘= / ⌘- 快捷键"
        }
    }

    public var isLine: Bool {
        self == .lineHID || self == .lineSession || self == .lineHIDHardware || self == .lineOptionKey || self == .lineSessionHardware || self == .linePID
    }
}

public enum InputSource: String, Codable, CaseIterable, Sendable {
    case rawTouch
    case systemGesture

    public var displayName: String {
        switch self {
        case .rawTouch: return "原始触控数据"
        case .systemGesture: return "系统捏合事件（实验）"
        }
    }
}

public struct KeyCombo: Codable, Equatable, Sendable {
    public var keyCode: UInt16
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    public init(keyCode: UInt16, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    public var displayString: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        s += KeyCombo.name(for: keyCode)
        return s
    }

    public static func name(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0x00: return "A"
        case 0x01: return "S"
        case 0x02: return "D"
        case 0x03: return "F"
        case 0x04: return "H"
        case 0x05: return "G"
        case 0x06: return "Z"
        case 0x07: return "X"
        case 0x08: return "C"
        case 0x09: return "V"
        case 0x0B: return "B"
        case 0x0C: return "Q"
        case 0x0D: return "W"
        case 0x0E: return "E"
        case 0x0F: return "R"
        case 0x10: return "Y"
        case 0x11: return "T"
        case 0x12: return "1"
        case 0x13: return "2"
        case 0x14: return "3"
        case 0x15: return "4"
        case 0x16: return "6"
        case 0x17: return "5"
        case 0x18: return "="
        case 0x19: return "9"
        case 0x1A: return "7"
        case 0x1B: return "-"
        case 0x1C: return "8"
        case 0x1D: return "0"
        case 0x1E: return "]"
        case 0x1F: return "O"
        case 0x20: return "U"
        case 0x21: return "["
        case 0x22: return "I"
        case 0x23: return "P"
        case 0x24: return "Return"
        case 0x25: return "L"
        case 0x26: return "J"
        case 0x27: return "'"
        case 0x28: return "K"
        case 0x29: return ";"
        case 0x2A: return "\\"
        case 0x2B: return ","
        case 0x2C: return "/"
        case 0x2D: return "N"
        case 0x2E: return "M"
        case 0x2F: return "."
        case 0x30: return "Tab"
        case 0x31: return "Space"
        case 0x32: return "`"
        case 0x33: return "Delete"
        case 0x35: return "Esc"
        case 0x7B: return "←"
        case 0x7C: return "→"
        case 0x7D: return "↓"
        case 0x7E: return "↑"
        default: return "键码 \(keyCode)"
        }
    }
}

public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum CalibrationPage: String, Codable, CaseIterable, Sendable {
    case edit
    case cut
    case fairlight

    public var displayName: String {
        switch self {
        case .edit: return "剪辑页面 Edit"
        case .cut: return "快编页面 Cut"
        case .fairlight: return "Fairlight 音频时间线"
        }
    }

    public var shortName: String {
        switch self {
        case .edit: return "剪辑"
        case .cut: return "快编"
        case .fairlight: return "Fairlight"
        }
    }

    /// Names returned by DaVinci Resolve's GetCurrentPage().
    public var resolvePageID: String {
        switch self {
        case .edit: return "edit"
        case .cut: return "cut"
        case .fairlight: return "fairlight"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var sensitivity: Double = 0.6
    public var smoothing: Double = 0.5
    public var invert: Bool = false
    public var outputMode: OutputMode = .optionScroll
    public var scrollVariant: ScrollVariant = .pixelOptionKey
    public var inputSource: InputSource = .rawTouch
    public var pageGuard: Bool = true
    public var strictPageGuard: Bool = false

    public var editEnabled: Bool = true
    public var cutEnabled: Bool = false
    public var fairlightEnabled: Bool = false

    /// Regions are stored relative to the DaVinci Resolve main window (top-left origin, 0...1).
    public var editRegion: NormalizedRect?
    public var cutRegion: NormalizedRect?
    public var fairlightRegion: NormalizedRect?

    public var basePixelsPerLog: Double = 120.0
    public var maxEventsPerSecond: Double = 90.0
    public var idleTimeout: Double = 0.18
    public var startThreshold: Double = 0.012
    public var showDiagnosticsOnLaunch: Bool = false

    // Premiere Pro 的时间线缩放默认是 = / -（不带修饰键）。
    // Resolve 默认是 ⌘= / ⌘-，可在设置窗口切换。
    public var zoomInKey: KeyCombo = KeyCombo(keyCode: 0x18) // =
    public var zoomOutKey: KeyCombo = KeyCombo(keyCode: 0x1B) // -

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enabled, sensitivity, smoothing, invert, outputMode, scrollVariant, inputSource, pageGuard, strictPageGuard
        case editEnabled, cutEnabled, fairlightEnabled
        case editRegion, cutRegion, fairlightRegion
        case basePixelsPerLog, maxEventsPerSecond, idleTimeout, startThreshold, showDiagnosticsOnLaunch
        case zoomInKey, zoomOutKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        sensitivity = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? d.sensitivity
        smoothing = try c.decodeIfPresent(Double.self, forKey: .smoothing) ?? d.smoothing
        invert = try c.decodeIfPresent(Bool.self, forKey: .invert) ?? d.invert
        outputMode = try c.decodeIfPresent(OutputMode.self, forKey: .outputMode) ?? d.outputMode
        scrollVariant = try c.decodeIfPresent(ScrollVariant.self, forKey: .scrollVariant) ?? d.scrollVariant
        inputSource = try c.decodeIfPresent(InputSource.self, forKey: .inputSource) ?? d.inputSource
        pageGuard = try c.decodeIfPresent(Bool.self, forKey: .pageGuard) ?? d.pageGuard
        strictPageGuard = try c.decodeIfPresent(Bool.self, forKey: .strictPageGuard) ?? d.strictPageGuard
        editEnabled = try c.decodeIfPresent(Bool.self, forKey: .editEnabled) ?? d.editEnabled
        cutEnabled = try c.decodeIfPresent(Bool.self, forKey: .cutEnabled) ?? d.cutEnabled
        fairlightEnabled = try c.decodeIfPresent(Bool.self, forKey: .fairlightEnabled) ?? d.fairlightEnabled
        editRegion = try c.decodeIfPresent(NormalizedRect.self, forKey: .editRegion)
        cutRegion = try c.decodeIfPresent(NormalizedRect.self, forKey: .cutRegion)
        fairlightRegion = try c.decodeIfPresent(NormalizedRect.self, forKey: .fairlightRegion)
        basePixelsPerLog = try c.decodeIfPresent(Double.self, forKey: .basePixelsPerLog) ?? d.basePixelsPerLog
        maxEventsPerSecond = try c.decodeIfPresent(Double.self, forKey: .maxEventsPerSecond) ?? d.maxEventsPerSecond
        idleTimeout = try c.decodeIfPresent(Double.self, forKey: .idleTimeout) ?? d.idleTimeout
        startThreshold = try c.decodeIfPresent(Double.self, forKey: .startThreshold) ?? d.startThreshold
        showDiagnosticsOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .showDiagnosticsOnLaunch) ?? d.showDiagnosticsOnLaunch
        zoomInKey = try c.decodeIfPresent(KeyCombo.self, forKey: .zoomInKey) ?? d.zoomInKey
        zoomOutKey = try c.decodeIfPresent(KeyCombo.self, forKey: .zoomOutKey) ?? d.zoomOutKey
    }

    // Clamp all values into safe ranges. Applied after loading and before saving.
    public mutating func sanitize() {
        sensitivity = min(max(sensitivity, 0.2), 3.0)
        smoothing = min(max(smoothing, 0.0), 0.95)
        basePixelsPerLog = min(max(basePixelsPerLog, 40), 900)
        maxEventsPerSecond = min(max(maxEventsPerSecond, 30), 120)
        idleTimeout = min(max(idleTimeout, 0.10), 0.40)
        startThreshold = min(max(startThreshold, 0.005), 0.08)
        if editRegion != nil { editRegion = AppSettings.sanitizeRegion(editRegion!) }
        if cutRegion != nil { cutRegion = AppSettings.sanitizeRegion(cutRegion!) }
        if fairlightRegion != nil { fairlightRegion = AppSettings.sanitizeRegion(fairlightRegion!) }
    }

    static func sanitizeRegion(_ r: NormalizedRect) -> NormalizedRect {
        var r = r
        r.x = min(max(r.x, 0), 1)
        r.y = min(max(r.y, 0), 1)
        r.width = min(max(r.width, 0.02), 1 - r.x)
        r.height = min(max(r.height, 0.02), 1 - r.y)
        return r
    }

    public func region(for page: CalibrationPage) -> NormalizedRect? {
        switch page {
        case .edit: return editRegion
        case .cut: return cutRegion
        case .fairlight: return fairlightRegion
        }
    }

    public mutating func setRegion(_ region: NormalizedRect?, for page: CalibrationPage) {
        switch page {
        case .edit: editRegion = region
        case .cut: cutRegion = region
        case .fairlight: fairlightRegion = region
        }
    }

    public func isPageEnabled(_ page: CalibrationPage) -> Bool {
        switch page {
        case .edit: return editEnabled
        case .cut: return cutEnabled
        case .fairlight: return fairlightEnabled
        }
    }

    public func hasCalibratedRegion(for page: CalibrationPage) -> Bool {
        region(for: page) != nil
    }
}

public enum SettingsStoreError: Error, CustomStringConvertible {
    case cannotCreateDirectory(String)
    case encodeFailed(String)

    public var description: String {
        switch self {
        case .cannotCreateDirectory(let p): return "无法创建设置目录：\(p)"
        case .encodeFailed(let m): return "无法保存设置：\(m)"
        }
    }
}

public final class SettingsStore {
    public let fileURL: URL
    private let queue = DispatchQueue(label: "com.zachary.resolvetouch.settings")

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("settings.json")
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ResolveTouch", isDirectory: true)
    }

    public func load() -> AppSettings {
        var settings: AppSettings
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        settings.sanitize()
        return settings
    }

    public func save(_ settings: AppSettings) throws {
        var value = settings
        value.sanitize()
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw SettingsStoreError.cannotCreateDirectory(dir.path)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else {
            throw SettingsStoreError.encodeFailed("JSON 编码失败")
        }
        try data.write(to: fileURL, options: .atomic)
    }
}
