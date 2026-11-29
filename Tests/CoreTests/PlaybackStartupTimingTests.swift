import XCTest
@testable import HarborCore

final class PlaybackStartupTimingTests: XCTestCase {
    func testSeparatesOpeningKeyframeAndBufferWaits() throws {
        var timing = PlaybackStartupTiming(requestedAt: 100)
        timing.beginAttempt(.repackage, at: 100.2)
        timing.mark(.teardownFinished, at: 100.5)
        timing.mark(.sourceOpenRequested, at: 100.6)
        timing.mark(.inputDataObserved, at: 101)
        timing.mark(.firstMuxedBytes, at: 101.1)
        timing.mark(.firstKeyframe, at: 104.1)
        timing.mark(.firstSegment, at: 106.2)
        timing.mark(.playlistReady, at: 110.7)
        let snapshot = timing.snapshot(at: 111)
        let attempt = try XCTUnwrap(snapshot.attempts.first)
        XCTAssertEqual(attempt.offsetMilliseconds, 200)
        XCTAssertEqual(attempt.phasesMilliseconds["previousStreamCleanup"], 300)
        XCTAssertEqual(attempt.phasesMilliseconds["sourceOpening"], 500)
        XCTAssertEqual(attempt.phasesMilliseconds["inputObservation"], 400)
        XCTAssertEqual(attempt.phasesMilliseconds["keyframeWait"], 3_000)
        XCTAssertEqual(attempt.phasesMilliseconds["firstChunk"], 2_100)
        XCTAssertEqual(attempt.phasesMilliseconds["startupBuffer"], 4_500)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 11_000)
        XCTAssertEqual(snapshot.waitingFor, .playerOpenRequested)
    }

    func testFallbackRetainsTimeSpentInPreviousAttempt() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.native, at: 0)
        timing.mark(.playerOpenRequested, at: 1)
        timing.beginAttempt(.repackage, at: 15)
        timing.mark(.sourceOpenRequested, at: 16)
        timing.mark(.firstMuxedBytes, at: 17)
        let snapshot = timing.snapshot(at: 20)
        XCTAssertEqual(snapshot.attempts.count, 2)
        XCTAssertEqual(snapshot.attempts[0].elapsedMilliseconds, 15_000)
        XCTAssertEqual(snapshot.attempts[0].outcome, "replaced")
        XCTAssertEqual(snapshot.attempts[1].offsetMilliseconds, 15_000)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 20_000)
    }

    func testPlayingWithNoSegmentDeliveryDoesNotCompleteBridgeStartup() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.repackage, at: 0)
        timing.mark(.playerPlaying, at: 1)
        timing.observePlaybackPosition(10, at: 1)
        timing.observePlaybackPosition(11, at: 2)
        XCTAssertEqual(timing.snapshot(at: 15).status, .recording)
        XCTAssertEqual(timing.snapshot(at: 15).elapsedMilliseconds, 15_000)
        timing.mark(.firstSegmentRequested, at: 16)
        timing.mark(.firstSegmentSent, at: 17)
        XCTAssertEqual(timing.snapshot(at: 25).status, .complete)
        XCTAssertEqual(timing.snapshot(at: 25).elapsedMilliseconds, 17_000)
    }

    func testNativePathNeedsClockMovementButNoBridgeHTTPRequests() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.native, at: 0)
        timing.mark(.playerPlaying, at: 1)
        timing.observePlaybackPosition(8_000, at: 1)
        timing.observePlaybackPosition(8_000, at: 2)
        timing.observePlaybackPosition(.nan, at: 3)
        XCTAssertEqual(timing.status, .recording)
        timing.observePlaybackPosition(8_000.5, at: 4)
        XCTAssertEqual(timing.status, .complete)
        XCTAssertEqual(timing.snapshot(at: 10).elapsedMilliseconds, 4_000)
    }

    func testLateCallbacksUseTheirObservedTimestampAndDoNotExtendCompletedStartup() {
        var timing = PlaybackStartupTiming(requestedAt: 100)
        timing.beginAttempt(.native, at: 100)
        timing.mark(.playerPlaying, at: 102)
        timing.observePlaybackPosition(0, at: 102)
        timing.observePlaybackPosition(1, at: 103)
        XCTAssertTrue(timing.mark(.playerReady, at: 101))
        XCTAssertFalse(timing.mark(.playerReady, at: 105))
        XCTAssertFalse(timing.mark(.inputDataObserved, at: 99))
        let snapshot = timing.snapshot(at: 200)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 3_000)
        XCTAssertEqual(snapshot.attempts[0].milestonesMilliseconds["playerReady"], 1_000)
    }

    func testOnlyFirstObservationOfEachMilestoneIsKept() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.audioOnly, at: 0)
        timing.mark(.firstSegment, at: 5)
        timing.mark(.firstKeyframe, at: 3)
        timing.mark(.firstMuxedBytes, at: 1)
        timing.mark(.firstMuxedBytes, at: 9)
        let attempt = timing.snapshot(at: 10).attempts[0]
        XCTAssertEqual(attempt.milestonesMilliseconds["firstMuxedBytes"], 1_000)
        XCTAssertEqual(attempt.phasesMilliseconds["firstChunk"], 2_000)
    }

    func testFailureAndStopRetainPartialDiagnostics() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.convert, at: 1)
        timing.mark(.sourceOpenRequested, at: 2)
        XCTAssertTrue(timing.finish(.failed, at: 6))
        XCTAssertFalse(timing.finish(.stopped, at: 10))
        timing.beginAttempt(.repackage, at: 11)
        let snapshot = timing.snapshot(at: 20)
        XCTAssertEqual(snapshot.status, .failed)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 6_000)
        XCTAssertEqual(snapshot.attempts.count, 1)
        XCTAssertEqual(snapshot.attempts[0].milestonesMilliseconds["sourceOpenRequested"], 1_000)
    }

    func testPausesAreVisibleAndDoNotCountAsClockProgress() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.native, at: 0)
        timing.mark(.playerPlaying, at: 1)
        timing.observePlaybackPosition(0, at: 1)
        timing.setPaused(true, at: 2)
        timing.observePlaybackPosition(1, at: 3)
        XCTAssertEqual(timing.status, .recording)
        XCTAssertEqual(timing.snapshot(at: 5).pausedMilliseconds, 3_000)
        timing.setPaused(false, at: 6)
        timing.observePlaybackPosition(2, at: 7)
        let snapshot = timing.snapshot(at: 20)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 7_000)
        XCTAssertEqual(snapshot.pausedMilliseconds, 4_000)
    }

    func testAddressRecoveryRemainsVisibleAcrossNewProducerAttempt() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.repackage, at: 0)
        timing.mark(.sourceResolutionStarted, at: 1)
        XCTAssertEqual(timing.snapshot(at: 2).waitingFor, .sourceResolutionFinished)
        timing.mark(.sourceResolutionFinished, at: 4)
        timing.beginAttempt(.repackage, at: 4.1)
        XCTAssertEqual(timing.snapshot(at: 5).attempts[0].phasesMilliseconds["sourceResolution"], 3_000)
    }

    func testSnapshotRoundTripsWithoutAbsoluteUptimeOrSourceMetadata() throws {
        var timing = PlaybackStartupTiming(requestedAt: 9_000_000)
        timing.beginAttempt(.repackage, at: 9_000_001)
        timing.mark(.firstMuxedBytes, at: 9_000_002)
        timing.finish(.stopped, at: 9_000_003)
        let data = try JSONEncoder().encode(timing.snapshot(at: 9_000_100))
        let decoded = try JSONDecoder().decode(PlaybackStartupTiming.Snapshot.self, from: data)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(decoded.elapsedMilliseconds, 3_000)
        XCTAssertEqual(decoded.context, .playback)
        XCTAssertEqual(decoded.attempts[0].milestonesMilliseconds["firstMuxedBytes"], 1_000)
        for forbidden in ["9000000", "http://", "https://", "sourceURL", "username", "password", "hostname", "title"] {
            XCTAssertFalse(text.contains(forbidden))
        }
    }

    func testShortPlaybackEndingBeforeClockObservationDoesNotLeaveTimerRunning() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.native, at: 0)
        timing.mark(.playerPlaying, at: 1)
        timing.observePlaybackPosition(0, at: 1)
        timing.finish(.ended, at: 1.5)
        let snapshot = timing.snapshot(at: 100)
        XCTAssertEqual(snapshot.status, .ended)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 1_500)
        XCTAssertNil(snapshot.waitingFor)
    }

    func testDelayedDeliveryCallbackDoesNotIncludeLaterSampleInCompletedStartup() {
        var timing = PlaybackStartupTiming(requestedAt: 0)
        timing.beginAttempt(.repackage, at: 0)
        timing.mark(.playerPlaying, at: 1)
        timing.observePlaybackPosition(0, at: 1)
        timing.observePlaybackPosition(1, at: 2)
        timing.mark(.inputDataObserved, at: 8)
        timing.mark(.firstSegmentSent, at: 4)
        let snapshot = timing.snapshot(at: 10)
        XCTAssertEqual(snapshot.elapsedMilliseconds, 4_000)
        XCTAssertNil(snapshot.attempts[0].milestonesMilliseconds["inputDataObserved"])
    }
}
