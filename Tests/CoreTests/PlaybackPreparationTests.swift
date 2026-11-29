import XCTest
@testable import HarborCore

final class PlaybackPreparationTests: XCTestCase {
    func testCompatibleAVCAndAACNeedNoEncoding() {
        XCTAssertEqual(StreamCodecProfile(video: "h264", audio: ["mp4a"]).preparation, .repackage)
        XCTAssertEqual(StreamCodecProfile(video: "avc1", audio: []).preparation, .repackage)
    }

    func testPCMAndSurroundAudioKeepAVCVideo() {
        for audio in ["s16l", "a52", "eac3", "dts", "unknown"] {
            XCTAssertEqual(StreamCodecProfile(video: "h264", audio: [audio]).preparation, .audioOnly)
        }
    }

    func testNonAVCVideoRequiresEncodingForTransportStreamHLS() {
        for video in ["hevc", "mp4v", "vp09", "unknown"] {
            XCTAssertEqual(StreamCodecProfile(video: video, audio: ["mp4a"]).preparation, .convert)
        }
    }

    func testPMTSelectionDoesNotDependOnFileSuffix() {
        XCTAssertEqual(StreamCodecProfile.transport(video: 0x1b, streams: [0x1b, 0x0f])?.preparation, .repackage)
        XCTAssertEqual(StreamCodecProfile.transport(video: 0x1b, streams: [0x1b, 0x81])?.preparation, .audioOnly)
        XCTAssertEqual(StreamCodecProfile.transport(video: 0x1b, streams: [0x1b, 0x06])?.preparation, .audioOnly)
        XCTAssertEqual(StreamCodecProfile.transport(video: 0x24, streams: [0x24, 0x0f])?.preparation, .convert)
        XCTAssertNil(StreamCodecProfile.transport(video: nil, streams: []))
        XCTAssertEqual(StreamCodecProfile.fourCC(0x34363268), "h264")
        XCTAssertEqual(StreamCodecProfile.fourCC(0x20323561), "a52")
    }

    func testNativeFailureAdvancesOnlyOnceThroughEachPreparation() {
        var plan = AutomaticPlaybackPlan(nativeAvailable: true)
        XCTAssertEqual(plan.current, .native)
        XCTAssertEqual(plan.failed(), .repackage)
        XCTAssertEqual(plan.failed(), .audioOnly)
        XCTAssertEqual(plan.failed(), .convert)
        XCTAssertNil(plan.failed())
        XCTAssertEqual(plan.attempts, [.native, .repackage, .audioOnly, .convert])
    }

    func testCodecDiscoverySkipsUnneededEncodingAndNeverDowngrades() {
        var plan = AutomaticPlaybackPlan(nativeAvailable: false)
        XCTAssertNil(plan.inspect(.init(video: "h264", audio: ["mp4a"])))
        XCTAssertEqual(plan.inspect(.init(video: "h264", audio: ["s16l"])), .audioOnly)
        XCTAssertNil(plan.inspect(.init(video: "h264", audio: ["mp4a"])))
        XCTAssertEqual(plan.inspect(.init(video: "hevc", audio: ["mp4a"])), .convert)
        XCTAssertNil(plan.inspect(.init(video: "h264", audio: ["s16l"])))
    }

    func testSourceFailureDoesNotTriggerCostlyCodecRetries() {
        var plan = AutomaticPlaybackPlan(nativeAvailable: false)
        XCTAssertNil(plan.failed(sourceFailure: true))
        XCTAssertEqual(plan.attempts, [.repackage])
        XCTAssertEqual(plan.failed(incompatibleVideo: true), .convert)
    }

    func testPlaybackFailureDoesNotRestartMovieAtBeginning() {
        var plan = AutomaticPlaybackPlan(nativeAvailable: true)
        plan.markPlaying()
        XCTAssertNil(plan.failed())
        XCTAssertNil(plan.inspect(.init(video: "vp09", audio: ["mp4a"])))
        XCTAssertEqual(plan.attempts, [.native])
    }

    func testEarlyExternalPlayingSignalStillAllowsFallback() {
        var progress = PlaybackStartupProgress()
        var plan = AutomaticPlaybackPlan(nativeAvailable: true)
        progress.observe(isPlaying: true, itemReady: false, position: 0)
        progress.observe(isPlaying: true, itemReady: true, position: 0)
        progress.observe(isPlaying: true, itemReady: true, position: 0)
        if progress.hasAdvanced { plan.markPlaying() }
        XCTAssertFalse(progress.hasAdvanced)
        XCTAssertEqual(plan.failed(), .repackage)
    }

    func testOnlyReadyPlayingClockAdvanceCommitsPlayback() {
        var progress = PlaybackStartupProgress()
        var plan = AutomaticPlaybackPlan(nativeAvailable: true)
        progress.observe(isPlaying: true, itemReady: false, position: 8_000)
        progress.observe(isPlaying: false, itemReady: true, position: 8_001)
        progress.observe(isPlaying: true, itemReady: true, position: .nan)
        progress.observe(isPlaying: true, itemReady: true, position: .infinity)
        progress.observe(isPlaying: true, itemReady: true, position: -1)
        progress.observe(isPlaying: true, itemReady: true, position: 8_002)
        XCTAssertFalse(progress.hasAdvanced)
        progress.observe(isPlaying: true, itemReady: true, position: 8_002.01)
        XCTAssertFalse(progress.hasAdvanced)
        progress.observe(isPlaying: true, itemReady: true, position: 8_002.5)
        XCTAssertTrue(progress.hasAdvanced)
        if progress.hasAdvanced { plan.markPlaying() }
        XCTAssertNil(plan.failed())
    }
}
