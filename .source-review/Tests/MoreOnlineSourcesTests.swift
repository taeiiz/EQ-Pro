import XCTest
@testable import EQApp

final class MoreOnlineSourcesTests: XCTestCase {

    func testAudiusParse() throws {
        let json = #"{"data":[{"id":"D7KyD","title":"Song","duration":201,"user":{"name":"Artist"},"permalink":"/artist/song","is_streamable":true},{"id":"x","title":"Blocked","is_streamable":false}]}"#
        let tracks = try AudiusSource.parse(Data(json.utf8))
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].artist, "Artist")
        XCTAssertEqual(tracks[0].remoteURL?.path, "/v1/tracks/D7KyD/stream")
        XCTAssertEqual(tracks[0].allowsOffline, false)
        XCTAssertEqual(tracks[0].pageURL?.absoluteString, "https://audius.co/artist/song")
    }

    func testCCMixterParsePrefersMP3() throws {
        let json = #"[{"upload_id":12,"upload_name":"Mix","user_name":"dj","license_url":"https://creativecommons.org/licenses/by/4.0/","file_page_url":"https://ccmixter.org/files/dj/12","files":[{"download_url":"https://ccmixter.org/content/dj/a.zip"},{"download_url":"https://ccmixter.org/content/dj/a.mp3","file_format_info":{"ps":"3:05"}}]}]"#
        let tracks = try CCMixterSource.parse(Data(json.utf8))
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].remoteURL?.lastPathComponent, "a.mp3")
        XCTAssertEqual(tracks[0].duration, 185, accuracy: 0.1)
        XCTAssertEqual(tracks[0].license, "CC BY 4.0")
    }

    func testFreesoundParse() throws {
        let json = #"{"results":[{"id":5,"name":"Rain","username":"u","duration":12.5,"license":"https://creativecommons.org/publicdomain/zero/1.0/","previews":{"preview-hq-mp3":"https://cdn.freesound.org/previews/5_hq.mp3"},"url":"https://freesound.org/s/5/"}]}"#
        let tracks = try FreesoundSource.parse(Data(json.utf8))
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].license, "CC0")
        XCTAssertEqual(tracks[0].externalID, "5")
    }

    func testFreesoundErrorDetail() {
        XCTAssertThrowsError(try FreesoundSource.parse(Data(#"{"detail":"Invalid token"}"#.utf8)))
    }
}
