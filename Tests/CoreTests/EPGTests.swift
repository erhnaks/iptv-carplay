import CryptoKit
import Foundation
import SQLite3
import XCTest
@testable import HarborCore

final class EPGTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = Data(repeating: 7, count: 32)
    private func connection(_ account: String = "demo") -> PlaylistConnection {
        PlaylistConnection(url: URL(string: "https://example.com/panel")!, xtream: XtreamLogin(username: account, password: "fixture+p&ss"))
    }
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private func guide(_ title: String = "Current fixture") -> XMLTVParseResult {
        let programmes = [(-600.0, 600.0, title), (600, 1200, "Next fixture"), (1200, 1800, "Later fixture")].enumerated().map { i, item in
            XMLTVProgramme(id: "fixture-\(i)", channelID: "news.uk", title: item.2,
                startsAt: now.addingTimeInterval(item.0), endsAt: now.addingTimeInterval(item.1),
                rawStart: "raw-\(i)", rawStop: "raw-end-\(i)")
        }
        return XMLTVParseResult(channels: [.init(id: "news.uk", displayNames: ["News UK"])], programmes: programmes)
    }

    func testNowNextKeepsSourceTiesOverlapsBoundariesAndLargeBatches() throws {
        let store = try EPGStore(url: folder().appendingPathComponent("guide.sqlite"), keyData: key)
        let programmes = [(0.0, 100.0, "At boundary first"), (-300, -1, "Expired"),
            (-100, 50, "Earlier overlapping current"), (-100, 200, "Same start later source"),
            (100, 200, "Next first"), (100, 150, "Next same start later source"), (-500, 0, "Ends now")]
        var fixture = XMLTVParseResult()
        for channel in 0..<105 {
            let id = "c\(channel)"
            fixture.channels.append(.init(id: id))
            for (ordinal, row) in programmes.enumerated() {
                fixture.programmes.append(.init(id: "\(id)-\(ordinal)", channelID: id, title: row.2,
                    startsAt: now.addingTimeInterval(row.0), endsAt: now.addingTimeInterval(row.1), rawStart: "start", rawStop: "end"))
            }
        }
        fixture.channels += [.init(id: "future"), .init(id: "past")]
        fixture.programmes += [
            .init(id: "future", channelID: "future", title: "Future only", startsAt: now.addingTimeInterval(10), endsAt: now.addingTimeInterval(20), rawStart: "start", rawStop: "end"),
            .init(id: "past", channelID: "past", title: "Past only", startsAt: now.addingTimeInterval(-20), endsAt: now, rawStart: "start", rawStop: "end")]
        let snapshot = try store.save(fixture, connection: connection())
        let result = try store.programmes(Set(fixture.channels.map(\.id) + ["missing"]), snapshot: snapshot, at: now)
        for channel in 0..<105 {
            XCTAssertEqual(result["c\(channel)"]?.current?.title, "Earlier overlapping current")
            XCTAssertEqual(result["c\(channel)"]?.next?.title, "Next first")
        }
        XCTAssertNil(result["future"]?.current)
        XCTAssertEqual(result["future"]?.next?.title, "Future only")
        XCTAssertNil(result["past"])
        XCTAssertNil(result["missing"])
        let boundary = try store.programmes(["c0"], snapshot: snapshot, at: now.addingTimeInterval(100))
        XCTAssertEqual(boundary["c0"]?.current?.title, "Same start later source")
        XCTAssertNil(boundary["c0"]?.next)
    }

    func testNowNextQuerySkipsFuturePayloadsWithBoundedSQLiteWork() throws {
        let url = try folder().appendingPathComponent("guide.sqlite")
        let store = try EPGStore(url: url, keyData: key)
        let snapshot = try store.save(guide(), connection: connection())
        let db = try CatalogDatabase(url: url, maximumBytes: 256 * 1024 * 1024)
        let channel = try db.statement("SELECT channel FROM programmes LIMIT 1") { statement in
            _ = try db.step(statement)
            return CatalogDatabase.string(statement, 0)
        }
        // These unselected future payloads intentionally cannot be decrypted.
        try db.execute("""
            WITH RECURSIVE sequence(n) AS (VALUES(10) UNION ALL SELECT n+1 FROM sequence WHERE n<2010)
            INSERT INTO programmes SELECT ?,n,?,?+n*3600,?+(n+1)*3600,x'00' FROM sequence
            """, [.text(snapshot.generation), .text(channel), .real(now.timeIntervalSince1970), .real(now.timeIntervalSince1970)])
        let result = try store.programmes(["news.uk"], snapshot: snapshot, at: now)
        XCTAssertEqual(result["news.uk"]?.current?.title, "Current fixture")
        XCTAssertEqual(result["news.uk"]?.next?.title, "Next fixture")
        let work = try db.statement(EPGStore.programmeQuery(count: 1)) { statement in
            let time = CatalogValue.real(now.timeIntervalSince1970)
            try db.bind([.text(channel), .text(snapshot.generation), time, time,
                         .text(snapshot.generation), time, time, .text(snapshot.generation)], to: statement)
            var count = 0
            while try db.step(statement) { count += 1 }
            XCTAssertEqual(count, 2)
            return sqlite3_stmt_status(statement, SQLITE_STMTSTATUS_VM_STEP, 0)
        }
        XCTAssertLessThan(work, 1000, "Two ordinal seeks must not rank thousands of future records")
    }


    func testGzipAndDecompressionBound() throws {
        let file = try folder().appendingPathComponent("guide.gz")
        try Data(base64Encoded: "H4sIAAAAAAAC/7MpKbOzSc5IzMtLzVHITLFVSsusKCktSlXSt7PRB8oBAJz0PPUgAAAA")!.write(to: file)
        let output = try EPGDownload.expandedFile(file)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(try String(contentsOf: output), "<tv><channel id=\"fixture\"/></tv>")
        XCTAssertThrowsError(try EPGDownload.expandedFile(file, maximumBytes: 5))
        try Data([0x1f, 0x8b, 0x00]).write(to: file)
        XCTAssertThrowsError(try EPGDownload.expandedFile(file))
    }

    func testLargeGuideAndBatchedLookup() throws {
        let folder = try folder()
        let file = folder.appendingPathComponent("large.xml")
        let count = 2_000
        let channels = (0..<count).map { "<channel id=\"id-\($0)\"><display-name>Channel \($0)</display-name></channel>" }.joined()
        let programmes = (0..<count).map { i in
            (0..<10).map { hour in
                "<programme channel=\"id-\(i)\" start=\"20261201\(String(format: "%02d", hour))0000 +0000\" stop=\"20261201\(String(format: "%02d", hour + 1))0000 +0000\"><title>Fixture \(hour)</title></programme>"
            }.joined()
        }.joined()
        try Data(("<tv>" + channels + programmes + "</tv>").utf8).write(to: file)
        let start = Date()
        let parsed = XMLTVGuideNormalizer.normalize(XMLTVParser.parse(contentsOf: file))
        XCTAssertTrue(parsed.isStructurallyValid)
        XCTAssertEqual(parsed.channels.count, count)
        XCTAssertEqual(parsed.programmes.count, count * 10)
        let parsedAt = Date()
        let store = try EPGStore(url: folder.appendingPathComponent("large.sqlite"), keyData: key)
        let snapshot = try store.save(parsed, connection: connection())
        let savedAt = Date()
        let time = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-01T04:30:00Z"))
        let result = try store.programmes(Set((0..<100).map { "id-\($0)" }), snapshot: snapshot, at: time)
        XCTAssertEqual(result.count, 100)
        XCTAssertTrue(result.values.allSatisfy { $0.current?.title == "Fixture 4" && $0.next?.title == "Fixture 5" })
        print("Synthetic desktop EPG: channels=\(count) programmes=\(count * 10) parse=\(parsedAt.timeIntervalSince(start))s save=\(savedAt.timeIntervalSince(parsedAt))s batch100=\(Date().timeIntervalSince(savedAt))s")
    }

    func testGzipAcrossOutputChunksAndTruncation() throws {
        let file = try folder().appendingPathComponent("large.gz")
        let fixture = Data(base64Encoded: "H4sIAAAAAAAC/+3BgQAAAADDINb5S5zgBlUBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAHANkHhvAEQACAA==")!
        try fixture.write(to: file)
        let output = try EPGDownload.expandedFile(file)
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(try Data(contentsOf: output), Data(repeating: 97, count: 128 * 1024 + 17))
        try fixture.dropLast(3).write(to: file)
        XCTAssertThrowsError(try EPGDownload.expandedFile(file))
    }

    func testMalformedDocumentCannotHideBehindWarningCap() {
        let badRows = String(repeating: "<programme/>", count: 300)
        let result = XMLTVParser.parse("<tv><channel id=\"a\"/>" + badRows + "<channel")
        XCTAssertFalse(result.isStructurallyValid)
        XCTAssertLessThanOrEqual(result.warnings.count, 256)
        XCTAssertTrue(result.warnings.contains { $0.reason == .parserError })
    }

    func testSourcePriorityAndExactXtreamEncoding() throws {
        let c = connection("demo+user")
        let supplied = "https://guide.example.com/file.xml?token=fixture%2Btoken"
        XCTAssertEqual(EPGSource.url(connection: c, headers: ["URL-TVG": supplied])?.absoluteString, supplied)
        XCTAssertEqual(EPGSource.url(connection: c, headers: ["x-tvg-url": supplied])?.absoluteString, supplied)
        let url = try XCTUnwrap(EPGSource.url(connection: c, headers: [:]))
        XCTAssertEqual(url.path, "/panel/xmltv.php")
        XCTAssertTrue(url.absoluteString.contains("username=demo%2Buser"))
        XCTAssertTrue(url.absoluteString.contains("password=fixture%2Bp%26ss"))
        XCTAssertNil(EPGSource.url(connection: PlaylistConnection(url: URL(string: "https://example.com/list.m3u")!), headers: ["url-tvg": "file:///private/fixture.xml"]))
    }

    func testCandidateUsesEPGIdentifierNotXtreamStreamID() throws {
        let channel = Channel(id: 3, name: "Display", group: nil, url: nil,
            provider: ProviderRecord(id: "9876", order: 3, metadata: ProviderFields.metadata(["EPG_CHANNEL_ID": 12345])))
        XCTAssertEqual(EPGSource.candidate(channel, xtream: true).tvgID, "12345")
        let missing = Channel(id: 4, name: "Display", group: nil, url: nil, provider: ProviderRecord(id: "9876", order: 4))
        XCTAssertNil(EPGSource.candidate(missing, xtream: true).tvgID)
        let m3u = Channel(id: 5, name: "Display", group: nil, url: nil, provider: ProviderRecord(order: 5,
            metadata: ProviderFields.metadata(["attributes": ["TVG-ID": "Original.ID", "tvg_name": "Provider name"]])))
        XCTAssertEqual(EPGSource.candidate(m3u, xtream: false).tvgID, "Original.ID")
        XCTAssertEqual(EPGSource.candidate(m3u, xtream: false).tvgName, "Provider name")
    }

    func testEncryptedPersistenceIsolationAndIndependentReplacement() throws {
        let url = try folder().appendingPathComponent("guide.sqlite")
        let store = try EPGStore(url: url, keyData: key)
        let first = try store.save(guide(), connection: connection(), at: now)
        let second = try store.save(guide("Other account"), connection: connection("other"), at: now)
        let reopened = try EPGStore(url: url, keyData: key)
        let snapshot = try XCTUnwrap(reopened.snapshot(connection()))
        XCTAssertEqual(snapshot.generation, first.generation)
        XCTAssertNotEqual(first.generation, second.generation)
        let values = try reopened.programmes(["news.uk"], snapshot: snapshot, at: now)
        XCTAssertEqual(values["news.uk"]?.current?.title, "Current fixture")
        XCTAssertEqual(values["news.uk"]?.next?.title, "Next fixture")
        XCTAssertEqual(try reopened.programmes(["news.uk"], snapshot: snapshot, at: now.addingTimeInterval(600))["news.uk"]?.current?.title, "Next fixture")
        XCTAssertFalse(String(decoding: try Data(contentsOf: url), as: UTF8.self).contains("Current fixture"))
        XCTAssertThrowsError(try store.save(XMLTVParseResult(), connection: connection()))
        XCTAssertEqual(try store.snapshot(connection())?.generation, first.generation)
        try store.remove(connection())
        XCTAssertNil(try store.snapshot(connection()))
        XCTAssertNotNil(try store.snapshot(connection("other")))
    }

    func testCapacityFailureRetainsOldGuide() throws {
        let store = try EPGStore(url: folder().appendingPathComponent("guide.sqlite"), keyData: key, maximumBytes: 128 * 1024)
        let original = try store.save(guide(), connection: connection(), at: now)
        var large = guide()
        large.programmes[0].description = String(repeating: "large fixture ", count: 40_000)
        XCTAssertThrowsError(try store.save(large, connection: connection()))
        XCTAssertEqual(try store.snapshot(connection())?.generation, original.generation)
    }

    func testDuplicateAndCaseAmbiguousGuideReferences() {
        var input = guide()
        input.channels += [.init(id: "news.uk", displayNames: ["Alias"]), .init(id: "NEWS.UK", displayNames: ["Other"])]
        input.programmes[0].channelID = "News.Uk"
        let normalized = XMLTVGuideNormalizer.normalize(input)
        XCTAssertEqual(normalized.channels.count, 2)
        XCTAssertEqual(normalized.channels[0].displayNames, ["News UK", "Alias"])
        XCTAssertEqual(normalized.programmes.count, 2)
        var conflict = guide()
        var duplicate = conflict.programmes[0]
        duplicate.title = "Conflicting title"
        conflict.programmes.append(duplicate)
        XCTAssertEqual(XMLTVGuideNormalizer.normalize(conflict).programmes.count, 2)
    }

    func testFreshnessAndWindowFiltering() throws {
        let snapshot = EPGSnapshot(generation: "fixture", savedAt: now, channels: [])
        XCTAssertTrue(snapshot.isFresh(at: now.addingTimeInterval(3599)))
        XCTAssertFalse(snapshot.isFresh(at: now.addingTimeInterval(6 * 3600)))
        XCTAssertFalse(snapshot.isFresh(at: now.addingTimeInterval(-1)))
        let file = try folder().appendingPathComponent("guide.xml")
        try Data("<tv><channel id=\"a\"/><programme channel=\"a\" start=\"20261201100000 +0000\" stop=\"20261201110000 +0000\"><title>Past</title></programme></tv>".utf8).write(to: file)
        XCTAssertEqual(XMLTVParser.parse(contentsOf: file).programmes.count, 1)
        XCTAssertEqual(XMLTVParser.parse(contentsOf: file, window: DateInterval(start: .distantFuture, duration: 60)).programmes.count, 0)
        XCTAssertFalse(XMLTVParser.parse("<html>Not a guide</html>").isStructurallyValid)
        XCTAssertFalse(XMLTVParser.parse("<tv><channel").isStructurallyValid)
    }

    func testCoalescedRefreshAndCancellationRetainSnapshot() async throws {
        let store = try EPGStore(url: folder().appendingPathComponent("guide.sqlite"), keyData: key)
        let old = try store.save(guide(), connection: connection(), at: now)
        let fixture = guide("Refreshed")
        let counter = EPGCounter()
        let repository = EPGRepository(store: store, loader: { _ in
            await counter.hit()
            try await Task.sleep(for: .milliseconds(50))
            return fixture
        })
        let c = connection()
        let url = URL(string: "https://example.com/fixture.xml")!
        async let first = repository.refresh(c, url: url)
        async let second = repository.refresh(c, url: url)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a.generation, b.generation)
        XCTAssertNotEqual(a.generation, old.generation)
        let hits = await counter.value
        XCTAssertEqual(hits, 1)
        let task = Task { try await repository.refresh(c, url: url) }
        try await Task.sleep(for: .milliseconds(10))
        try await repository.cancel(c)
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch {}
        let cached = try await repository.cached(c)
        XCTAssertEqual(cached?.generation, a.generation)
        try await repository.remove(c)
        let removed = try await repository.cached(c)
        XCTAssertNil(removed)
    }

    func testRepositoryMatchingLeavesAmbiguousNamesUnmatched() async throws {
        let store = try EPGStore(url: folder().appendingPathComponent("guide.sqlite"), keyData: key)
        var fixture = guide()
        fixture.channels.append(.init(id: "other.uk", displayNames: ["News UK"]))
        _ = try store.save(fixture, connection: connection(), at: now)
        let repository = EPGRepository(store: store)
        let exact = Channel(id: 9, name: "No name match", group: nil, url: nil,
            provider: ProviderRecord(order: 9, metadata: ProviderFields.metadata(["epg_channel_id": "news.uk"])))
        let ambiguous = Channel(id: 10, name: "News UK", group: nil, url: nil)
        let result = try await repository.programmes(for: [exact, ambiguous], connection: connection(), at: now)
        XCTAssertEqual(result[9]?.current?.title, "Current fixture")
        XCTAssertNil(result[10])
    }
}

private actor EPGCounter {
    var value = 0
    func hit() { value += 1 }
}
