import XCTest
@testable import HarborCore

final class PlaylistSetupDraftTests: XCTestCase {
    private func saved() -> PlaylistConnection {
        PlaylistConnection(url: URL(string: "https://example.com/panel/%2f/")!,
            xtream: XtreamLogin(username: "demo+user", password: "fixture+password", output: "M3U8"), name: "Saved playlist")
    }

    func testNewDraftRemainsEmptyAndDefaultsToXtream() {
        let draft = PlaylistSetupDraft()
        XCTAssertEqual(draft.source, .xtream)
        XCTAssertTrue(draft.name.isEmpty && draft.input.isEmpty && draft.username.isEmpty && draft.password.isEmpty)
    }

    func testM3UPrefillRetainsExactURLAndSavedName() {
        let original = PlaylistConnection(url: URL(string: "https://example.com/get.php?username=demo&password=fixture%2Bvalue&output=TS")!, name: "My playlist")
        let draft = PlaylistSetupDraft(connection: original)
        XCTAssertEqual(draft.source, .m3u)
        XCTAssertEqual(draft.name, "My playlist")
        XCTAssertEqual(draft.input, original.url.absoluteString)
        XCTAssertTrue(draft.username.isEmpty && draft.password.isEmpty)
    }

    func testXtreamPrefillAndUnchangedSourceKeepRawBaseAndOutput() throws {
        let original = saved()
        let draft = PlaylistSetupDraft(connection: original)
        XCTAssertEqual(draft.source, .xtream)
        XCTAssertEqual(draft.username, original.xtream?.username)
        XCTAssertEqual(draft.password, original.xtream?.password)
        let result = try draft.xtreamConnection(editing: original)
        XCTAssertEqual(result.url.absoluteString, original.url.absoluteString)
        XCTAssertEqual(result.xtream, original.xtream)
        XCTAssertEqual(try PlaylistIdentity.data(for: result), try PlaylistIdentity.data(for: original))
    }

    func testCredentialEditRetainsExplicitOutputAndExactBase() throws {
        let original = saved()
        var draft = PlaylistSetupDraft(connection: original)
        draft.username = "changed+user"
        draft.password = "changed+fixture"
        let result = try draft.xtreamConnection(editing: original)
        XCTAssertEqual(result.url, original.url)
        XCTAssertEqual(result.xtream, XtreamLogin(username: draft.username, password: draft.password, output: "M3U8"))
        XCTAssertNotEqual(try PlaylistIdentity.data(for: result), try PlaylistIdentity.data(for: original))
    }

    func testServerEditKeepsOutputUnlessNewAddressExplicitlySuppliesOne() throws {
        let original = saved()
        var draft = PlaylistSetupDraft(connection: original)
        draft.input = "https://other.example.com/new"
        XCTAssertEqual(try draft.xtreamConnection(editing: original).xtream?.output, "M3U8")
        draft.input += "?output=TS"
        let changed = try draft.xtreamConnection(editing: original)
        XCTAssertEqual(changed.xtream?.output, "TS")
        XCTAssertEqual(changed.url.absoluteString, "https://other.example.com/new")
    }

    func testEditedCredentialsStillRequireValidation() {
        let original = saved()
        var draft = PlaylistSetupDraft(connection: original)
        draft.password = ""
        XCTAssertThrowsError(try draft.xtreamConnection(editing: original)) {
            XCTAssertEqual($0 as? PlaylistError, .missingCredentials)
        }
    }
}
