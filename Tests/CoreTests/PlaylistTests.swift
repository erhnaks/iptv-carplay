import XCTest
@testable import HarborCore

final class PlaylistTests: XCTestCase {
    let base = URL(string: "https://example.com/lists/channels.m3u?token=private")!

    func testBOMQuotedCommaEscapedQuoteAndRelativeStream() throws {
        let text = "\u{FEFF}#EXTM3U\r\n#EXTINF:-1 tvg-name=\"Fallback\" group-title=\"News, \\\"World\\\"\",Channel, HD\r\n../live/main.m3u8\r\n"
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: base)
        XCTAssertEqual(result.channels.count, 1)
        XCTAssertEqual(result.channels[0].name, "Channel, HD")
        XCTAssertEqual(result.channels[0].group, "News, \"World\"")
        XCTAssertEqual(result.channels[0].url?.absoluteString, "https://example.com/live/main.m3u8")
        XCTAssertEqual(result.warningCount, 0)
    }

    func testUnsafeSchemesStayUnplayableAndSourceRecordsAreRetained() throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 TVG_NAME="Alias" GROUP_TITLE="Sport",
        https://example.com/live?id=1&token=secret
        #EXTINF:-1,Unsafe
        file:///etc/passwd
        #EXTINF:-1,Unsafe 2
        javascript:alert(1)
        """
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: base)
        XCTAssertEqual(result.channels.count, 3)
        XCTAssertEqual(result.channels[0].name, "Alias")
        XCTAssertEqual(result.channels[0].group, "Sport")
        XCTAssertEqual(result.channels[0].url?.query, "id=1&token=secret")
        XCTAssertEqual(result.warningCount, 2)
        XCTAssertNil(result.channels[1].url)
        XCTAssertNil(result.channels[2].url)
    }

    func testHeaderDirectivesCannotSilentlyClaimSupport() throws {
        let text = "#EXTM3U\n#EXTINF:-1,One\n#EXTVLCOPT:http-referrer=https://secret.example\nhttps://example.com/1.ts"
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: base)
        XCTAssertEqual(result.channels.count, 1)
        XCTAssertEqual(result.warningCount, 1)
        let parsed = M3UParser.parse(text)
        XCTAssertNil(parsed.warnings.first?.context)
    }

    func testBrokenMetadataCannotAttachToWrongURL() {
        let result = M3UParser.parse("#EXTM3U\n#EXTINF:-1,Old\n#EXTINF:broken\nhttps://example.com/1\n#EXTINF:-1,Good\nhttps://example.com/2")
        XCTAssertEqual(result.entries.map(\.title), ["", "Good"])
        XCTAssertEqual(result.entries[0].streamURL.absoluteString, "https://example.com/1")
        XCTAssertEqual(result.warningCounts[.malformedExtinf], 1)
        XCTAssertEqual(result.warningCounts[.orphanExtinf], 1)
        XCTAssertEqual(result.warningCounts[.orphanURL], 1)
    }

    func testHLSAndHTMLAreRejectedAsChannelLists() {
        for text in ["#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\nsegment.ts", "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nlow.m3u8"] {
            XCTAssertThrowsError(try PlaylistService.parse(Data(text.utf8), baseURL: base)) {
                XCTAssertEqual($0 as? PlaylistError, .hlsManifest)
            }
        }
        XCTAssertThrowsError(try PlaylistService.parse(Data("<html>Login</html>".utf8), baseURL: base)) {
            XCTAssertEqual($0 as? PlaylistError, .noChannels)
        }
    }

    func testConnectionValidationPreservesProviderQuery() throws {
        let connection = try PlaylistService.connection(from: "  https://example.com/get.php?username=a&password=b&type=m3u_plus  \n")
        XCTAssertEqual(connection.url.query, "username=a&password=b&type=m3u_plus")
        for value in ["file:///tmp/list.m3u", "example.com/list", "https:///", "https://example.com/#fragment"] {
            XCTAssertThrowsError(try PlaylistService.connection(from: value))
        }
    }

    func testNamedConnectionsRoundTripAndExistingSavedConnectionsStillDecode() throws {
        let original = try PlaylistService.connection(from: "https://example.com/list.m3u?token=private")
        let oldData = Data(#"{"url":"https://example.com/list.m3u?token=private"}"#.utf8)
        let existing = try JSONDecoder().decode(PlaylistConnection.self, from: oldData)
        XCTAssertEqual(existing, original)
        XCTAssertEqual(existing.playlistName, "example.com")
        var named = original
        named.name = "My living room"
        let restored = try JSONDecoder().decode(PlaylistConnection.self, from: JSONEncoder().encode(named))
        XCTAssertEqual(restored.playlistName, "My living room")
        XCTAssertEqual(restored.url, original.url)
        // Vehicle-facing host display remains unchanged.
        XCTAssertEqual(restored.displayName, original.displayName)
    }

    func testInvalidEncoding() {
        XCTAssertThrowsError(try PlaylistService.parse(Data([0xFF, 0xFE]), baseURL: base)) {
            XCTAssertEqual($0 as? PlaylistError, .invalidEncoding)
        }
    }

    func testFileStreamingExceedsFormerSizeItemAndLineCaps() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m3u")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data(("\u{FEFF}#EXTM3U\n#" + String(repeating: "x", count: 1_100_000) + "\n").utf8))
        let entry = "#EXTINF:-1 group-title=\"Large\",Channel\nhttps://example.com/live.m3u8?token=" + String(repeating: "a", count: 190) + "\n"
        let block = Data(String(repeating: entry, count: 1_024).utf8)
        for _ in 0..<64 { try handle.write(contentsOf: block) }
        try handle.close()
        XCTAssertGreaterThan(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize!, 12 * 1_024 * 1_024)
        let result = try PlaylistService.parse(contentsOf: file, baseURL: base)
        XCTAssertEqual(result.channels.count, 65_536)
        XCTAssertEqual(result.categories.first?.count, 65_536)
    }

    func testFileStreamingRejectsHLSManifest() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,Segment\nsegment.ts".utf8).write(to: file)
        XCTAssertThrowsError(try PlaylistService.parse(contentsOf: file, baseURL: base)) {
            XCTAssertEqual($0 as? PlaylistError, .hlsManifest)
        }
    }

    func testWarningSamplesAreBounded() {
        let result = M3UParser.parse("#EXTM3U\n" + String(repeating: "https://example.com/orphan\n", count: 400))
        XCTAssertEqual(result.warnings.count, 256)
        XCTAssertEqual(result.warningCounts[.orphanURL], 400)
    }
}
