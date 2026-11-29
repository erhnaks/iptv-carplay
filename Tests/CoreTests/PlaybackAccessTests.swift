import XCTest
@testable import HarborCore

final class PlaybackAccessTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testUnknownAndRestoredWithoutProDoNotUnlockPlayback() {
        XCTAssertFalse(PlaybackAccess().allowsPlayback(at: now))
        XCTAssertFalse(PlaybackAccess(isEntitled: false, expirationDate: now.addingTimeInterval(3600)).allowsPlayback(at: now))
    }

    func testCancelledButStillPaidSubscriptionWorksUntilExpiry() {
        let paid = PlaybackAccess(isEntitled: true, expirationDate: now.addingTimeInterval(60))
        XCTAssertTrue(paid.allowsPlayback(at: now))
        XCTAssertFalse(paid.allowsPlayback(at: now.addingTimeInterval(60)))
        XCTAssertFalse(paid.allowsPlayback(at: now.addingTimeInterval(61)))
    }

    func testStaleActiveSnapshotCannotUnlockAfterExpiry() {
        XCTAssertFalse(PlaybackAccess(isEntitled: true, expirationDate: now.addingTimeInterval(-1)).allowsPlayback(at: now))
    }

    func testVerifiedNonexpiringEntitlementAllowsPlayback() {
        XCTAssertTrue(PlaybackAccess(isEntitled: true).allowsPlayback(at: now))
    }
}
