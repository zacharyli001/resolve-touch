import AppKit
import SwiftUI
import ResolveTouchCore

struct SettingsActionHandlers {
    var calibrate: (CalibrationPage) -> Void
    var openAccessibility: () -> Void
    var resetDefaults: () -> Void
}

@MainActor
final class SettingsWindowController {
    private let controller: GestureController
    private let settingsModel: SettingsModel
    private let handlers: SettingsActionHandlers
    private var window: NSWindow?

    init(controller: GestureController, settingsModel: SettingsModel, handlers: SettingsActionHandlers) {
        self.controller = controller
        self.settingsModel = settingsModel
        self.handlers = handlers
    }

    func show() {
        if window == nil {
            let root = SettingsView(settingsModel: settingsModel, controller: controller, handlers: handlers)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.title = "Resolve Touch 设置"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 640, height: 740))
            w.minSize = NSSize(width: 600, height: 560)
            w.isReleasedWhenClosed = false
            w.hidesOnDeactivate = true
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

struct KeyRecorderView: NSViewRepresentable {
    @Binding var combo: KeyCombo

    func makeNSView(context: Context) -> KeyRecorderNSView {
        let view = KeyRecorderNSView()
        view.combo = combo
        view.onChange = { newValue in combo = newValue }
        return view
    }

    func updateNSView(_ nsView: KeyRecorderNSView, context: Context) {
        nsView.combo = combo
    }
}

final class KeyRecorderNSView: NSView {
    var combo = KeyCombo(keyCode: 0x18) {
        didSet { needsDisplay = true }
    }
    var onChange: ((KeyCombo) -> Void)?
    private var recording = false {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 26) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.10) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()

        let text = recording ? "请按下快捷键…" : combo.displayString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: recording ? NSColor.controlAccentColor : NSColor.labelColor
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recording = true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        if event.keyCode == 53 { recording = false; return }
        let flags = event.modifierFlags
        let value = KeyCombo(keyCode: event.keyCode,
                             command: flags.contains(.command),
                             option: flags.contains(.option),
                             control: flags.contains(.control),
                             shift: flags.contains(.shift))
        combo = value
        onChange?(value)
        recording = false
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        return true
    }
}

struct SettingsView: View {
    @ObservedObject var settingsModel: SettingsModel
    let controller: GestureController
    let handlers: SettingsActionHandlers

    private var settings: AppSettings { settingsModel.settings }

    private func bind<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { settingsModel.settings[keyPath: keyPath] },
                set: { value in settingsModel.update { $0[keyPath: keyPath] = value } })
    }

    var body: some View {
        Form {
            Section("常规") {
                Toggle("启用 Resolve Touch", isOn: bind(\.enabled))
                Toggle("启动时显示手势测试页面", isOn: bind(\.showDiagnosticsOnLaunch))
                HStack {
                    Text("开机自动启动")
                    Spacer()
                    Text(LaunchAtLogin.statusText).foregroundStyle(.secondary)
                }
            }

            Section("手势") {
                HStack {
                    Text("缩放灵敏度")
                    Slider(value: bind(\.sensitivity), in: 0.2...3.0)
                    Text(String(format: "%.2f×", settings.sensitivity))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
                HStack {
                    Text("缩放平滑度")
                    Slider(value: bind(\.smoothing), in: 0.0...0.95)
                    Text(String(format: "%.0f%%", settings.smoothing * 100))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
                Toggle("反转缩放方向", isOn: bind(\.invert))

                Picker("输入来源", selection: bind(\.inputSource)) {
                    ForEach(InputSource.allCases, id: \.self) { source in
                        Text(source.displayName).tag(source)
                    }
                }
                Text("推荐“原始触控数据”：它直接读取触控板触点，连续、低延迟，并且不会屏蔽系统原生捏合。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("输出") {
                Picker("缩放实现方式", selection: bind(\.outputMode)) {
                    ForEach(OutputMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("滚轮注入变体（诊断用）", selection: bind(\.scrollVariant)) {
                    ForEach(ScrollVariant.allCases, id: \.self) { variant in
                        Text(variant.displayName).tag(variant)
                    }
                }
                Text("不同 macOS/达芬奇版本对合成滚轮事件的接受方式不同。若默认方案无效，可在此切换变体。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("基础增益")
                    Slider(value: bind(\.basePixelsPerLog), in: 40...900)
                    Text(String(format: "%.0f px", settings.basePixelsPerLog))
                        .monospacedDigit()
                        .frame(width: 64, alignment: .trailing)
                }
                HStack {
                    Text("最大事件频率")
                    Slider(value: bind(\.maxEventsPerSecond), in: 30...120)
                    Text(String(format: "%.0f Hz", settings.maxEventsPerSecond))
                        .monospacedDigit()
                        .frame(width: 64, alignment: .trailing)
                }
                Text("Option+滚轮 是达芬奇编辑页面自带的时间线缩放方式（官方手册第 853 页），不依赖键盘预设，也不会产生按键积压。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("页面与区域") {
                Toggle("页面保护（仅在时间线页面生效）", isOn: bind(\.pageGuard))
                Toggle("严格页面校验（无法识别页面时不缩放）", isOn: bind(\.strictPageGuard))
                ForEach(CalibrationPage.allCases, id: \.self) { page in
                    HStack {
                        Toggle(page.displayName, isOn: Binding(
                            get: { settingsModel.settings.isPageEnabled(page) },
                            set: { enabled in
                                settingsModel.update { s in
                                    switch page {
                                    case .edit: s.editEnabled = enabled
                                    case .cut: s.cutEnabled = enabled
                                    case .fairlight: s.fairlightEnabled = enabled
                                    }
                                }
                            }
                        ))
                        Spacer()
                        Text(settingsModel.settings.hasCalibratedRegion(for: page) ? "已校准" : "未校准")
                            .font(.caption)
                            .foregroundStyle(settingsModel.settings.hasCalibratedRegion(for: page) ? .green : .secondary)
                        Button("校准…") { handlers.calibrate(page) }
                            .controlSize(.small)
                    }
                }
                Text("达芬奇是 Qt 自绘界面。若辅助功能无法读出页面标签，应用会退回“仅区域保护”，此时请只框选时间线区域，并在切换页面前暂停工具。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("方案 B：动态快捷键（实验）") {
                HStack {
                    Text("放大")
                    Spacer()
                    KeyRecorderView(combo: bind(\.zoomInKey))
                        .frame(width: 120, height: 26)
                }
                HStack {
                    Text("缩小")
                    Spacer()
                    KeyRecorderView(combo: bind(\.zoomOutKey))
                        .frame(width: 120, height: 26)
                }
                HStack {
                    Button("使用 Resolve 默认 ⌘= / ⌘-") {
                        settingsModel.update {
                            $0.zoomInKey = KeyCombo(keyCode: 0x18, command: true)
                            $0.zoomOutKey = KeyCombo(keyCode: 0x1B, command: true)
                        }
                    }
                    Button("使用 Premiere 默认 = / -") {
                        settingsModel.update {
                            $0.zoomInKey = KeyCombo(keyCode: 0x18)
                            $0.zoomOutKey = KeyCombo(keyCode: 0x1B)
                        }
                    }
                }
                .controlSize(.small)
                Text("点击按键框后按下你在达芬奇中实际使用的放大/缩小快捷键。方案 B 属于离散按键输出，平滑度不如方案 A，且频繁缩放时可能产生按键队列；仅在方案 A 不可用时使用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("权限与维护") {
                HStack {
                    Text("系统与 App 保护覆盖（发送缩放）")
                    Spacer()
                    Text(Permissions.postEventTrusted ? "已授予" : "未授予")
                        .foregroundStyle(Permissions.postEventTrusted ? .green : .red)
                    Button("打开系统设置") { handlers.openAccessibility() }
                        .controlSize(.small)
                }
                HStack {
                    Text("辅助功能（读取达芬奇页面，可选）")
                    Spacer()
                    Text(Permissions.accessibilityTrusted ? "已授予" : "未授予")
                        .foregroundStyle(Permissions.accessibilityTrusted ? .green : .secondary)
                }
                HStack {
                    Text("原始触控读取")
                    Spacer()
                    Text("无需系统权限").foregroundStyle(.secondary)
                }
                HStack {
                    Button("恢复默认设置") { handlers.resetDefaults() }
                    Spacer()
                    Button("打开发达芬奇") {
                        controller.tracker.resolveApp?.activate(options: [])
                    }
                    .controlSize(.small)
                }
                Text("设置保存在 ~/Library/Application Support/ResolveTouch/settings.json，卸载时可直接删除该目录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 600, minHeight: 560)
    }
}
