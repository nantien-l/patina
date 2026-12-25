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
        
        // Negative
        draft.record(-1.0, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // Non-finite
        draft.record(.infinity, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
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
        #expect(first == [1.01, 2.01])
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
        #expect(map2 != nil)
        #expect(map2?.firstDownbeat == 3)
        #expect(map2?.beats[3] == 1.9)
        #expect(map2?.isDownbeat(3) == true)
        
        // Scenario 3: First downbeat removed, no other downbeats available
        draft.taps = [0.1, 0.6, 1.1] // Cleaned: [0.4(1), 0.9(2)]
        draft.firstDownbeat = 0
        #expect(draft.makeMap(duration: duration) == nil)
        
        // Scenario 4: Positive shift, head index unchanged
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
}
