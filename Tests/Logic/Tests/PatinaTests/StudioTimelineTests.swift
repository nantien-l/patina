import Foundation
import Testing
@testable import patina

@Suite("StudioTimeline Tests") struct StudioTimelineTests {
    private func draft(_ taps: [Double], shiftMs: Double = 0) -> StudioDraft {
        var draft = StudioDraft()
        draft.taps = taps
        draft.shiftMs = shiftMs
        return draft
    }

    @Test func recordingUsesTheMomentOfTheTap() {
        let shifted = draft([1, 2, 3], shiftMs: 200)
        #expect(StudioTimeline(draft: shifted, duration: 60, isRecording: true).marks.map(\.time) == [1, 2, 3])
        #expect(StudioTimeline(draft: shifted, duration: 60, isRecording: false).marks.map(\.time) == [1.2, 2.2, 3.2])
    }

    @Test func previewMarksMatchTheClicksHeard() throws {
        let source = draft([0.1, 0.6, 1.1], shiftMs: -300)
        let map = try #require(source.makeMap(duration: 5))
        #expect(StudioTimeline(draft: source, duration: 5, isRecording: false).marks.map(\.time) == map.beats)
    }

    @Test func currentBeatChangesOnTheBeat() {
        let timeline = StudioTimeline(draft: draft([1, 2, 3]), duration: 60, isRecording: false)
        #expect(timeline.currentMark(at: 0.99) == nil)
        #expect(timeline.currentMark(at: 1)?.index == 0)
        #expect(timeline.currentMark(at: 2.99)?.index == 1)
        #expect(timeline.currentMark(at: 59)?.index == 2)
    }

    @Test func windowStaysInsideTheTrack() {
        let timeline = StudioTimeline(draft: draft([]), duration: 60, isRecording: false)
        #expect(timeline.start(following: 1) == 0)
        #expect(timeline.start(centeredOn: 30) == 26)
        #expect(timeline.start(centeredOn: 60) == 52)
        #expect(timeline.start(following: 60) == 52)
        let short = StudioTimeline(draft: draft([]), duration: 3, isRecording: false)
        #expect(short.span == 3)
        #expect(short.start(centeredOn: 2) == 0)
    }

    @Test func tappingPicksTheNearestMark() {
        let timeline = StudioTimeline(draft: draft([1, 1.2, 20]), duration: 60, isRecording: true)
        #expect(timeline.nearestMark(to: 1.13, tolerance: 0.5)?.index == 1)
        #expect(timeline.nearestMark(to: 10, tolerance: 0.5) == nil)
        #expect(timeline.visibleMarks(from: 0).map(\.index) == [0, 1])
    }

    @Test func deletingWhileRecordingKeepsLaterTapsInOrder() {
        var source = draft([1, 1.3, 2])
        let deleted = source.deleteBeat(at: 1)
        #expect(deleted)
        source.record(3, duration: 60)
        #expect(StudioTimeline(draft: source, duration: 60, isRecording: true).marks
            == [.init(index: 0, time: 1), .init(index: 1, time: 2), .init(index: 2, time: 3)])
    }
}
