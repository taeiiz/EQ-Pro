import XCTest
@testable import EQApp

private struct FakeFetcher: HTTPFetching {
    let handler: @Sendable (URL) -> Data?
    func data(from url: URL) async throws -> Data {
        guard let d = handler(url) else { throw CatalogError.badResponse }
        return d
    }
}

final class OnlineCatalogTests: XCTestCase {

    // MARK: Fixtures

    private let archiveSearch = """
    {"response":{"numFound":3,"start":0,"docs":[
      {"identifier":"cc-album","title":"CC Album","creator":["Alice","Bob"],"licenseurl":"https://creativecommons.org/licenses/by-sa/4.0/"},
      {"identifier":"no-license","title":"Locked","creator":"Carol"},
      {"identifier":"book_librivox","title":"A Book","collection":["librivoxaudio","audio_bookspoetry"]}]}}
    """

    private let archiveMetadata = """
    {"metadata":{"title":"X","creator":"Alice","licenseurl":"http://creativecommons.org/licenses/by/3.0/"},
     "files":[
      {"name":"01 Intro.flac","format":"Flac","track":"1","length":"65.5","title":"Intro","source":"original"},
      {"name":"01 Intro.mp3","format":"VBR MP3","original":"01 Intro.flac","source":"derivative","length":"65.5"},
      {"name":"01 Intro.ogg","format":"Ogg Vorbis","original":"01 Intro.flac"},
      {"name":"02.mp3","format":"VBR MP3","track":"2","length":"3:05","title":"Second"},
      {"name":"02_64kb.mp3","format":"64Kbps MP3","original":"02.mp3"},
      {"name":"cover.jpg","format":"JPEG"},
      {"name":"sub dir/03.mp3","format":"MP3","track":"3"}]}
    """

    private let jamendoOK = """
    {"headers":{"status":"success","code":0,"error_message":"","results_count":3},
     "results":[
      {"id":"1","name":"Song A","duration":180,"artist_name":"Art","audio":"https://prod-1.storage.jamendo.com/?trackid=1&format=mp31","audiodownload_allowed":true,"license_ccurl":"https://creativecommons.org/licenses/by-nc-sa/3.0/","shareurl":"https://www.jamendo.com/track/1"},
      {"id":2,"name":"Song B","duration":"95","artist_name":"B","audio":"https://x.example/2","audiodownload_allowed":false},
      {"id":"3","name":"No audio","artist_name":"C"}]}
    """

    // MARK: ใบอนุญาต

    func testLicenseShortNames() {
        XCTAssertEqual(LicenseFormatter.shortName(from: "https://creativecommons.org/licenses/by-sa/4.0/"), "CC BY-SA 4.0")
        XCTAssertEqual(LicenseFormatter.shortName(from: "http://creativecommons.org/licenses/by/3.0/"), "CC BY 3.0")
        XCTAssertEqual(LicenseFormatter.shortName(from: "https://creativecommons.org/publicdomain/zero/1.0/"), "CC0")
        XCTAssertEqual(LicenseFormatter.shortName(from: "https://creativecommons.org/publicdomain/mark/1.0/"), "Public Domain")
        XCTAssertEqual(LicenseFormatter.shortName(from: "https://example.com/terms"), "ดูใบอนุญาต")
        XCTAssertNil(LicenseFormatter.shortName(from: nil))
        XCTAssertNil(LicenseFormatter.shortName(from: ""))
    }

    // MARK: Internet Archive

    func testArchiveSearchURL() throws {
        let url = try XCTUnwrap(InternetArchiveSource.searchURL(query: "jazz piano"))
        let text = url.absoluteString
        XCTAssertTrue(text.hasPrefix("https://archive.org/advancedsearch.php?"))
        XCTAssertTrue(text.contains("output=json"))
        XCTAssertTrue(text.contains("rows=50"))
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        XCTAssertEqual(q, "(jazz piano) AND mediatype:audio")
        XCTAssertNil(InternetArchiveSource.searchURL(query: "   "))
        XCTAssertNil(InternetArchiveSource.searchURL(query: "\"():*"))
    }

    func testArchiveQuerySanitizing() {
        XCTAssertEqual(InternetArchiveSource.sanitize("rock: \"roll\" (live) OR [x]"), "rock roll live OR x")
    }

    func testArchiveSearchFiltersToOpenLicensesByDefault() throws {
        let data = Data(archiveSearch.utf8)
        let open = try InternetArchiveSource.parseSearch(data, openLicenseOnly: true)
        XCTAssertEqual(open.map(\.externalID), ["cc-album", "book_librivox"])
        XCTAssertEqual(open[0].license, "CC BY-SA 4.0")
        XCTAssertEqual(open[0].artist, "Alice")
        XCTAssertEqual(open[1].license, "Public Domain")
        XCTAssertTrue(open.allSatisfy { $0.isCollection == true && $0.sourceID == InternetArchiveSource.sourceID })

        let all = try InternetArchiveSource.parseSearch(data, openLicenseOnly: false)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all[0].pageURL?.absoluteString, "https://archive.org/details/cc-album")
    }

    func testArchiveFilesPickBestFormatPerTrackInOrder() throws {
        let tracks = try InternetArchiveSource.parseFiles(Data(archiveMetadata.utf8), identifier: "album1")
        XCTAssertEqual(tracks.map(\.title), ["01 Intro", "Second", "03"])
        XCTAssertEqual(tracks[0].duration, 65.5, accuracy: 0.001)
        XCTAssertEqual(tracks[1].duration, 185, accuracy: 0.001)
        XCTAssertEqual(tracks[0].remoteURL?.absoluteString, "https://archive.org/download/album1/01%20Intro.mp3")
        XCTAssertEqual(tracks[2].remoteURL?.absoluteString, "https://archive.org/download/album1/sub%20dir/03.mp3")
        XCTAssertTrue(tracks.allSatisfy { $0.license == "CC BY 3.0" && $0.artist == "Alice" && $0.isCollection == nil })
    }

    func testArchiveFormatRanksAndLengthParsing() {
        XCTAssertEqual(InternetArchiveSource.formatRank("VBR MP3"), 0)
        XCTAssertEqual(InternetArchiveSource.formatRank("128Kbps MP3"), 1)
        XCTAssertEqual(InternetArchiveSource.formatRank("Flac"), 3)
        XCTAssertNil(InternetArchiveSource.formatRank("Ogg Vorbis"))
        XCTAssertNil(InternetArchiveSource.formatRank("JPEG"))
        XCTAssertEqual(InternetArchiveSource.parseLength("3:05"), 185)
        XCTAssertEqual(InternetArchiveSource.parseLength("1:02:03"), 3_723)
        XCTAssertEqual(InternetArchiveSource.parseLength("12.5"), 12.5)
        XCTAssertEqual(InternetArchiveSource.parseLength(nil), 0)
    }

    func testArchiveBadJSONThrows() {
        XCTAssertThrowsError(try InternetArchiveSource.parseSearch(Data("oops".utf8), openLicenseOnly: true))
        XCTAssertThrowsError(try InternetArchiveSource.parseFiles(Data("[]".utf8), identifier: "x"))
    }

    func testArchiveSearchAndChildrenEndToEndWithFakeNetwork() async throws {
        let search = archiveSearch, meta = archiveMetadata
        let fetcher = FakeFetcher { url in
            if url.absoluteString.contains("advancedsearch.php") { return Data(search.utf8) }
            if url.absoluteString.contains("/metadata/cc-album") { return Data(meta.utf8) }
            return nil
        }
        let cache = DownloadCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let source = InternetArchiveSource(fetcher: fetcher, cache: cache)
        let items = try await source.search(query: "album")
        XCTAssertEqual(items.count, 2)
        let tracks = try await source.children(of: items[0])
        XCTAssertEqual(tracks.count, 3)
        XCTAssertEqual(tracks[0].externalID, "cc-album")

        let empty = Track(title: "x", sourceID: InternetArchiveSource.sourceID, externalID: "missing")
        do {
            _ = try await source.children(of: empty)
            XCTFail("ควรผิดพลาด")
        } catch { /* fetcher คืน nil → badResponse */ }
    }

    // MARK: Jamendo

    func testJamendoParsing() throws {
        let tracks = try JamendoSource.parse(Data(jamendoOK.utf8))
        XCTAssertEqual(tracks.count, 2, "รายการที่ไม่มีลิงก์ audio ต้องถูกข้าม")
        XCTAssertEqual(tracks[0].title, "Song A")
        XCTAssertEqual(tracks[0].duration, 180)
        XCTAssertEqual(tracks[0].license, "CC BY-NC-SA 3.0")
        XCTAssertEqual(tracks[0].allowsOffline, true)
        XCTAssertEqual(tracks[0].pageURL?.absoluteString, "https://www.jamendo.com/track/1")
        XCTAssertEqual(tracks[1].externalID, "2")
        XCTAssertEqual(tracks[1].duration, 95)
        XCTAssertEqual(tracks[1].allowsOffline, false)
        XCTAssertNil(tracks[1].license)
    }

    func testJamendoRejectsNonHTTPSAudio() throws {
        let json = #"{"headers":{"status":"success","code":0},"results":[{"id":"9","name":"Insecure","audio":"http://x.example/a.mp3"}]}"#
        XCTAssertTrue(try JamendoSource.parse(Data(json.utf8)).isEmpty)
    }

    func testJamendoAPIErrorIsSurfaced() {
        let json = #"{"headers":{"status":"failed","code":5,"error_message":"invalid client_id"},"results":[]}"#
        XCTAssertThrowsError(try JamendoSource.parse(Data(json.utf8))) { error in
            guard case CatalogError.api(let message) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(message, "invalid client_id")
        }
        XCTAssertThrowsError(try JamendoSource.parse(Data("nope".utf8)))
    }

    func testJamendoSearchURL() throws {
        let url = try XCTUnwrap(JamendoSource.searchURL(query: "hello world", clientID: "abc123"))
        let text = url.absoluteString
        XCTAssertTrue(text.hasPrefix("https://api.jamendo.com/v3.0/tracks/?"))
        XCTAssertTrue(text.contains("client_id=abc123"))
        XCTAssertTrue(text.contains("format=json"))
        XCTAssertTrue(text.contains("search=hello%20world"))
    }

    func testJamendoRequiresClientID() async throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let credentials = JamendoCredentials(defaults: defaults)
        let cache = DownloadCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let jamendoJSON = jamendoOK
        let source = JamendoSource(fetcher: FakeFetcher { _ in Data(jamendoJSON.utf8) }, cache: cache, credentials: credentials)

        do {
            _ = try await source.search(query: "x")
            XCTFail("ควรผิดพลาด")
        } catch CatalogError.missingCredentials { /* ผ่าน */ }

        credentials.clientID = "  myid  "
        XCTAssertEqual(credentials.clientID, "myid")
        XCTAssertEqual(JamendoCredentials(defaults: defaults).clientID, "myid", "ต้องจำค่าข้ามการเปิดแอพ")
        let found = try await source.search(query: "x")
        XCTAssertEqual(found.count, 2)
    }

    // MARK: ลิงก์ตรง / Track

    func testDirectURLTrackCreation() throws {
        let t = try DirectURLSource.makeTrack(from: "https://cdn.example.com/a/My%20Song.mp3")
        XCTAssertEqual(t.title, "My Song")
        XCTAssertEqual(t.sourceID, DirectURLSource.sourceID)
        XCTAssertEqual(t.remoteURL?.host, "cdn.example.com")
        XCTAssertTrue(t.isRemote)

        XCTAssertThrowsError(try DirectURLSource.makeTrack(from: "http://cdn.example.com/a.mp3"))
        XCTAssertThrowsError(try DirectURLSource.makeTrack(from: "https://cdn.example.com/live.m3u8"))
        XCTAssertThrowsError(try DirectURLSource.makeTrack(from: "hello"))
    }

    func testDirectSourceSearchTreatsQueryAsURL() async throws {
        let cache = DownloadCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let source = DirectURLSource(cache: cache)
        let hit = try await source.search(query: "https://example.com/x.mp3")
        let miss = try await source.search(query: "just words")
        XCTAssertEqual(hit.count, 1)
        XCTAssertTrue(miss.isEmpty)
    }

    func testTrackBackwardCompatibleCodable() throws {
        let old = #"{"id":"11111111-1111-1111-1111-111111111111","title":"Old","artist":"","duration":10,"sourceID":"local"}"#
        let decoded = try JSONDecoder().decode(Track.self, from: Data(old.utf8))
        XCTAssertNil(decoded.externalID)
        XCTAssertNil(decoded.license)
        XCTAssertFalse(decoded.isRemote)

        let new = Track(title: "N", sourceID: "jamendo", remoteURL: URL(string: "https://x.example/a"),
                        externalID: "7", license: "CC BY 4.0", pageURL: URL(string: "https://x.example"),
                        isCollection: false, allowsOffline: false)
        let again = try JSONDecoder().decode(Track.self, from: try JSONEncoder().encode(new))
        XCTAssertEqual(again, new)
        XCTAssertTrue(again.isRemote)
    }
}
