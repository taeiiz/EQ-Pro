import XCTest
@testable import EQApp

final class ParameterSmootherTests: XCTestCase {

    func testConvergesToTarget() {
        var v = SmoothedValue(current: 0, target: 12, timeConstant: 0.02)
        for _ in 0..<600 { v.advance(dt: 1.0 / 120.0) }
        XCTAssertEqual(v.current, 12, accuracy: 0.0001)
        XCTAssertTrue(v.isSettled)
    }

    func testMonotonicWithoutOvershoot() {
        var v = SmoothedValue(current: 0, target: 10, timeConstant: 0.02)
        var last: Float = 0
        for _ in 0..<200 {
            let now = v.advance(dt: 1.0 / 120.0)
            XCTAssertGreaterThanOrEqual(now, last)
            XCTAssertLessThanOrEqual(now, 10)
            last = now
        }
    }

    func testDoesNotJumpInOneStep() {
        // ขั้นแรกต้องไม่ถึงเป้าทันที (หัวใจของการกัน zipper)
        var v = SmoothedValue(current: 0, target: 12, timeConstant: 0.02)
        let first = v.advance(dt: 1.0 / 120.0)
        XCTAssertLessThan(first, 12)
        XCTAssertGreaterThan(first, 0)
    }

    func testTimeConstantBehavior() {
        // ที่ t = timeConstant ควรอยู่ราว 63% ของระยะทาง
        var v = SmoothedValue(current: 0, target: 1, timeConstant: 0.05)
        for _ in 0..<50 { v.advance(dt: 0.001) }
        XCTAssertEqual(v.current, 1 - expf(-1), accuracy: 0.01)
    }

    func testSettledStaysPut() {
        var v = SmoothedValue(current: 3)
        XCTAssertTrue(v.isSettled)
        XCTAssertEqual(v.advance(dt: 0.1), 3)
    }
}
