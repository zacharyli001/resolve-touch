import Foundation

/// 把连续的 log 缩增量转换为离散的滚动像素事件。
///
/// - 小数增量会累计，避免丢失微小动作；
/// - 待发送量有上限，快速手势不会积压；
/// - 事件频率受限，避免大量事件淹没目标应用；
/// - 手势结束时调用 reset() 丢弃余量，保证“手指停下立即停止”。
public struct OutputPlanner: Equatable {
    public var basePixelsPerLog: Double = 260
    public var invert: Bool = false
    public var maxPendingPixels: Double = 120
    public var maxPixelsPerEvent: Int = 10
    public var maxEventsPerSecond: Double = 90
    public var minPixelsPerEvent: Int = 1

    private var pending: Double = 0
    private var lastEventTime: TimeInterval = 0
    private var hasEmitted = false

    public init() {}

    public init(basePixelsPerLog: Double,
                invert: Bool,
                maxPendingPixels: Double = 120,
                maxPixelsPerEvent: Int = 10,
                maxEventsPerSecond: Double = 90) {
        self.basePixelsPerLog = basePixelsPerLog
        self.invert = invert
        self.maxPendingPixels = maxPendingPixels
        self.maxPixelsPerEvent = maxPixelsPerEvent
        self.maxEventsPerSecond = maxEventsPerSecond
    }

    public var pendingPixels: Double { pending }

    public mutating func enqueue(logDelta: Double) {
        guard logDelta.isFinite else { return }
        var pixels = logDelta * basePixelsPerLog
        if invert { pixels = -pixels }
        pending += pixels
        if pending > maxPendingPixels { pending = maxPendingPixels }
        if pending < -maxPendingPixels { pending = -maxPendingPixels }
    }

    /// 返回本次允许发送的像素数；nil 表示还没有攒够或处于限频窗口。
    public mutating func take(now: TimeInterval) -> Int? {
        guard abs(pending) >= 1 else { return nil }
        let interval = maxEventsPerSecond > 0 ? 1.0 / maxEventsPerSecond : 0
        if hasEmitted && now - lastEventTime < interval - 1e-9 {
            return nil
        }
        let magnitude = floor(abs(pending))
        let step = min(Int(magnitude), maxPixelsPerEvent)
        guard step >= minPixelsPerEvent else { return nil }
        let signed = pending >= 0 ? step : -step
        pending -= Double(signed)
        lastEventTime = now
        hasEmitted = true
        return signed
    }

    /// 行滚轮模式：攒够 pixelsPerNotch 才发送一个滚轮“格”，并限制频率，
    /// 避免 90Hz 的连续帧把单次捏合变成上百个滚轮格。
    public mutating func takeLine(now: TimeInterval,
                                  minInterval: TimeInterval = 0.045,
                                  pixelsPerNotch: Double = 8) -> Int? {
        guard abs(pending) >= pixelsPerNotch else { return nil }
        if hasEmitted && now - lastEventTime < minInterval - 1e-9 { return nil }
        let sign = pending >= 0 ? 1 : -1
        pending -= Double(sign) * pixelsPerNotch
        lastEventTime = now
        hasEmitted = true
        return sign
    }

    /// 键盘快捷键模式：攒够一个“步进”才发送一次按键，并限制频率。
    public mutating func takeKeyStep(now: TimeInterval,
                                     minInterval: TimeInterval = 0.09,
                                     pixelsPerStep: Double = 14) -> Int? {
        guard abs(pending) >= pixelsPerStep else { return nil }
        if hasEmitted && now - lastEventTime < minInterval - 1e-9 { return nil }
        let sign = pending >= 0 ? 1 : -1
        pending -= Double(sign) * pixelsPerStep
        lastEventTime = now
        hasEmitted = true
        return sign
    }

    public mutating func reset() {
        pending = 0
        hasEmitted = false
    }
}
