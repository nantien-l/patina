import Testing
import Foundation
@testable import patina

@Suite("StudioTrack Tests") struct StudioTrackTests {
    
    @Test func testID() {
        let id = StudioTrack.makeID()
        #expect(id.hasPrefix("studio-"))
        #expect(StudioTrack.isStudioID(id))
        
        #expect(!StudioTrack.isStudioID("not-a-studio-id"))
        #expect(!StudioTrack.isStudioID("studio-too-short"))
        
        let id2 = StudioTrack.makeID()
        #expect(id != id2)
    }
    
    @Test func testDraftRecording() {
        var draft = StudioDraft()
        let duration = 10.0
        
        // Valid tap
        draft.record(1.0, duration: duration)
        #expect(draft.taps == [1.0])
        
        // Too close (< 80ms)
        draft.record(1.05, duration: duration)
        #expect(draft.taps == [1.0])
        
        // Valid tap
        draft.record(1.1, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // Out of bounds
        draft.record(11.0, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // Negative (too early)
        draft.record(-1.0, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // Non-finite
        draft.record(.infinity, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
    }

    @Test func testDraftRecordingEarlyFirstBeat() {
        // 1. First beat tolerance (-0.3 to 0)
        let toleranceValues = [-0.3, -0.1, -0.001, 0.0]
        for val in toleranceValues {
            var draft = StudioDraft()
            draft.record(val, duration: 10.0)
            #expect(draft.taps == [0.0], "Value \(val) should be normalized to 0.0")
        }
        
        // 2. Rejection of values < -0.3 or non-finite
        let rejectedValues = [-0.3001, -1.0, Double.nan, Double.infinity, -Double.infinity]
        for val in rejectedValues {
            var draft = StudioDraft()
            draft.record(val, duration: 10.0)
            #expect(draft.taps == [], "Value \(val) should be rejected")
        }
        
        // 3. Sequence test: -0.2, then negative, 0, 0.079, 0.08
        var seqDraft = StudioDraft()
        seqDraft.record(-0.2, duration: 10.0) // [0.0]
        #expect(seqDraft.taps == [0.0])
        
        seqDraft.record(-0.1, duration: 10.0) // Rejected (normalized to 0.0, but 0.0 <= 0.0)
        seqDraft.record(0.0, duration: 10.0)   // Rejected (0.0 <= 0.0)
        seqDraft.record(0.079, duration: 10.0) // Rejected (0.079 - 0.0 < 0.08)
        #expect(seqDraft.taps == [0.0])
        
        seqDraft.record(0.08, duration: 10.0)  // Accepted (0.08 - 0.0 >= 0.08)
        #expect(seqDraft.taps == [0.0, 0.08])
    }

    @Test func testDraftRecordingDurationBoundaries() {
        var draft = StudioDraft()
        
        // Duration is 0: no matter the time, should not record
        draft.record(0.0, duration: 0.0)
        #expect(draft.taps == [])
        
        // Time equals duration: should be rejected (normalizedTime < duration)
        draft.record(10.0, duration: 10.0)
        #expect(draft.taps == [])
    }


    @Test func testPreviewBeats() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0, 4.0]
        draft.shiftMs = 10.0 // +10ms
        
        // 1. Test limit
        #expect(draft.previewBeats(duration: duration, limit: 2) == [3.01, 4.01])
        
        // 2. Test limit > count
        #expect(draft.previewBeats(duration: duration, limit: 10) == [1.01, 2.01, 3.01, 4.01])
        
        // 3. Test limit <= 0
        #expect(draft.previewBeats(duration: duration, limit: 0) == [])
        #expect(draft.previewBeats(duration: duration, limit: -1) == [])
    }
    
    @Test func testDraftUndoClear() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.record(1.0, duration: duration)
        draft.record(2.0, duration: duration)
        
        draft.undo()
        #expect(draft.taps == [1.0])
        
        draft.undo()
        #expect(draft.taps == [])
        
        draft.record(1.0, duration: duration)
        draft.undo()
        #expect(draft.taps == [])
        
        draft.clear()
        #expect(draft.taps == [])
    }
    
    @Test func testCleanedBeats() {
        var draft = StudioDraft()
        draft.taps = [1.0, 2.0, 3.0]
        draft.shiftMs = 10.0 // +10ms
        
        let duration = 10.0
        let beats = draft.cleanedBeats(duration: duration)
        
        // 1.0 + 0.01 = 1.01
        #expect(beats == [1.01, 2.01, 3.01])
        
        // Test out of bounds after shift
        draft.taps = [0.0, 9.995]
        draft.shiftMs = 10.0
        // 0.0 + 0.01 = 0.01 (OK)
        // 9.995 + 0.01 = 10.005 (Out)
        #expect(draft.cleanedBeats(duration: duration) == [0.01])
        
        // Test duplicates after rounding
        draft.taps = [1.0001, 1.0002]
        draft.shiftMs = 0
        #expect(draft.cleanedBeats(duration: duration) == [1.0])
    }
    
    @Test func testMakeMap() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        
        let map = draft.makeMap(duration: duration)
        #expect(map != nil)
        #expect(map?.beats == [1.0, 2.0, 3.0])
        #expect(map?.beatsPerBar == 4)
        #expect(map?.firstDownbeat == 0)
        
        // Too few beats
        draft.taps = [1.0]
        #expect(draft.makeMap(duration: duration) == nil)
        
        // Invalid firstDownbeat
        draft.taps = [1.0, 2.0]
        draft.firstDownbeat = 5
        #expect(draft.makeMap(duration: duration) == nil)
        
        // Invalid beatsPerBar (should be clamped)
        draft.beatsPerBar = 0
        draft.taps = [1.0, 2.0]
        draft.firstDownbeat = 0
        let mapClamped = draft.makeMap(duration: duration)
        #expect(mapClamped?.beatsPerBar == 1)
    }

    @Test func testDraftUndoAndClearResets() {
        var draft = StudioDraft()
        draft.taps = [1.0, 2.0, 3.0]
        draft.firstDownbeat = 2
        draft.shiftMs = 100.0
        
        // Test undo clamps firstDownbeat
        draft.undo() // taps: [1.0, 2.0]
        #expect(draft.firstDownbeat == 1)
        
        draft.undo() // taps: [1.0]
        #expect(draft.firstDownbeat == 0)
        
        draft.undo() // taps: []
        #expect(draft.firstDownbeat == 0)
        
        // Test clear resets everything except beatsPerBar
        draft.taps = [1.0, 2.0]
        draft.firstDownbeat = 1
        draft.shiftMs = 50.0
        draft.beatsPerBar = 3
        
        draft.clear()
        #expect(draft.taps == [])
        #expect(draft.firstDownbeat == 0)
        #expect(draft.shiftMs == 0)
        #expect(draft.beatsPerBar == 3)
    }

    @Test func testShiftInvalidationAndRecovery() {
        var draft = StudioDraft()
        let duration = 1.0
        draft.taps = [0.1, 0.2]
        draft.firstDownbeat = 0
        
        // Valid shift
        draft.shiftMs = 10.0
        #expect(draft.makeMap(duration: duration) != nil)
        
        // Invalid shift (pushes beats out of bounds)
        draft.shiftMs = 1000.0 // +1s
        #expect(draft.makeMap(duration: duration) == nil)
        
        // Reset shift recovers map
        draft.shiftMs = 0
        #expect(draft.makeMap(duration: duration) != nil)
    }
    
    @Test func testBeatMapImmediateUpdate() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        
        let map1 = draft.makeMap(duration: duration)
        #expect(map1?.beatsPerBar == 4)
        
        draft.beatsPerBar = 3
        let map2 = draft.makeMap(duration: duration)
        #expect(map2?.beatsPerBar == 3)
    }
    
    @Test func testStudioTrackReadiness() {
        let track = StudioTrack(
            id: "studio-123",
            title: "Test",
            composer: "Test",
            audioFile: "test.m4a",
            duration: 10.0,
            createdAt: Date(),
            beatMap: nil
        )
        
        #expect(track.isReady == false)
        #expect(track.playbackPiece.isPlaceholder == true)
        
        // Valid map
        let map = BeatMap(beats: [1.0, 2.0], beatsPerBar: 4, firstDownbeat: 0)
        let readyTrack = StudioTrack(
            id: "studio-123",
            title: "Test",
            composer: "Test",
            audioFile: "test.m4a",
            duration: 10.0,
            createdAt: Date(),
            beatMap: map
        )
        #expect(readyTrack.isReady == true)
        #expect(readyTrack.readyPiece != nil)
        #expect(readyTrack.readyPiece?.isPlaceholder == false)
        #expect(readyTrack.readyPiece?.id == "studio-123")
        
        // Map with invalid beats (out of duration)
        let badMap = BeatMap(beats: [1.0, 11.0], beatsPerBar: 4, firstDownbeat: 0)
        let badTrack = StudioTrack(
            id: "studio-123",
            title: "Test",
            composer: "Test",
            audioFile: "test.m4a",
            duration: 10.0,
            createdAt: Date(),
            beatMap: badMap
        )
        #expect(badTrack.isReady == false)
    }
    
    @Test func testPreviewAndMapConsistency() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0, 4.0, 5.0]
        draft.shiftMs = 10.0
        
        let preview = draft.previewBeats(duration: duration, limit: 3)
        #expect(preview == [3.01, 4.01, 5.01])
        
        draft.firstDownbeat = 0
        let map = draft.makeMap(duration: duration)
        #expect(map?.beats.suffix(3) == [3.01, 4.01, 5.01])
    }

    @Test func testShiftNonAccumulation() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0]
        draft.shiftMs = 10.0
        
        let first = draft.cleanedBeats(duration: duration)
        let second = draft.cleanedBeats(duration: duration)
        
        #expect(first == second)
        #expect(draft.cleanedBeats(duration: duration) == [1.01, 2.01])
    }
    
    @Test func testFirstDownbeatClamping() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0]
        draft.firstDownbeat = 5 // Out of bounds
        
        let map = draft.makeMap(duration: duration)
        #expect(map == nil, "Map should be nil if firstDownbeat is out of bounds")
    }

    @Test func testDownbeatShiftingRegression() {
        var draft = StudioDraft()
        let duration = 4.0
        draft.taps = [0.1, 0.6, 1.1, 1.6, 2.1, 2.6]
        draft.beatsPerBar = 4
        draft.shiftMs = -200 // -0.2s
        
        // Scenario 1: firstDownbeat = 2
        // Cleaned: [0.4(1), 0.9(2), 1.4(3), 1.9(4), 2.4(5)]
        // Original index 2 is at cleaned index 1.
        draft.firstDownbeat = 2
        let map1 = draft.makeMap(duration: duration)
        #expect(map1 != nil)
        #expect(map1?.firstDownbeat == 1)
        #expect(map1?.beats[1] == 0.9)
        #expect(map1?.isDownbeat(1) == true)
        
        // Scenario 2: firstDownbeat = 0
        // Original index 0 is removed. Next downbeat is original index 4.
        // Original index 4 is at cleaned index 3.
        draft.firstDownbeat = 0
        let map2 = draft.makeMap(duration: duration)
        #expect(map2?.firstDownbeat == 3)
        #expect(map2?.beats[3] == 1.9)
        #expect(map2?.isDownbeat(3) == true)
        
        // Scenario 3: First downbeat removed, no other downbeats available
        draft.taps = [0.1, 0.6, 1.1] // Cleaned: [0.4(1), 0.9(2)]
        draft.firstDownbeat = 0
        #expect(draft.makeMap(duration: duration) == nil)
        
        // Scenario 4: Positive shift
        draft.taps = [0.1, 0.6, 1.1, 1.6, 2.1, 2.6]
        draft.shiftMs = 200 // +0.2s
        draft.firstDownbeat = 0
        let map4 = draft.makeMap(duration: duration)
        #expect(map4?.firstDownbeat == 0)
        
        // Scenario 5: shiftMs reset to 0
        draft.shiftMs = 0
        draft.firstDownbeat = 2
        let map5 = draft.makeMap(duration: duration)
        #expect(map5?.firstDownbeat == 2)
        
        // Consistency and Immutability
        let map6 = draft.makeMap(duration: duration)
        #expect(map5 == map6) // Repeated call doesn't change anything
        
        let preview = draft.previewBeats(duration: duration)
        #expect(map5?.beats == preview)
    }

    @Test func testSavePlanLogic() {
        let duration = 10.0
        let map = BeatMap(beats: [1.0, 2.0], beatsPerBar: 4, firstDownbeat: 0)
        let track = StudioTrack(
            id: "studio-123",
            title: "Original",
            composer: "Composer",
            audioFile: "test.m4a",
            duration: duration,
            createdAt: Date(),
            beatMap: map,
            draft: nil
        )
        
        // 1. Close with no changes: should not write, can dismiss
        let planNoChange = try! StudioSavePlan.make(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: StudioDraft(map: map),
            intent: .close,
            didCommit: false
        )
        #expect(planNoChange.track == nil)
        #expect(planNoChange.canDismiss == true)

        // 2. Close with empty title: should throw emptyTitle
        do {
            _ = try StudioSavePlan.make(
                track: track,
                title: "  ",
                composer: "Composer",
                draft: StudioDraft(map: map),
                intent: .close,
                didCommit: false
            )
            #expect(false, "Should throw emptyTitle")
        } catch StudioSavePlan.Failure.emptyTitle {
            // OK
        } catch {
            #expect(false, "Should throw emptyTitle")
        }

        // 3. Commit with valid map: should commit, clear draft, can dismiss
        let draftValid = StudioDraft(map: map)
        let planCommit = try! StudioSavePlan.make(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: draftValid,
            intent: .commit,
            didCommit: false
        )
        #expect(planCommit.track != nil)
        #expect(planCommit.track?.beatMap == map)
        #expect(planCommit.track?.draft == nil)
        #expect(planCommit.isCommit == true)
        #expect(planCommit.canDismiss == true)

        // 4. Background with empty title: should use original title, and save draft if changed
        var draftChanged = StudioDraft(map: map)
        draftChanged.record(3.0, duration: duration)
        let planBg = try! StudioSavePlan.make(
            track: track,
            title: "  ",
            composer: "Composer",
            draft: draftChanged,
            intent: .background,
            didCommit: false
        )
        #expect(planBg.track?.title == "Original")
        #expect(planBg.track?.draft == draftChanged)
        #expect(planBg.canDismiss == false)

        // 5. Commit with invalid map, but already has beatMap: should throw invalidMap
        var draftInvalid = StudioDraft()
        draftInvalid.taps = [1.0] // Too few beats
        do {
            _ = try StudioSavePlan.make(
                track: track,
                title: "Original",
                composer: "Composer",
                draft: draftInvalid,
                intent: .commit,
                didCommit: false
            )
            #expect(false, "Should throw invalidMap")
        } catch StudioSavePlan.Failure.invalidMap {
            // OK
        } catch {
            #expect(false, "Should throw invalidMap")
        }

        // 6. Commit with valid map: should commit and clear draft
        let draftValid2 = StudioDraft(map: map)
        let planCommit2 = try! StudioSavePlan.make(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: draftValid2,
            intent: .commit,
            didCommit: false
        )
        #expect(planCommit2.track?.beatMap == map)
        #expect(planCommit2.track?.draft == nil)
        #expect(planCommit2.isCommit == true)
        #expect(planCommit2.canDismiss == true)

        // 7. After commit, subsequent save should not write
        let planAfter = try! StudioSavePlan.make(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: draftValid2,
            intent: .close,
            didCommit: true
        )
        #expect(planAfter.track == nil)
        #expect(planAfter.canDismiss == true)

        // 8. Simulate commit failure: plan was generated but track not updated.
        // Subsequent close should still save the draft.
        let trackNoMap = StudioTrack(
            id: "studio-no-map",
            title: "No Map",
            composer: "Composer",
            audioFile: "test.m4a",
            duration: duration,
            createdAt: Date(),
            beatMap: nil,
            draft: nil
        )
        var draftWithTaps = StudioDraft()
        draftWithTaps.record(1.0, duration: duration)
        draftWithTaps.record(2.0, duration: duration)
        
        // First, a commit plan is made (valid map)
        let commitPlan = try! StudioSavePlan.make(
            track: trackNoMap,
            title: "No Map",
            composer: "Composer",
            draft: draftWithTaps,
            intent: .commit,
            didCommit: false
        )
        #expect(commitPlan.isCommit == true)
        #expect(commitPlan.track?.beatMap != nil)
        
        // Simulate write failure: trackNoMap remains unchanged.
        // Now close.
        let closePlan = try! StudioSavePlan.make(
            track: trackNoMap,
            title: "No Map",
            composer: "Composer",
            draft: draftWithTaps,
            intent: .close,
            didCommit: false
        )
        #expect(closePlan.track != nil)
        #expect(closePlan.track?.draft == draftWithTaps)
        #expect(closePlan.isCommit == false)

        // 9. Only change title or composer: should write, but beatMap and draft remain same
        let titleChanged = try! StudioSavePlan.make(
            track: track,
            title: "New Title",
            composer: "Composer",
            draft: StudioDraft(map: map),
            intent: .close,
            didCommit: false
        )
        #expect(titleChanged.track?.title == "New Title")
        #expect(titleChanged.track?.beatMap == map)
        #expect(titleChanged.track?.draft == nil)

        let composerChanged = try! StudioSavePlan.make(
            track: track,
            title: "Original",
            composer: "New Composer",
            draft: StudioDraft(map: map),
            intent: .close,
            didCommit: false
        )
        #expect(composerChanged.track?.composer == "New Composer")
        #expect(composerChanged.track?.beatMap == map)
        #expect(composerChanged.track?.draft == nil)
    }
}
