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
    
    @Test func testCodable() {
        let track = StudioTrack(
            id: "studio-123",
            title: "Test",
            composer: "Test",
            audioFile: "test.m4a",
            duration: 10.0,
            createdAt: Date(),
            beatMap: BeatMap(beats: [1.0, 2.0], beatsPerBar: 4, firstDownbeat: 0)
        )
        
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        
        let data = try! encoder.encode(track)
        let decoded = try! decoder.decode(StudioTrack.self, from: data)
        
        #expect(track == decoded)
    }
}
