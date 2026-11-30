import Foundation
import XCTest
@testable import HarborCore

final class ArtworkDiskCacheTests: XCTestCase {
    private func location() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarborArtwork-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func name(_ number: Int) -> String { String(format: "%064x", number) }

    private func make(_ number: Int, in root: URL, time: TimeInterval? = nil) throws {
        let folder = root.appendingPathComponent(name(number))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("synthetic image".utf8).write(to: folder.appendingPathComponent("image"))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time ?? Double(number + 100))], ofItemAtPath: folder.path)
    }

    private func names(in root: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).map(\.lastPathComponent))
    }

    func testProtectedOldAccountAndNewestInactiveAccountsRemain() throws {
        let root = try location()
        for index in 0..<5 { try make(index, in: root) }
        try ArtworkDiskCache.prune(directory: root, protectedScopes: [name(0)])
        XCTAssertEqual(try names(in: root), [name(0), name(3), name(4)])
    }

    func testColdRestartAndDeferredActiveTransferEvictionStayBounded() throws {
        let root = try location()
        for index in 0..<5 { try make(index, in: root) }
        try ArtworkDiskCache.prune(directory: root, protectedScopes: [])
        XCTAssertEqual(try names(in: root), [name(2), name(3), name(4)])
        try make(5, in: root)
        try ArtworkDiskCache.prune(directory: root, protectedScopes: Set((2...5).map(name)))
        XCTAssertEqual(try names(in: root).count, 4, "Active transfers must not lose their account cache")
        try ArtworkDiskCache.prune(directory: root, protectedScopes: [name(5)])
        XCTAssertEqual(try names(in: root), [name(3), name(4), name(5)])
    }

    func testUnrelatedDataAndNonScopeFilesSurviveAndTiesAreDeterministic() throws {
        let parent = try location(), root = parent.appendingPathComponent("ArtworkScopes")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let preference = parent.appendingPathComponent("user-preferences")
        try Data("retained preference".utf8).write(to: preference)
        let unrelated = root.appendingPathComponent("not-an-account")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
        try Data("unrelated".utf8).write(to: root.appendingPathComponent(name(99)))
        for index in 0..<5 { try make(index, in: root, time: 100) }
        try ArtworkDiskCache.prune(directory: root, protectedScopes: [])
        XCTAssertEqual(try names(in: root), [name(2), name(3), name(4), name(99), "not-an-account"])
        XCTAssertEqual(try String(contentsOf: preference, encoding: .utf8), "retained preference")
    }
}
