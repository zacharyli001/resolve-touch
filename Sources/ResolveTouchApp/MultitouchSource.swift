import Foundation
import ResolveTouchCore

/// 通过私有 MultitouchSupport.framework 读取原始触控帧。
///
/// 该框架只读取触点，不注入、不修改系统手势；不会拦截或屏蔽系统原生捏合。
/// 如果系统版本移除了相关符号，会通过 `onError` 报告，应用仍可运行在诊断模式。
final class MultitouchSource {
    struct Frame {
        let points: [TouchPoint]
        let rawFingerCount: Int
        let stride: Int
        let timestamp: TimeInterval
    }

    static let shared = MultitouchSource()

    private typealias MTDeviceRef = UnsafeMutableRawPointer
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (MTDeviceRef, UnsafeMutableRawPointer?) -> Void
    private typealias StartFn = @convention(c) (MTDeviceRef, Int32) -> Int32
    private typealias StopFn = @convention(c) (MTDeviceRef) -> Int32
    private typealias IsBuiltInFn = @convention(c) (MTDeviceRef) -> Bool

    private var handle: UnsafeMutableRawPointer?
    private var devices: [MTDeviceRef] = []
    private var startFn: StartFn?
    private var stopFn: StopFn?
    private var isBuiltInFn: IsBuiltInFn?

    private(set) var isRunning = false
    private(set) var deviceCount = 0
    private(set) var frameCount: UInt64 = 0
    private(set) var lastError: String?
    private(set) var decodedStride: Int?
    private(set) var deviceDescription = ""

    var onFrame: ((Frame) -> Void)?
    var onError: ((String) -> Void)?

    private let callbackLock = NSLock()
    private var lastFrameSignature: (device: UInt, time: TimeInterval, count: Int, points: [TouchPoint])?
    private(set) var duplicateFrameCount: UInt64 = 0
    private var pendingDispatch = false

    private init() {}

    func start() -> Bool {
        if isRunning { return true }
        lastError = nil
        guard let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW) else {
            let message = "无法加载 MultitouchSupport：\(String(cString: dlerror()))"
            lastError = message
            onError?(message)
            return false
        }
        handle = h

        guard let createSym = dlsym(h, "MTDeviceCreateList"),
              let registerSym = dlsym(h, "MTRegisterContactFrameCallback") else {
            let message = "MultitouchSupport 缺少 MTDeviceCreateList / MTRegisterContactFrameCallback"
            lastError = message
            onError?(message)
            return false
        }

        let create = unsafeBitCast(createSym, to: CreateListFn.self)
        let register = unsafeBitCast(registerSym, to: RegisterFn.self)
        startFn = dlsym(h, "MTDeviceStart").map { unsafeBitCast($0, to: StartFn.self) }
        stopFn = dlsym(h, "MTDeviceStop").map { unsafeBitCast($0, to: StopFn.self) }
        isBuiltInFn = dlsym(h, "MTDeviceIsBuiltIn").map { unsafeBitCast($0, to: IsBuiltInFn.self) }

        guard let list = create()?.takeRetainedValue() else {
            let message = "无法枚举触控板设备"
            lastError = message
            onError?(message)
            return false
        }

        let count = CFArrayGetCount(list)
        deviceCount = count
        guard count > 0 else {
            let message = "未发现触控板设备（内置触控板或 Magic Trackpad）"
            lastError = message
            onError?(message)
            return false
        }

        var descriptions: [String] = []
        let callback: @convention(c) (MTDeviceRef, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Void = { device, data, count, _, _ in
            MultitouchSource.shared.handleCallback(device: device, data: data, count: count)
        }
        let callbackPtr = unsafeBitCast(callback, to: UnsafeMutableRawPointer.self)

        for index in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            devices.append(device)
            register(device, callbackPtr)
            let started = startFn?(device, 0) ?? -1
            let builtIn = isBuiltInFn?(device) ?? false
            descriptions.append("\(builtIn ? "内置触控板" : "外接触控板")(start=\(started))")
        }
        deviceDescription = descriptions.joined(separator: "，")
        isRunning = !devices.isEmpty
        return isRunning
    }

    func stop() {
        for device in devices {
            _ = stopFn?(device)
        }
        devices.removeAll()
        if let h = handle { dlclose(h) }
        handle = nil
        isRunning = false
    }

    private func handleCallback(device: UnsafeMutableRawPointer, data: UnsafeMutableRawPointer?, count: Int32) {
        guard let data, count > 0 else {
            emit(points: [], rawCount: 0, stride: MultitouchSource.mtTouchStride)
            return
        }
        let decoded = MultitouchSource.decode(data: data, count: Int(count), preferredStride: decodedStride)
        if decodedStride == nil {
            decodedStride = decoded.stride
        }
        // 本机可能枚举出两个设备（内置 + 外接/影子设备）。若两个设备在极短时间内
        // 上报同一组触点，只保留一帧，避免缩放量翻倍。
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastFrameSignature,
           last.device != UInt(bitPattern: device),
           now - last.time < 0.004,
           last.count == decoded.points.count {
            var same = true
            for (a, b) in zip(last.points, decoded.points) where a.distance(to: b) > 0.03 {
                same = false
                break
            }
            if same {
                duplicateFrameCount &+= 1
                return
            }
        }
        lastFrameSignature = (device: UInt(bitPattern: device), time: now, count: decoded.points.count, points: decoded.points)
        emit(points: decoded.points, rawCount: decoded.totalContacts, stride: decoded.stride)
    }

    private func emit(points: [TouchPoint], rawCount: Int, stride: Int) {
        frameCount &+= 1
        let frame = Frame(points: points, rawFingerCount: rawCount, stride: stride, timestamp: ProcessInfo.processInfo.systemUptime)
        // 回调频率约 60–125Hz；合并积压帧，主线程忙时只保留最新一帧。
        callbackLock.lock()
        if pendingDispatch {
            callbackLock.unlock()
            return
        }
        pendingDispatch = true
        callbackLock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.callbackLock.lock()
            self.pendingDispatch = false
            self.callbackLock.unlock()
            self.onFrame?(frame)
        }
    }

    struct Decoded {
        let points: [TouchPoint]
        let stride: Int
        let totalContacts: Int
        let activeContacts: Int
        let states: [UInt32]
    }

    /// macOS 26/27 的 MTTouch 结构（已在本机实测验证）：
    /// 总步长 96 字节；normalizedVector.position 位于 +32/+36（0...1，左下角原点）；
    /// +20 为 contact state（4 = Touching），+24 为 fingerID。
    static let mtTouchStride = 96

    static func decode(data: UnsafeMutableRawPointer, count: Int, preferredStride: Int?) -> Decoded {
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let maxCount = min(max(count, 1), 11)
        let stride = mtTouchStride

        func readUInt32(_ offset: Int) -> UInt32 {
            var value: UInt32 = 0
            withUnsafeMutableBytes(of: &value) { dst in
                for i in 0..<4 { dst[i] = bytes[offset + i] }
            }
            return value
        }

        func readFloat(_ offset: Int) -> Float {
            var value: Float = 0
            withUnsafeMutableBytes(of: &value) { dst in
                for i in 0..<4 { dst[i] = bytes[offset + i] }
            }
            return value
        }

        var states: [UInt32] = []
        var active: [TouchPoint] = []
        for i in 0..<maxCount {
            let base = i * stride
            let state = readUInt32(base + 20)
            states.append(state)
            let x = readFloat(base + 32)
            let y = readFloat(base + 36)
            let valid = x.isFinite && y.isFinite && x > -0.08 && x < 1.08 && y > -0.08 && y < 1.08
            if state == 4 && valid {
                active.append(TouchPoint(x: Double(x), y: Double(y)))
            }
        }

        // 某些系统版本在抬手瞬间可能不再标记 state=4；保留原始数量供诊断。
        if active.isEmpty && maxCount > 0 {
            for i in 0..<maxCount {
                let base = i * stride
                let x = readFloat(base + 32)
                let y = readFloat(base + 36)
                if x.isFinite, y.isFinite, x > -0.08, x < 1.08, y > -0.08, y < 1.08, states[i] == 6 || states[i] == 5 {
                    // Linger/Break 不算活动触点，保持为空。
                }
            }
        }
        return Decoded(points: active, stride: stride, totalContacts: maxCount,
                       activeContacts: active.count, states: states)
    }
}
