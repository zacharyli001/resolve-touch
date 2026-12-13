import XCTest
@testable import ResolveTouchCore

final class PinchProcessorTests: XCTestCase {
    private let frame = 1.0 / 60.0

    private func points(distance: Double, center: TouchPoint = TouchPoint(x: 0.5, y: 0.5)) -> [TouchPoint] {
        [TouchPoint(x: center.x - distance / 2, y: center.y),
         TouchPoint(x: center.x + distance / 2, y: center.y)]
    }

    func testDoesNotActivateBelowThreshold() {
        var p = PinchProcessor()
        var t = 0.0
        _ = p.update(points: points(distance: 0.20), now: t)
        t += frame
        // 1.5% 变化，低于 1.8% 启动阈值
        var out = p.update(points: points(distance: 0.203), now: t)
        XCTAssertEqual(out.state, .tracking)
        XCTAssertFalse(out.didStart)
        XCTAssertEqual(out.deltaLog, 0, accuracy: 1e-12)
    }

    func testActivationAndContinuousZoom() {
        var p = PinchProcessor()
        var t = 0.0
        _ = p.update(points: points(distance: 0.20), now: t)
        var d = 0.20
        var outputs: [PinchOutput] = []
        for _ in 0..<20 {
            t += frame
            d *= 1.012
            let out = p.update(points: points(distance: d), now: t)
            outputs.append(out)
        }
        let started = outputs.firstIndex(where: { $0.didStart })
        XCTAssertNotNil(started)
        let after = outputs.dropFirst((started ?? 0) + 1)
        XCTAssertTrue(after.contains(where: { $0.deltaLog > 0 }))
        XCTAssertEqual(p.state, .active)
        XCTAssertGreaterThan(outputs.last!.cumulativeLog, 0)
    }

    func testDirectionReversalWithinOneGesture() {
        var p = PinchProcessor()
        var t = 0.0
        var d = 0.20
        _ = p.update(points: points(distance: d), now: t)
        for _ in 0..<10 { t += frame; d *= 1.012; _ = p.update(points: points(distance: d), now: t) }
        XCTAssertEqual(p.state, .active)

        var sawNegative = false
        for _ in 0..<20 {
            t += frame
            d *= 0.988
            let out = p.update(points: points(distance: d), now: t)
            if out.deltaLog < -1e-9 { sawNegative = true }
        }
        XCTAssertTrue(sawNegative, "同一次连续手势中改变方向应产生负增量")
        XCTAssertEqual(p.state, .active, "方向反转不应结束手势")
    }

    func testStaticFingersStopImmediatelyAndEndAfterTimeout() {
        var p = PinchProcessor()
        var t = 0.0
        var d = 0.20
        _ = p.update(points: points(distance: d), now: t)
        for _ in 0..<5 { t += frame; d *= 1.012; _ = p.update(points: points(distance: d), now: t) }
        XCTAssertEqual(p.state, .active)

        // 静止帧：增量必须立刻为 0
        let firstStatic = p.update(points: points(distance: d), now: t + frame)
        XCTAssertEqual(firstStatic.deltaLog, 0, accuracy: 1e-12)
        XCTAssertTrue(firstStatic.isStatic)

        var ended = false
        for _ in 0..<30 {
            t += frame
            let out = p.update(points: points(distance: d), now: t)
            if out.didEnd { ended = true; break }
        }
        XCTAssertTrue(ended, "静止超过 idleTimeout 后应结束手势")
        XCTAssertEqual(p.state, .idle)
    }

    func testTwoFingerPanDoesNotTriggerZoom() {
        var p = PinchProcessor()
        var t = 0.0
        var center = TouchPoint(x: 0.3, y: 0.5)
        _ = p.update(points: points(distance: 0.20, center: center), now: t)
        var maxDelta = 0.0
        for i in 0..<90 {
            t += frame
            center.x += 0.004
            // 平移时距离有 0.3% 的抖动
            let d = 0.20 * (1.0 + (i % 2 == 0 ? 0.0015 : -0.0015))
            let out = p.update(points: points(distance: d, center: center), now: t)
            maxDelta = max(maxDelta, abs(out.deltaLog))
        }
        XCTAssertEqual(maxDelta, 0, accuracy: 1e-12)
        XCTAssertNotEqual(p.state, .active)
    }

    func testThreeFingersImmediatelyEnds() {
        var p = PinchProcessor()
        var t = 0.0
        var d = 0.20
        _ = p.update(points: points(distance: d), now: t)
        for _ in 0..<5 { t += frame; d *= 1.012; _ = p.update(points: points(distance: d), now: t) }
        XCTAssertEqual(p.state, .active)
        let out = p.update(points: [TouchPoint(x: 0.1, y: 0.1), TouchPoint(x: 0.2, y: 0.2), TouchPoint(x: 0.3, y: 0.3)], now: t + frame)
        XCTAssertTrue(out.didEnd)
        XCTAssertEqual(p.state, .idle)
    }

    func testTickEndsWhenFramesStop() {
        var p = PinchProcessor()
        var t = 0.0
        var d = 0.20
        _ = p.update(points: points(distance: d), now: t)
        for _ in 0..<5 { t += frame; d *= 1.012; _ = p.update(points: points(distance: d), now: t) }
        let out = p.tick(now: t + 0.5)
        XCTAssertNotNil(out)
        XCTAssertTrue(out!.didEnd)
        XCTAssertEqual(p.state, .idle)
    }

    func testInwardPinchProducesNegativeDelta() {
        var p = PinchProcessor()
        var t = 0.0
        var d = 0.30
        _ = p.update(points: points(distance: d), now: t)
        var deltas: [Double] = []
        for _ in 0..<20 {
            t += frame
            d *= 0.985
            let out = p.update(points: points(distance: d), now: t)
            deltas.append(out.deltaLog)
        }
        XCTAssertTrue(deltas.contains(where: { $0 < -1e-9 }))
        XCTAssertLessThan(p.cumulativeLogForTesting, 0)
    }

    func testSensitivityScalesOutput() {
        func run(sensitivity: Double) -> Double {
            var p = PinchProcessor()
            p.settings.sensitivity = sensitivity
            var t = 0.0
            var d = 0.2
            _ = p.update(points: points(distance: d), now: t)
            for _ in 0..<20 { t += frame; d *= 1.01; _ = p.update(points: points(distance: d), now: t) }
            return p.cumulativeLogForTesting
        }
        let low = run(sensitivity: 0.5)
        let high = run(sensitivity: 2.0)
        XCTAssertGreaterThan(low, 0)
        XCTAssertGreaterThan(high, 0)
        XCTAssertGreaterThan(high, low * 2.5)
    }
}

private extension PinchProcessor {
    var cumulativeLogForTesting: Double {
        // 用一次空更新读取累计值（不会改变状态）。
        var copy = self
        let out = copy.update(points: [], now: 1e9)
        return out.cumulativeLog
    }
}
