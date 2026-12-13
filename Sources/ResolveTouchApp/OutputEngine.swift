import AppKit
import CoreGraphics
import Foundation
import ResolveTouchCore

/// 把缩放增量发送给达芬奇。支持多种注入变体，用于适配 macOS 27.3 的权限模型
/// 以及不同应用对合成滚轮事件的接受方式。
final class OutputEngine {
    enum InjectionResult {
        case sent
        case failed(String)
    }

    private(set) var sentEventCount: UInt64 = 0
    private(set) var sentPixelTotal: Int64 = 0
    private(set) var lastError: String?
    private(set) var lastSendTime: TimeInterval = 0

    private var isInScrollGesture = false
    private var lastVariant: ScrollVariant = .lineHID
    private var optionHeld = false
    private var optionWatchdog: DispatchWorkItem?

    /// 发送一次滚轮增量。pixels 的符号决定方向；行滚轮模式只使用符号。
    func send(pixels: Int, at point: CGPoint, resolvePID: pid_t?, variant: ScrollVariant) -> InjectionResult {
        guard pixels != 0 else { return .sent }
        // 实测（macOS 27.3 + Resolve 21.2.1）：滚轮向上 = 放大时间线。
        // 双指张开产生正增量，因此保持符号不变。用户仍可用“反转缩放方向”覆盖。
        let scrollPixels = pixels
        if variant != lastVariant {
            resetGesture()
            lastVariant = variant
        }
        switch variant {
        case .pixelHID, .pixelPID, .pixelOptionKey:
            if variant == .pixelOptionKey { holdOption() }
            return sendPixelEvent(pixels: scrollPixels, at: point, resolvePID: resolvePID, variant: variant)
        case .lineHID, .lineSession, .lineHIDHardware, .lineOptionKey, .lineSessionHardware, .linePID:
            if variant == .lineOptionKey { holdOption() }
            return sendLineEvent(sign: scrollPixels >= 0 ? 1 : -1, at: point, resolvePID: resolvePID, variant: variant)
        case .keyCommandEqual:
            return sendKeyZoom(increase: pixels >= 0)
        }
    }

    private func sendPixelEvent(pixels: Int, at point: CGPoint, resolvePID: pid_t?, variant: ScrollVariant) -> InjectionResult {
        guard let event = CGEvent(scrollWheelEvent2Source: nil,
                                  units: .pixel,
                                  wheelCount: 1,
                                  wheel1: Int32(pixels),
                                  wheel2: 0,
                                  wheel3: 0) else {
            return fail("无法创建像素滚轮 CGEvent")
        }
        event.flags = .maskAlternate
        event.location = point
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(pixels))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(pixels))
        if !isInScrollGesture {
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1) // began
            isInScrollGesture = true
        } else {
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) // changed
        }
        post(event, to: resolvePID, usePID: variant == .pixelPID)
        record(pixels: pixels)
        return .sent
    }

    private func sendLineEvent(sign: Int, at point: CGPoint, resolvePID: pid_t?, variant: ScrollVariant) -> InjectionResult {
        let source: CGEventSource?
        switch variant {
        case .lineHIDHardware: source = CGEventSource(stateID: .hidSystemState)
        case .lineSessionHardware: source = CGEventSource(stateID: .combinedSessionState)
        default: source = nil
        }
        guard let event = CGEvent(scrollWheelEvent2Source: source,
                                  units: .line,
                                  wheelCount: 1,
                                  wheel1: Int32(sign),
                                  wheel2: 0,
                                  wheel3: 0) else {
            return fail("无法创建行滚轮 CGEvent")
        }
        event.flags = .maskAlternate
        event.location = point
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        post(event, to: resolvePID, usePID: variant == .linePID,
             sessionTap: variant == .lineSession || variant == .lineSessionHardware)
        record(pixels: sign * 8)
        return .sent
    }

    private func post(_ event: CGEvent, to pid: pid_t?, usePID: Bool, sessionTap: Bool = false) {
        if usePID, let pid {
            event.postToPid(pid)
        } else {
            event.post(tap: sessionTap ? .cgSessionEventTap : .cghidEventTap)
        }
    }

    /// 在轨道头做一次左键点击：把键盘焦点交给时间线。会选中轨道，但不会移动播放头
    /// 或修改/移动片段。
    func sendLeftClick(at point: CGPoint) {
        if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left) {
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
            up.post(tap: .cghidEventTap)
        }
    }

    /// 在时间线上做一次原地中键点击：用于把键盘焦点交给时间线，
    /// 不会移动播放头，也不会选择/移动片段。
    func sendMiddleClick(at point: CGPoint) {
        if let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: point, mouseButton: .center) {
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: point, mouseButton: .center) {
            up.post(tap: .cghidEventTap)
        }
    }

    func sendKeyZoom(increase: Bool, combo: KeyCombo? = nil) -> InjectionResult {
        let key = combo ?? KeyCombo(keyCode: increase ? 0x18 : 0x1B, command: true)
        var flags: CGEventFlags = []
        if key.command { flags.insert(.maskCommand) }
        if key.option { flags.insert(.maskAlternate) }
        if key.control { flags.insert(.maskControl) }
        if key.shift { flags.insert(.maskShift) }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: key.keyCode, keyDown: false) else {
            return fail("无法创建键盘 CGEvent")
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        record(pixels: increase ? 1 : -1)
        return .sent
    }

    /// 手势结束时发送一个 phase=ended 的空滚轮事件（仅像素连续模式有意义）。
    func endGesture(at point: CGPoint, resolvePID: pid_t?, variant: ScrollVariant) {
        releaseOption()
        guard isInScrollGesture, variant == .pixelHID || variant == .pixelPID || variant == .pixelOptionKey else {
            isInScrollGesture = false
            return
        }
        if let event = CGEvent(scrollWheelEvent2Source: nil,
                               units: .pixel,
                               wheelCount: 1,
                               wheel1: 0,
                               wheel2: 0,
                               wheel3: 0) {
            event.flags = .maskAlternate
            event.location = point
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4) // ended
            post(event, to: resolvePID, usePID: variant == .pixelPID)
        }
        isInScrollGesture = false
    }

    func resetGesture() {
        isInScrollGesture = false
        releaseOption()
    }

    /// 合成“按住 Option”。达芬奇的滚轮缩放可能读取全局修饰键状态，
    /// 仅设置滚轮事件的 flags 不够。这里在每次发送时刷新一个 1.2 秒的看门狗，
    /// 手势结束或事件停止后自动松开，避免修饰键卡住。
    func holdOption() {
        if !optionHeld {
            postOptionFlags(down: true)
            optionHeld = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                let state = CGEventSource.flagsState(.combinedSessionState)
                DiagnosticsLogger.shared.log("option hold check alt=\(state.contains(.maskAlternate)) flags=\(state.rawValue)")
            }
        }
        optionWatchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.releaseOption()
        }
        optionWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func releaseOption() {
        optionWatchdog?.cancel()
        optionWatchdog = nil
        guard optionHeld else { return }
        postOptionFlags(down: false)
        optionHeld = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let state = CGEventSource.flagsState(.combinedSessionState)
            DiagnosticsLogger.shared.log("option release check alt=\(state.contains(.maskAlternate)) flags=\(state.rawValue)")
        }
    }

    private typealias SetTypeFn = @convention(c) (CGEvent, CGEventType) -> Void
    private static let setEventType: SetTypeFn? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetType") else { return nil }
        return unsafeBitCast(symbol, to: SetTypeFn.self)
    }()

    private func postOptionFlags(down: Bool) {
        // 普通 CGEventPost 的 keyDown/flagsChanged 不会更新全局修饰键状态。
        // 使用 CoreGraphics 导出的 CGEventSetType 构造真正的 flagsChanged 事件。
        if let setType = OutputEngine.setEventType, let event = CGEvent(source: nil) {
            setType(event, .flagsChanged)
            event.setIntegerValueField(.keyboardEventKeycode, value: 58)
            event.flags = down ? .maskAlternate : []
            event.post(tap: .cghidEventTap)
            return
        }
        guard let keyEvent = CGEvent(keyboardEventSource: nil, virtualKey: 58, keyDown: down) else { return }
        keyEvent.flags = down ? .maskAlternate : []
        keyEvent.post(tap: .cghidEventTap)
    }

    deinit {
        optionWatchdog?.cancel()
        if optionHeld {
            postOptionFlags(down: false)
        }
    }

    func resetCounters() {
        sentEventCount = 0
        sentPixelTotal = 0
        lastError = nil
    }

    private func record(pixels: Int) {
        sentEventCount &+= 1
        sentPixelTotal += Int64(pixels)
        lastSendTime = ProcessInfo.processInfo.systemUptime
    }

    private func fail(_ message: String) -> InjectionResult {
        lastError = message
        return .failed(message)
    }
}
