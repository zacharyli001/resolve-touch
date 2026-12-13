import AppKit
import ResolveTouchCore

/// 手动框选时间线区域的全屏覆盖层。
/// 选择结果使用 CG 全局坐标（左上角原点），由上层转换为相对达芬奇窗口的归一化区域。
final class KeyableOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class CalibrationController {
    private var windows: [NSWindow] = []
    private var views: [CalibrationView] = []
    private var completion: ((CGRect?) -> Void)?
    private var previousApp: NSRunningApplication?
    private var targetScreen: NSScreen?

    var isActive: Bool { !windows.isEmpty }

    func begin(initialRect: CGRect?, on screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        guard !isActive else { return }
        self.completion = completion
        self.targetScreen = screen
        self.previousApp = NSWorkspace.shared.frontmostApplication

        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let initialLocal: CGRect? = initialRect.map { cgRect in
            // CG 全局（左上角）→ Cocoa 全局（左下角）
            let cocoaY = mainHeight - cgRect.maxY
            let cocoa = CGRect(x: cgRect.minX, y: cocoaY, width: cgRect.width, height: cgRect.height)
            let origin = screen.frame.origin
            return cocoa.offsetBy(dx: -origin.x, dy: -origin.y)
        }

        for s in NSScreen.screens {
            let window = KeyableOverlayWindow(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: s)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = (s != screen)

            let view = CalibrationView(frame: NSRect(origin: .zero, size: s.frame.size))
            view.initialSelection = (s == screen) ? initialLocal : nil
            view.onConfirm = { [weak self] rect in
                self?.finish(localRect: rect, on: s)
            }
            view.onCancel = { [weak self] in
                self?.finish(localRect: nil, on: s)
            }
            window.contentView = view
            views.append(view)
            windows.append(window)
            if s == screen {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(view)
            } else {
                window.orderFront(nil)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish(localRect: CGRect?, on screen: NSScreen) {
        guard let completion else { return }
        let cgRect: CGRect?
        if let localRect, localRect.width >= 40, localRect.height >= 30 {
            let cocoaGlobal = localRect.offsetBy(dx: screen.frame.origin.x, dy: screen.frame.origin.y)
            let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let cgY = mainHeight - cocoaGlobal.maxY
            cgRect = CGRect(x: cocoaGlobal.minX, y: cgY, width: cocoaGlobal.width, height: cocoaGlobal.height)
        } else {
            cgRect = nil
        }
        closeWindows()
        self.completion = nil
        completion(cgRect)
        if let previousApp, previousApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp.activate(options: [])
        }
    }

    func cancel() {
        guard let completion else { return }
        closeWindows()
        self.completion = nil
        completion(nil)
        if let previousApp, previousApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp.activate(options: [])
        }
    }

    private func closeWindows() {
        for view in views { view.onCancel = nil; view.onConfirm = nil }
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
        views.removeAll()
        targetScreen = nil
    }
}

final class CalibrationView: NSView {
    var initialSelection: CGRect? {
        didSet { selection = initialSelection; needsDisplay = true }
    }
    var onConfirm: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var selection: CGRect?
    private var dragStart: CGPoint?
    private var isDragging = false

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.fill(bounds)

        // 顶部说明卡片
        drawInstructions()

        if let sel = selection, sel.width > 1, sel.height > 1 {
            let path = NSBezierPath(rect: sel)
            NSColor.systemBlue.withAlphaComponent(0.18).setFill()
            path.fill()
            NSColor.systemBlue.setStroke()
            path.lineWidth = 2
            path.stroke()

            let sizeText = "\(Int(sel.width)) × \(Int(sel.height))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            let size = sizeText.size(withAttributes: attrs)
            let labelRect = CGRect(x: sel.maxX - size.width - 16, y: sel.minY - 26, width: size.width + 12, height: 20)
            NSColor.black.withAlphaComponent(0.72).setFill()
            NSBezierPath(roundedRect: labelRect, xRadius: 5, yRadius: 5).fill()
            sizeText.draw(at: CGPoint(x: labelRect.minX + 6, y: labelRect.minY + 4), withAttributes: attrs)

            // 四角把手
            let handles = [
                CGPoint(x: sel.minX, y: sel.minY), CGPoint(x: sel.maxX, y: sel.minY),
                CGPoint(x: sel.minX, y: sel.maxY), CGPoint(x: sel.maxX, y: sel.maxY)
            ]
            ctx.setFillColor(NSColor.white.cgColor)
            for p in handles {
                ctx.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            }
        } else {
            // 十字准线
            if let p = currentMousePoint() {
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
                ctx.setLineWidth(1)
                ctx.move(to: CGPoint(x: 0, y: p.y))
                ctx.addLine(to: CGPoint(x: bounds.width, y: p.y))
                ctx.move(to: CGPoint(x: p.x, y: 0))
                ctx.addLine(to: CGPoint(x: p.x, y: bounds.height))
                ctx.strokePath()
            }
        }
    }

    private func drawInstructions() {
        let title = "框选达芬奇时间线区域"
        let subtitle = "请框住时间线标尺与轨道，避开监视器、素材池和检查器。拖动选择，Return 确认，Esc 取消。"
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let subtitleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.white.withAlphaComponent(0.82)
        ]
        let titleSize = title.size(withAttributes: titleAttrs)
        let subtitleSize = subtitle.size(withAttributes: subtitleAttrs)
        let width = max(titleSize.width, subtitleSize.width) + 40
        let panel = CGRect(x: (bounds.width - width) / 2, y: bounds.height - 112, width: width, height: 74)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: panel, xRadius: 10, yRadius: 10).fill()
        title.draw(at: CGPoint(x: panel.minX + 20, y: panel.maxY - 32), withAttributes: titleAttrs)
        subtitle.draw(at: CGPoint(x: panel.minX + 20, y: panel.minY + 18), withAttributes: subtitleAttrs)
    }

    private func currentMousePoint() -> CGPoint? {
        guard let window else { return nil }
        let screenPoint = window.mouseLocationOutsideOfEventStream
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        return convert(windowPoint, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragStart = p
        selection = CGRect(origin: p, size: .zero)
        isDragging = true
        needsDisplay = true
        window?.makeFirstResponder(self)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging, let start = dragStart else { return }
        let p = convert(event.locationInWindow, from: nil)
        let rect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y),
                          width: abs(p.x - start.x), height: abs(p.y - start.y))
        selection = rect
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging, let start = dragStart else { return }
        let p = convert(event.locationInWindow, from: nil)
        let rect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y),
                          width: abs(p.x - start.x), height: abs(p.y - start.y))
        selection = rect.width >= 40 && rect.height >= 30 ? rect : nil
        isDragging = false
        dragStart = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            onCancel?()
        case 36, 76: // Return / Enter
            if let selection, selection.width >= 40, selection.height >= 30 {
                onConfirm?(selection)
            } else {
                NSSound.beep()
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }
}
