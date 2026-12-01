import Foundation
import SQLite3
import XCTest
@testable import HarborCore

final class WatchProgressTests: XCTestCase {
    private let key = Data(repeating: 29, count: 32)
    private let connection = PlaylistConnection(url: URL(string: "https://example.invalid/get.php?token=synthetic-secret")!)
    private func location() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WatchProgress-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("progress.sqlite")
    }
    private func item(_ ordinal: Int = 0, id: String = "7", source: String? = nil, kind: ContentKind = .movie,
                      seriesID: String? = nil, container: String = "MKV") -> Channel {
        Channel(id: ordinal, name: "Source title", group: nil, url: URL(string: "https://example.invalid/movie/\(id).MKV"),
                kind: kind, seriesID: seriesID, provider: ProviderRecord(id: id, container: container, originalURL: source, order: ordinal))
    }
    private func request(_ channel: Channel, account: PlaylistConnection? = nil, series: Channel? = nil) -> WatchProgressRequest {
        WatchProgressRequest(channel: channel, connection: account ?? connection, series: series)
    }
    private func value(_ request: WatchProgressRequest, _ position: Double = 42, _ duration: Double = 100) throws -> WatchProgress {
        try XCTUnwrap(WatchProgress.recording(position: position, duration: duration, request: request))
    }
    private func execute(_ sql: String, at url: URL) throws {
        let db = try CatalogDatabase(url: url, maximumBytes: 128 * 1024 * 1024)
        try db.execute(sql)
    }

    func testRestartEncryptedIdentityAndCatalogueReordering() async throws {
        let url = try location(), store = WatchProgressStore(url: url, keyData: key)
        let original = request(item(8, source: "https://example.invalid/movie?token=synthetic-secret"))
        let expected = try value(original)
        try await store.save(expected, for: original)
        var renamed = connection; renamed.name = "Renamed"
        let reordered = request(item(99, source: original.item.source), account: renamed)
        let reopened = WatchProgressStore(url: url, keyData: key)
        let values = try await reopened.load([reordered])
        XCTAssertEqual(values, [expected])
        XCTAssertEqual(values[0]?.resumePosition, 42)
        let data = try Data(contentsOf: url)
        for secret in ["synthetic-secret", "example.invalid", "Source title", "MKV"] {
            XCTAssertNil(data.range(of: Data(secret.utf8)))
        }
    }

    func testAccountKindParentSourceAndContainerIsolation() async throws {
        let store = WatchProgressStore(url: try location(), keyData: key)
        let original = request(item())
        try await store.save(value(original), for: original)
        var other = connection; other.xtream = XtreamLogin(username: "synthetic", password: "different")
        let variants = [request(item(), account: other), request(item(kind: .series)),
                        request(item(source: "https://example.invalid/other")), request(item(container: "mp4")),
                        request(item(kind: .series, seriesID: "7"))]
        let values = try await store.load(variants)
        XCTAssertTrue(values.allSatisfy { $0 == nil })
        let conflicting = request(item(1, source: "https://example.invalid/distinct"))
        try await store.save(value(conflicting, 25), for: conflicting)
        let distinct = try await store.load([original, conflicting])
        XCTAssertEqual(distinct.compactMap { $0?.position }, [42, 25])
    }

    func testSeriesSummaryAndIndividualEpisodesRemainSeparate() async throws {
        let url = try location(), store = WatchProgressStore(url: url, keyData: key)
        let series = item(id: "show", kind: .series, seriesID: "show")
        let a = request(item(204, id: "epA", kind: .series), series: series)
        let b = request(item(19, id: "epB", kind: .series), series: series)
        try await store.save(value(a, 97), for: a)
        try await store.save(value(b, 30), for: b)
        let reopened = WatchProgressStore(url: url, keyData: key)
        let values = try await reopened.load([request(series), a, b])
        XCTAssertEqual(values[0], values[2])
        XCTAssertEqual(values[0]?.ordinal, 19)
        XCTAssertEqual(values[1]?.completed, true)
        XCTAssertEqual(values[1]?.resumePosition, 97)
        XCTAssertEqual(values[2]?.resumePosition, 30)
    }

    func testFiniteClockCompletionAndRewatchPolicy() throws {
        let request = request(item())
        for pair in [(Double.nan, 100.0), (.infinity, 100), (-1, 100), (0, 100), (10, 0), (10, .infinity)] {
            XCTAssertNil(WatchProgress.recording(position: pair.0, duration: pair.1, request: request))
        }
        XCTAssertNil(WatchProgress.recording(position: 42, duration: 100, request: self.request(item(kind: .live))))
        XCTAssertEqual(try value(request, 0.1).resumePosition, 0.1)
        XCTAssertFalse(try value(request, 94.9).completed)
        XCTAssertTrue(try value(request, 95).completed)
        XCTAssertEqual(try value(request, 95).resumePosition, 95, "Watched marking must not discard a saved position")
        XCTAssertNil(try value(request, 100).resumePosition)
        XCTAssertEqual(try value(request, 120).fraction, 1)
        XCTAssertFalse(try value(request, 30).completed, "Rewinding/rewatching creates a resumable position")
    }

    func testFailedSeriesPointerUpdateRollsBackBothRecords() async throws {
        let url = try location(), store = WatchProgressStore(url: url, keyData: key)
        let series = item(id: "show", kind: .series, seriesID: "show")
        let request = request(item(id: "episode", kind: .series), series: series)
        let original = try value(request)
        try await store.save(original, for: request)
        try execute("CREATE TRIGGER fail_pointer BEFORE INSERT ON series BEGIN SELECT RAISE(ABORT,'synthetic'); END", at: url)
        do { try await store.save(value(request, 80), for: request); XCTFail("Expected failure") } catch {}
        let retained = try await store.load([request, self.request(series)])
        XCTAssertEqual(retained, [original, original])
    }

    func testLargeBoundedBatchAndNoHistoryEviction() async throws {
        let store = WatchProgressStore(url: try location(), keyData: key)
        let requests = (0..<1207).map { request(item($0, id: String($0))) }
        for request in [requests[0], requests[600], requests[1206]] { try await store.save(value(request), for: request) }
        let values = try await store.load(requests)
        XCTAssertEqual(values.count, 1207)
        XCTAssertEqual(values.enumerated().compactMap { $0.element == nil ? nil : $0.offset }, [0, 600, 1206])
    }

    func testEpisodeParentAndM3UResourceIsolation() async throws {
        let store = WatchProgressStore(url: try location(), keyData: key)
        let seriesA = item(id: "A", kind: .series, seriesID: "A")
        let seriesB = item(id: "B", kind: .series, seriesID: "B")
        let a = request(item(kind: .series), series: seriesA)
        let b = request(item(kind: .series), series: seriesB)
        try await store.save(value(a), for: a)
        let isolated = try await store.load([a, b, request(seriesB)])
        XCTAssertNotNil(isolated[0]); XCTAssertNil(isolated[1]); XCTAssertNil(isolated[2])
        let m3uA = Channel(id: 0, name: "Same title", group: nil, url: URL(string: "https://example.invalid/one"), kind: .movie)
        let m3uB = Channel(id: 0, name: "Same title", group: nil, url: URL(string: "https://example.invalid/two"), kind: .movie)
        try await store.save(value(request(m3uA)), for: request(m3uA))
        let separate = try await store.load([request(m3uA), request(m3uB)])
        XCTAssertNotNil(separate[0]); XCTAssertNil(separate[1])
    }

    func testBatchLookupUsesPrimaryKeysForHistoryAndSeries() async throws {
        let url = try location(), store = WatchProgressStore(url: url, keyData: key)
        let request = request(item())
        try await store.save(value(request), for: request)
        let db = try CatalogDatabase(url: url, maximumBytes: 128 * 1024 * 1024)
        let plan = try db.statement("EXPLAIN QUERY PLAN " + WatchProgressStore.batchQuery(count: 2)) { statement in
            var lines: [String] = []
            while try db.step(statement) { lines.append(CatalogDatabase.string(statement, 3)) }
            return lines.joined(separator: "\n")
        }
        XCTAssertTrue(plan.contains("SEARCH s USING PRIMARY KEY (scope=? AND item=?)"), plan)
        XCTAssertTrue(plan.contains("SEARCH p USING PRIMARY KEY (scope=? AND item=?)"), plan)
        XCTAssertFalse(plan.contains("SCAN p"), plan)
        XCTAssertFalse(plan.contains("SCAN s"), plan)
        XCTAssertFalse(plan.contains("TEMP B-TREE"), plan)
    }

    func testCancelledCheckpointKeepsCommittedHistory() async throws {
        let store = WatchProgressStore(url: try location(), keyData: key)
        let request = request(item())
        let original = try value(request)
        try await store.save(original, for: request)
        let next = try value(request, 80)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await store.save(next, for: request)
        }
        do { try await task.value; XCTFail("Cancelled write accepted") } catch {}
        let retained = try await store.load([request])
        XCTAssertEqual(retained, [original])
    }

    func testIntentionalSeekToBeginningReplacesResumeButStartupZeroDoesNot() async throws {
        let store = WatchProgressStore(url: try location(), keyData: key)
        let request = request(item())
        try await store.save(value(request, 42), for: request)
        XCTAssertNil(WatchProgress.recording(position: 0, duration: 100, request: request))
        let reset = try XCTUnwrap(WatchProgress.recording(position: 0, duration: 100, request: request, intentionalSeek: true))
        try await store.save(reset, for: request)
        let values = try await store.load([request])
        XCTAssertEqual(values[0]?.position, 0)
        XCTAssertEqual(values[0]?.fraction, 0)
        XCTAssertEqual(values[0]?.completed, false)
        XCTAssertNil(values[0]?.resumePosition)
    }

    func testFutureSchemaAndUnreadableKeyLeaveSavedBytesIntact() async throws {
        let url = try location(), store = WatchProgressStore(url: url, keyData: key)
        let request = request(item())
        try await store.save(value(request), for: request)
        let original = try Data(contentsOf: url)
        let wrongKey = WatchProgressStore(url: url, keyData: Data(repeating: 3, count: 32))
        do { _ = try await wrongKey.load([request]); XCTFail("Wrong key accepted") } catch {}
        XCTAssertEqual(try Data(contentsOf: url), original)
        try execute("PRAGMA user_version=99", at: url)
        let future = try Data(contentsOf: url)
        let reopened = WatchProgressStore(url: url, keyData: key)
        do { _ = try await reopened.load([request]); XCTFail("Future schema accepted") } catch {}
        XCTAssertEqual(try Data(contentsOf: url), future)
    }
}
