import XCTest
@testable import EQApp

final class EditHistoryTests: XCTestCase {

    func testUndoRedoRoundTrip() {
        var h = EditHistory<Int>()
        h.record(1)                       // สถานะก่อนแก้ = 1
        XCTAssertTrue(h.canUndo)
        XCTAssertEqual(h.undo(current: 2), 1)
        XCTAssertTrue(h.canRedo)
        XCTAssertEqual(h.redo(current: 1), 2)
        XCTAssertFalse(h.canRedo)
    }

    func testRecordClearsRedo() {
        var h = EditHistory<Int>()
        h.record(1)
        _ = h.undo(current: 2)
        h.record(5)
        XCTAssertFalse(h.canRedo)
    }

    func testSupportsAtLeast50Steps() {
        var h = EditHistory<Int>(limit: 100)
        for i in 0..<60 { h.record(i) }
        var undone = 0
        var current = 60
        while let prev = h.undo(current: current) { current = prev; undone += 1 }
        XCTAssertEqual(undone, 60)
        XCTAssertEqual(current, 0)
    }

    func testLimitDropsOldest() {
        var h = EditHistory<Int>(limit: 3)
        for i in 0..<10 { h.record(i) }
        XCTAssertEqual(h.undoStack, [7, 8, 9])
    }

    func testEmptyUndoRedoReturnNil() {
        var h = EditHistory<Int>()
        XCTAssertNil(h.undo(current: 0))
        XCTAssertNil(h.redo(current: 0))
    }

    func testBandConfigClampedHandlesBadValues() {
        let b = BandConfig(type: .peak, frequency: .nan, gainDB: 999, q: -5).clamped()
        XCTAssertEqual(b.frequency, 1000)
        XCTAssertEqual(b.gainDB, BandConfig.gainRange.upperBound)
        XCTAssertEqual(b.q, BandConfig.qRange.lowerBound)
    }

    func testBandConfigCodableRoundTrip() throws {
        let bands = BandConfig.defaultBands()
        let data = try JSONEncoder().encode(bands)
        XCTAssertEqual(try JSONDecoder().decode([BandConfig].self, from: data), bands)
        XCTAssertEqual(bands.count, 8)
    }

    func testReEQLayoutHasElevenSafeBands() {
        let bands = BandConfig.reEQBands()
        XCTAssertEqual(bands.count, 11)
        XCTAssertEqual(bands.first?.type, .lowShelf)
        XCTAssertEqual(bands.last?.type, .highShelf)
        XCTAssertTrue(bands.allSatisfy { BandConfig.frequencyRange.contains($0.frequency) })
        XCTAssertTrue(bands.allSatisfy { $0.gainDB == 0 })
    }
}
