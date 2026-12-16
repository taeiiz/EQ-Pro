import XCTest
@testable import EQApp

final class ChannelModeTests: XCTestCase {

    func testOldBandJSONWithoutChannelDecodesAsBoth() throws {
        let band = BandConfig(type: .peak, frequency: 1_000, gainDB: 3, q: 1)
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(band)) as! [String: Any]
        object.removeValue(forKey: "channel")
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(BandConfig.self, from: data)
        XCTAssertEqual(decoded.channel, .both)
    }

    func testChannelRoundTrip() throws {
        let band = BandConfig(type: .lowShelf, frequency: 80, gainDB: 4, channel: .right)
        let decoded = try JSONDecoder().decode(BandConfig.self, from: JSONEncoder().encode(band))
        XCTAssertEqual(decoded.channel, .right)
    }

    func testAffectsFlags() {
        XCTAssertTrue(ChannelMode.both.affectsLeft() && ChannelMode.both.affectsRight())
        XCTAssertTrue(ChannelMode.left.affectsLeft() && !ChannelMode.left.affectsRight())
        XCTAssertTrue(!ChannelMode.right.affectsLeft() && ChannelMode.right.affectsRight())
    }
}
