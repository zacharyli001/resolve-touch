import AppKit
import SwiftUI
import ResolveTouchCore

struct DiagnosticsActionHandlers {
    var calibrate: () -> Void
    var exportAXTree: () -> Void
    var openSettings: () -> Void
    var openAccessibility: () -> Void
}

@MainActor
final class DiagnosticsWindowController {
    private let controller: GestureController
    private let settingsModel: SettingsModel
    private let handlers: DiagnosticsActionHandlers
    private var window: NSWindow?

    init(controller: GestureController, settingsModel: SettingsModel, handlers: DiagnosticsActionHandlers) {
        self.controller = controller
        self.settingsModel = settingsModel
        self.handlers = handlers
    }

    func show() {
        if window == nil {
            let root = DiagnosticsView(model: controller.diagnostics,
                                       settingsModel: settingsModel,
                                       controller: controller,
                                       handlers: handlers)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.title = "Resolve Touch 手势测试与诊断"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 900, height: 720))
            w.minSize = NSSize(width: 780, height: 620)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

private struct Card<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct InfoRow: View {
    let label: String
    let value: String
    var color: Color = .primary
    var mono: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.12)))
    }
}

struct DiagnosticsView: View {
    @ObservedObject var model: DiagnosticsModel
    @ObservedObject var settingsModel: SettingsModel
    let controller: GestureController
    let handlers: DiagnosticsActionHandlers

    private var snap: DiagnosticsSnapshot { model.snapshot }

    private var gestureColor: Color {
        switch snap.gestureState {
        case .idle: return .secondary
        case .tracking: return .orange
        case .active: return snap.direction == .zoomOut ? Color.blue : Color.green
        }
    }

    private var gestureText: String {
        switch snap.gestureState {
        case .idle: return "等待双指手势"
        case .tracking: return "双指已捕获 · 等待超过阈值"
        case .active:
            if snap.direction == .zoomIn { return "连续放大中" }
            if snap.direction == .zoomOut { return "连续缩小中" }
            return "捏合中"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !snap.postEventTrusted { permissionBanner }
                if snap.enabled == false { pausedBanner }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                          alignment: .leading, spacing: 16) {
                    gestureCard
                    targetCard
                    outputCard
                    permissionsCard
                }

                sparklineCard
                actionsCard
                footer
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 780, minHeight: 620)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    Text("Resolve Touch")
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                }
                Text("实时手势诊断 · 用于定位“识别成功但达芬奇没反应”的问题")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                StatusPill(text: snap.enabled ? "已启用" : "已暂停",
                           color: snap.enabled ? .green : .secondary)
                Text(settingsModel.settings.outputMode.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("缺少“系统与 App 保护覆盖”权限")
                    .font(.system(size: 13, weight: .semibold))
                Text("macOS 27.3 起，向达芬奇发送缩放事件需要此权限；手势本身可以被识别。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("打开系统设置") { handlers.openAccessibility() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
    }

    private var pausedBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
            Text("Resolve Touch 当前处于暂停状态，不会识别或发送缩放。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.10)))
    }

    private var gestureCard: some View {
        Card(title: "实时手势", icon: "hand.point.up.left") {
            HStack(spacing: 8) {
                StatusPill(text: gestureText, color: gestureColor)
                Spacer()
                if let direction = snap.direction, snap.gestureState == .active {
                    Image(systemName: direction == .zoomIn ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(gestureColor)
                }
            }
            Divider().opacity(0.4)
            InfoRow(label: "活动触点", value: "\(snap.fingerCount) 指")
            InfoRow(label: "双指距离", value: snap.fingerDistance > 0 ? String(format: "%.3f", snap.fingerDistance) : "—")
            InfoRow(label: "本帧增量", value: String(format: "%+.5f log", snap.deltaLog))
            InfoRow(label: "缩放速度", value: String(format: "%+.0f px/s", snap.speedPxPerSecond))
            InfoRow(label: "累计变化", value: String(format: "%+.4f", snap.cumulativeLog))
            InfoRow(label: "手势次数", value: "\(snap.gestureStartCount)")
            InfoRow(label: "原始触控帧", value: "\(snap.mtFrames)")
            InfoRow(label: "触点步长", value: snap.mtStride)
            InfoRow(label: "系统捏合事件", value: "\(snap.systemMagnifyCount)", color: .secondary)
        }
    }

    private var targetCard: some View {
        Card(title: "目标与区域", icon: "viewfinder") {
            InfoRow(label: "前台应用", value: snap.frontmostApp, mono: false)
            InfoRow(label: "达芬奇", value: snap.resolveRunning ? (snap.resolveFrontmost ? "运行中 · 前台" : "运行中 · 后台") : "未运行",
                    color: snap.resolveFrontmost ? .green : .secondary)
            InfoRow(label: "当前页面", value: snap.resolvePage, mono: false)
            InfoRow(label: "页面识别", value: snap.pageDetection, color: .secondary, mono: false)
            InfoRow(label: "鼠标位置", value: snap.mouseLocationText)
            InfoRow(label: "区域判定", value: snap.inRegion ? "有效 · \(snap.regionPageName)" : snap.regionStatus,
                    color: snap.inRegion ? .green : .orange, mono: false)
            InfoRow(label: "已校准", value: snap.calibratedPages.isEmpty ? "无" : snap.calibratedPages.joined(separator: "、"), mono: false)
            InfoRow(label: "剪辑区域", value: settingsModel.settings.isPageEnabled(.edit) ? "已启用" : "未启用", color: .secondary, mono: false)
        }
    }

    private var outputCard: some View {
        Card(title: "缩放输出", icon: "arrow.up.arrow.down") {
            InfoRow(label: "实现方式", value: snap.outputMode, mono: false)
            InfoRow(label: "已发送事件", value: "\(snap.eventsSent)")
            InfoRow(label: "已发送像素", value: "\(snap.pixelsSent)")
            InfoRow(label: "最近一次", value: snap.lastEventPixels == 0 ? "—" : "\(snap.lastEventPixels > 0 ? "+" : "")\(snap.lastEventPixels) px")
            InfoRow(label: "待发送", value: String(format: "%.2f px", snap.pendingPixels))
            InfoRow(label: "测试输出", value: snap.outputTestRunning ? "进行中…" : "空闲", color: snap.outputTestRunning ? .orange : .secondary, mono: false)
            InfoRow(label: "注入权限", value: snap.postEventTrusted ? "已授权" : "未授权", color: snap.postEventTrusted ? .green : .red, mono: false)
            InfoRow(label: "输入来源", value: snap.inputSource, color: .secondary, mono: false)
        }
    }

    private var permissionsCard: some View {
        Card(title: "权限与技术方案", icon: "lock.shield") {
            permissionRow(title: "系统与 App 保护覆盖（发送缩放）", granted: snap.postEventTrusted, required: true)
            permissionRow(title: "辅助功能（读取页面）", granted: snap.axTrusted, required: false)
            permissionRow(title: "输入监控", granted: snap.inputMonitoring, required: false)
            Divider().opacity(0.4)
            InfoRow(label: "输入", value: snap.mtRunning ? "MultitouchSupport（只读）" : "触控板未连接", mono: false)
            InfoRow(label: "触控设备", value: snap.mtDevices, mono: false)
            InfoRow(label: "输出", value: "CGEvent · Option + 滚轮", mono: false)
            Text("原始触控读取不需要额外权限；输入监控仅“系统捏合事件”实验模式可能需要。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func permissionRow(title: String, granted: Bool, required: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle.fill" : (required ? "xmark.circle.fill" : "minus.circle"))
                .foregroundStyle(granted ? .green : (required ? .red : .secondary))
                .font(.system(size: 12))
            Text(title).font(.system(size: 12))
            Spacer()
            Text(granted ? "已授予" : (required ? "需要授权" : "按需"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if !granted && required {
                Button("授权") { handlers.openAccessibility() }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
            }
        }
    }

    private var sparklineCard: some View {
        Card(title: "手势速度曲线（最近 120 帧）", icon: "chart.xyaxis.line") {
            Canvas { context, size in
                let values = snap.velocityHistory
                var zero = Path()
                zero.move(to: CGPoint(x: 0, y: size.height / 2))
                zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(zero, with: .color(.secondary.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                guard values.count > 1 else { return }
                let maxAbs = max(0.008, values.map { abs($0) }.max() ?? 0.008)
                var path = Path()
                for (index, value) in values.enumerated() {
                    let x = size.width * CGFloat(index) / CGFloat(max(1, values.count - 1))
                    let y = size.height / 2 - CGFloat(value / maxAbs) * (size.height / 2 - 6)
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            }
            .frame(height: 76)
            .padding(.top, 2)
            Text("正值 = 双指张开（放大），负值 = 捏合（缩小）。曲线应随手指移动连续变化，停止移动后立即归零。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var actionsCard: some View {
        Card(title: "诊断操作", icon: "wrench.and.screwdriver") {
            HStack(spacing: 10) {
                Button("重新校准剪辑时间线") { handlers.calibrate() }
                    .buttonStyle(.borderedProminent)
                Button("发送测试放大") { controller.runOutputTest(increase: true) }
                    .buttonStyle(.bordered)
                Button("发送测试缩小") { controller.runOutputTest(increase: false) }
                    .buttonStyle(.bordered)
                Button("导出 AX 树") { handlers.exportAXTree() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("完整设置") { handlers.openSettings() }
                    .buttonStyle(.bordered)
            }
            Text("测试输出会先激活达芬奇，然后在已校准时间线区域的中心发送 30 次 Option+滚轮（约 120px）。请先完成区域校准。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if snap.lastError != "—" && !snap.lastError.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(snap.lastError)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("检测顺序：双指触控点数 → 手势增量 → 区域判定 → 输出事件 → 达芬奇响应。")
            Text("所有数据仅保存在本机。应用不联网、不记录输入文本、不修改达芬奇工程。")
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
        .padding(.top, 2)
    }
}
