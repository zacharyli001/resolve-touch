import XCTest
@testable import ResolveTouchCore

final class OutputPlannerTests: XCTestCase {
    func testFractionalAccumulation() {
        var planner = OutputPlanner(basePixelsPerLog: 100, invert: false)
        // 0.3px 一次，累计 4 次应该发出 1px
        for _ in 0..<3 {
            planner.enqueue(logDelta: 0.003)
            XCTAssertNil(planner.take(now: 0))
        }
        planner.enqueue(logDelta: 0.003)
        XCTAssertEqual(planner.take(now: 0), 1)
        XCTAssertEqual(planner.pendingPixels, 0.2, accuracy: 0.0001)
    }

    func testInvert() {
        var planner = OutputPlanner(basePixelsPerLog: 100, invert: true)
        planner.enqueue(logDelta: 0.05)
        XCTAssertEqual(planner.take(now: 0), -5)
    }

    func testRateLimit() {
        var planner = OutputPlanner(basePixelsPerLog: 1000, invert: false, maxPixelsPerEvent: 10, maxEventsPerSecond: 90)
        planner.enqueue(logDelta: 0.1) // 100px
        XCTAssertNotNil(planner.take(now: 0))
        planner.enqueue(logDelta: 0.1)
        XCTAssertNil(planner.take(now: 0.005), "限频窗口内不应发送")
        XCTAssertNotNil(planner.take(now: 0.02))
    }

    func testResetDropsPending() {
        var planner = OutputPlanner(basePixelsPerLog: 100, invert: false)
        planner.enqueue(logDelta: 0.5)
        planner.reset()
        XCTAssertNil(planner.take(now: 100))
        XCTAssertEqual(planner.pendingPixels, 0)
    }

    func testClampPending() {
        var planner = OutputPlanner(basePixelsPerLog: 100, invert: false, maxPendingPixels: 50)
        for _ in 0..<10 { planner.enqueue(logDelta: 0.5) }
        XCTAssertLessThanOrEqual(planner.pendingPixels, 50.0001)
    }

    func testNoBacklogAfterBurst() {
        var planner = OutputPlanner(basePixelsPerLog: 100, invert: false, maxPixelsPerEvent: 10, maxEventsPerSecond: 90)
        planner.enqueue(logDelta: 0.4) // 40px
        var t = 0.0
        var total = 0
        var events = 0
        for _ in 0..<20 {
            if let step = planner.take(now: t) {
                total += abs(step)
                events += 1
            }
            if planner.pendingPixels == 0 { break }
            t += 1.0 / 240.0
        }
        XCTAssertEqual(total, 40)
        XCTAssertEqual(planner.pendingPixels, 0, accuracy: 0.0001)
    }
}

final class RegionMathTests: XCTestCase {
    func testNormalizeRoundTrip() {
        let window = CGRect(x: 0, y: 33, width: 1470, height: 923)
        let rect = CGRect(x: 735, y: 700, width: 700, height: 240)
        let norm = RegionMath.normalize(rect, in: window)
        let back = RegionMath.globalRect(for: norm, in: window)
        XCTAssertEqual(back.minX, rect.minX, accuracy: 1e-9)
        XCTAssertEqual(back.minY, rect.minY, accuracy: 1e-9)
        XCTAssertEqual(back.width, rect.width, accuracy: 1e-9)
        XCTAssertEqual(back.height, rect.height, accuracy: 1e-9)
    }

    func testContains() {
        let window = CGRect(x: 0, y: 33, width: 1470, height: 923)
        let region = NormalizedRect(x: 0.5, y: 0.5, width: 0.4, height: 0.3)
        XCTAssertTrue(RegionMath.contains(point: CGPoint(x: 1000, y: 700), region: region, in: window))
        XCTAssertFalse(RegionMath.contains(point: CGPoint(x: 100, y: 100), region: region, in: window))
    }

    func testWindowMoveAndResizeStillMatches() {
        let region = NormalizedRect(x: 0.5, y: 0.7, width: 0.45, height: 0.25)
        let moved = CGRect(x: -1000, y: -400, width: 2000, height: 1400)
        let rect = RegionMath.globalRect(for: region, in: moved)
        XCTAssertTrue(RegionMath.contains(point: CGPoint(x: 0, y: 900), region: region, in: moved))
        XCTAssertEqual(rect.width, 900, accuracy: 0.001)
    }
}

final class SettingsTests: XCTestCase {
    func testDefaultsRoundTrip() throws {
        let s = AppSettings()
        let data = try JSONEncoder().encode(s)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(s, decoded)
    }

    func testMissingFieldsUseDefaults() throws {
        let json = #"{"enabled":false,"sensitivity":2.5}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertFalse(decoded.enabled)
        XCTAssertEqual(decoded.sensitivity, 2.5)
        XCTAssertEqual(decoded.smoothing, 0.5)
        XCTAssertEqual(decoded.outputMode, .optionScroll)
        XCTAssertEqual(decoded.zoomInKey.keyCode, 0x18)
        XCTAssertEqual(decoded.scrollVariant, .pixelOptionKey)
        XCTAssertEqual(decoded.basePixelsPerLog, 120)
    }

    func testSanitizeClamps() {
        var s = AppSettings()
        s.sensitivity = 99
        s.smoothing = -4
        s.basePixelsPerLog = 1
        s.editRegion = NormalizedRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5)
        s.sanitize()
        XCTAssertEqual(s.sensitivity, 3.0)
        XCTAssertEqual(s.smoothing, 0.0)
        XCTAssertEqual(s.basePixelsPerLog, 40)
        XCTAssertLessThanOrEqual(s.editRegion!.x + s.editRegion!.width, 1.0001)
        XCTAssertLessThanOrEqual(s.editRegion!.y + s.editRegion!.height, 1.0001)
    }

    func testStoreRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rt-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        var s = AppSettings()
        s.sensitivity = 1.7
        s.editRegion = NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        try store.save(s)
        let loaded = store.load()
        XCTAssertEqual(loaded.sensitivity, 1.7)
        XCTAssertEqual(loaded.editRegion, s.editRegion)
    }
}
