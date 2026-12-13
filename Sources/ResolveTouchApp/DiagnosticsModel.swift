import Combine
import Foundation
import ResolveTouchCore

struct DiagnosticsSnapshot {
    var enabled = true
    var resolveRunning = false
    var resolveFrontmost = false
    var resolvePage = "未知"
    var pageDetection = "未启用"
    var gestureState: PinchState = .idle
    var direction: PinchDirection?
    var deltaLog: Double = 0
    var speedPxPerSecond: Double = 0
    var fingerCount: Int = 0
    var fingerDistance: Double = 0
    var cumulativeLog: Double = 0
    var frontmostApp = "—"
    var mouseLocationText = "—"
    var inRegion = false
    var regionStatus = "尚未校准"
    var regionPageName = "—"
    var eventsSent: UInt64 = 0
    var pixelsSent: Int64 = 0
    var lastEventPixels = 0
    var pendingPixels: Double = 0
    var axTrusted = false
    var postEventTrusted = false
    var inputMonitoring = false
    var outputMode = "—"
    var inputSource = "—"
    var mtRunning = false
    var mtDevices = "—"
    var mtFrames: UInt64 = 0
    var mtStride = "—"
    var systemMagnifyCount: UInt64 = 0
    var lastError = "—"
    var velocityHistory: [Double] = []
    var gestureStartCount: UInt64 = 0
    var calibratedPages: [String] = []
    var outputTestRunning = false
    var uptime: TimeInterval = 0
}

@MainActor
final class DiagnosticsModel: ObservableObject {
    @Published var snapshot = DiagnosticsSnapshot()
}
