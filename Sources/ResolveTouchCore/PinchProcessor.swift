import Foundation

public struct TouchPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = TouchPoint(x: 0, y: 0)

    public func distance(to other: TouchPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

public enum PinchState: String, Sendable {
    case idle
    case tracking
    case active

    public var displayName: String {
        switch self {
        case .idle: return "空闲"
        case .tracking: return "跟踪中"
        case .active: return "捏合中"
        }
    }
}

public enum PinchDirection: String, Sendable {
    case zoomIn
    case zoomOut

    public var displayName: String {
        switch self {
        case .zoomIn: return "放大"
        case .zoomOut: return "缩小"
        }
    }
}

public struct PinchSettings: Equatable, Sendable {
    /// 手势启动阈值：双指距离相对变化（log 值）超过该值才进入缩放。
    public var startThreshold: Double = 0.018
    /// 单帧微小抖动过滤（log 值）。
    public var perFrameDeadzone: Double = 0.0006
    /// 平移抑制：距离变化小于“质心位移 * 该比例”时视为双指平移。
    public var panGuardRatio: Double = 0.30
    /// 灵敏度倍数。
    public var sensitivity: Double = 1.0
    /// 平滑度 0...0.95，越大越平滑但延迟越高。
    public var smoothing: Double = 0.35
    /// 手指静止多久后结束手势。
    public var idleTimeout: Double = 0.18
    /// 双指距离下限，避免退化。
    public var minFingerDistance: Double = 0.02
    /// 单帧最大 log 增量，防止异常大跳。
    public var maxLogPerFrame: Double = 0.08

    public init() {}

    public init(from settings: AppSettings) {
        self.init()
        startThreshold = settings.startThreshold
        sensitivity = settings.sensitivity
        smoothing = settings.smoothing
        idleTimeout = settings.idleTimeout
    }
}

public struct PinchOutput: Equatable, Sendable {
    public var state: PinchState
    public var deltaLog: Double
    public var cumulativeLog: Double
    public var fingerDistance: Double
    public var centroid: TouchPoint?
    public var direction: PinchDirection?
    public var didStart: Bool
    public var didEnd: Bool
    public var fingerCount: Int
    /// 当前帧是否几乎没有移动（用于 UI 和立即停止判断）。
    public var isStatic: Bool

    public init(state: PinchState = .idle,
                deltaLog: Double = 0,
                cumulativeLog: Double = 0,
                fingerDistance: Double = 0,
                centroid: TouchPoint? = nil,
                direction: PinchDirection? = nil,
                didStart: Bool = false,
                didEnd: Bool = false,
                fingerCount: Int = 0,
                isStatic: Bool = false) {
        self.state = state
        self.deltaLog = deltaLog
        self.cumulativeLog = cumulativeLog
        self.fingerDistance = fingerDistance
        self.centroid = centroid
        self.direction = direction
        self.didStart = didStart
        self.didEnd = didEnd
        self.fingerCount = fingerCount
        self.isStatic = isStatic
    }
}

/// 纯逻辑的连续捏合识别器，不依赖任何系统 API，便于单元测试。
///
/// 设计要点：
/// - 只在恰好两根手指时工作，三指及以上立即结束，不干扰系统手势。
/// - 启动需要超过阈值，并且“距离变化”要明显大于“质心平移”，避免双指平移误触发。
/// - 每帧增量带死区、限幅和时间常数平滑；手指停下时立即归零，不产生尾随缩放。
/// - 支持一次手势中途反转方向（增量符号自然改变）。
public struct PinchProcessor {
    public var settings: PinchSettings
    public private(set) var state: PinchState = .idle

    private var startDistance: Double = 0
    private var startCentroid: TouchPoint = .zero
    private var lastDistance: Double = 0
    private var lastCentroid: TouchPoint = .zero
    private var lastTime: TimeInterval = 0
    private var lastFrameTime: TimeInterval = 0
    private var lastMotionTime: TimeInterval = 0
    private var smoothedRate: Double = 0
    private var cumulativeLog: Double = 0
    private var direction: PinchDirection?
    private var fingerprint: Int = 0

    public init(settings: PinchSettings = PinchSettings()) {
        self.settings = settings
    }

    public var currentFingerCount: Int { fingerprint }
    public var isActive: Bool { state == .active }

    public mutating func apply(_ appSettings: AppSettings) {
        settings = PinchSettings(from: appSettings)
    }

    public mutating func reset() {
        state = .idle
        startDistance = 0
        startCentroid = .zero
        lastDistance = 0
        lastCentroid = .zero
        lastTime = 0
        lastFrameTime = 0
        lastMotionTime = 0
        smoothedRate = 0
        cumulativeLog = 0
        direction = nil
        fingerprint = 0
    }

    /// 送入一帧触点数据。触点坐标应为 0...1 的归一化触控板坐标。
    public mutating func update(points: [TouchPoint], now: TimeInterval) -> PinchOutput {
        lastFrameTime = now

        guard points.count == 2 else {
            var out = makeEndOutput()
            out.fingerCount = points.count
            fingerprint = points.count
            if points.count != 2 {
                out.isStatic = true
            }
            return out
        }

        fingerprint = 2
        let a = points[0]
        let b = points[1]
        let d = a.distance(to: b)
        let centroid = TouchPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)

        guard d >= settings.minFingerDistance else {
            return PinchOutput(state: state, fingerDistance: d, centroid: centroid, fingerCount: 2, isStatic: true)
        }

        switch state {
        case .idle:
            startDistance = d
            startCentroid = centroid
            lastDistance = d
            lastCentroid = centroid
            lastTime = now
            lastMotionTime = now
            smoothedRate = 0
            cumulativeLog = 0
            direction = nil
            state = .tracking
            return PinchOutput(state: .tracking,
                               fingerDistance: d,
                               centroid: centroid,
                               fingerCount: 2,
                               isStatic: true)

        case .tracking:
            let logRatio = log(d / startDistance)
            let pinchTravel = abs(d - startDistance)
            let panTravel = centroid.distance(to: startCentroid)
            let passesThreshold = abs(logRatio) >= settings.startThreshold
            let passesPanGuard = pinchTravel > settings.panGuardRatio * panTravel
            let frameStatic = abs(d - lastDistance) < settings.perFrameDeadzone * max(d, 0.0001)

            lastDistance = d
            lastCentroid = centroid
            lastTime = now

            if passesThreshold && passesPanGuard {
                state = .active
                cumulativeLog = 0
                smoothedRate = 0
                lastMotionTime = now
                return PinchOutput(state: .active,
                                   deltaLog: 0,
                                   cumulativeLog: 0,
                                   fingerDistance: d,
                                   centroid: centroid,
                                   didStart: true,
                                   fingerCount: 2,
                                   isStatic: false)
            }

            // 纯平移时持续重置锚点，避免长时间平移累积出虚假的距离变化。
            if panTravel > 0.04 && abs(logRatio) < settings.startThreshold * 0.8 {
                startDistance = d
                startCentroid = centroid
            }
            return PinchOutput(state: .tracking,
                               fingerDistance: d,
                               centroid: centroid,
                               fingerCount: 2,
                               isStatic: frameStatic)

        case .active:
            let dt = min(max(now - lastTime, 1.0 / 240.0), 1.0 / 20.0)
            let rawLog = log(d / lastDistance)
            let pinchTravel = abs(d - lastDistance)
            let panMove = centroid.distance(to: lastCentroid)

            lastDistance = d
            lastCentroid = centroid
            lastTime = now

            // 双指整体平移时的轻微距离变化：不输出。
            if panMove > 0.0015 && pinchTravel < settings.panGuardRatio * panMove {
                if now - lastMotionTime > settings.idleTimeout {
                    var out = makeEndOutput()
                    out.fingerDistance = d
                    out.centroid = centroid
                    return out
                }
                return PinchOutput(state: .active,
                                   deltaLog: 0,
                                   cumulativeLog: cumulativeLog,
                                   fingerDistance: d,
                                   centroid: centroid,
                                   direction: direction,
                                   fingerCount: 2,
                                   isStatic: true)
            }

            // 手指停下：立即停止输出，并在超时后结束手势。
            if abs(rawLog) < settings.perFrameDeadzone {
                smoothedRate = 0
                if now - lastMotionTime > settings.idleTimeout {
                    var out = makeEndOutput()
                    out.fingerDistance = d
                    out.centroid = centroid
                    return out
                }
                return PinchOutput(state: .active,
                                   deltaLog: 0,
                                   cumulativeLog: cumulativeLog,
                                   fingerDistance: d,
                                   centroid: centroid,
                                   direction: direction,
                                   fingerCount: 2,
                                   isStatic: true)
            }

            let clampedLog = min(max(rawLog, -settings.maxLogPerFrame), settings.maxLogPerFrame)
            let rawRate = clampedLog / dt
            // 时间常数平滑：与帧率无关；停手时上面的分支会把速率直接清零。
            let tau = 0.004 + settings.smoothing * 0.075
            let alpha = 1.0 - exp(-dt / tau)
            smoothedRate += (rawRate - smoothedRate) * alpha

            let delta = smoothedRate * dt * settings.sensitivity
            cumulativeLog += delta
            direction = delta >= 0 ? .zoomIn : .zoomOut
            lastMotionTime = now

            return PinchOutput(state: .active,
                               deltaLog: delta,
                               cumulativeLog: cumulativeLog,
                               fingerDistance: d,
                               centroid: centroid,
                               direction: direction,
                               fingerCount: 2,
                               isStatic: false)

        }
    }

    /// 定时调用：触点帧停止到达时也能及时清理状态。
    public mutating func tick(now: TimeInterval) -> PinchOutput? {
        guard state != .idle else { return nil }
        let reference = state == .active ? lastMotionTime : lastFrameTime
        guard now - reference > settings.idleTimeout else { return nil }
        var out = makeEndOutput()
        out.isStatic = true
        return out
    }

    /// 外部强制结束（切换应用、睡眠、松开修饰键等）。
    public mutating func cancel() -> PinchOutput {
        makeEndOutput()
    }

    private mutating func makeEndOutput() -> PinchOutput {
        let wasActive = state == .active
        let cumulative = cumulativeLog
        let dist = lastDistance
        let centroid = lastCentroid
        reset()
        return PinchOutput(state: .idle,
                           deltaLog: 0,
                           cumulativeLog: cumulative,
                           fingerDistance: dist,
                           centroid: centroid,
                           direction: nil,
                           didStart: false,
                           didEnd: wasActive,
                           fingerCount: 0,
                           isStatic: true)
    }
}
