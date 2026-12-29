import Testing
import Foundation
@testable import patina

@Suite("StudioTrack Tests") struct StudioTrackTests {
    
    @Test func testID() {
        let id = StudioTrack.makeID()
        #expect(id.hasPrefix("studio-"))
        #expect(StudioTrack.isStudioID(id) == true)
        #expect(StudioTrack.makeID() != id)
        #expect(StudioTrack.isStudioID("not-a-studio-id") == false)
        #expect(StudioTrack.isStudioID("studio-too-short") == false)
    }

    @Test func testDownbeatShiftingRegression() throws {
        var draft = StudioDraft()
        let duration = 4.0
        draft.taps = [0.1, 0.6, 1.1, 1.6, 2.1, 2.6]
        draft.beatsPerBar = 4
        
        // 平移 -200ms
        draft.shiftMs = -200
        let map = try #require(draft.makeMap(duration: duration))
        #expect(map.beats == [0, 0.4, 0.9, 1.4, 1.9, 2.4])
        
        // 強拍在索引 2
        draft.firstDownbeat = 2
        let mapD2 = try #require(draft.makeMap(duration: duration))
        #expect(mapD2.firstDownbeat == 2)
        #expect(mapD2.beats[2] == 0.9)
        #expect(mapD2.isDownbeat(2))
        
        // 強拍在索引 0
        draft.firstDownbeat = 0
        let mapD0 = try #require(draft.makeMap(duration: duration))
        #expect(mapD0.firstDownbeat == 0)
        #expect(mapD0.beats[0] == 0)
        #expect(mapD0.isDownbeat(0))
        #expect(mapD0.isDownbeat(4))
        
        // 截斷至 3 拍
        _ = draft.truncateForRecording(from: 3)
        let mapTrunc = try #require(draft.makeMap(duration: duration))
        #expect(mapTrunc.beats == [0, 0.4, 0.9])
        #expect(mapTrunc.firstDownbeat == 0)
        
        // 平移 +200ms
        draft.shiftMs = 200
        let mapPlus = try #require(draft.makeMap(duration: duration))
        #expect(mapPlus.beats == [0.3, 0.8, 1.3])
        
        // 平移 0ms
        draft.shiftMs = 0
        let mapZero = try #require(draft.makeMap(duration: duration))
        #expect(mapZero.beats == [0.1, 0.6, 1.1])
        
        // 一致性驗證
        #expect(draft.makeMap(duration: duration) == mapZero)
        #expect(draft.previewBeats(duration: duration) == mapZero.beats)
        
        // 平移歸零後，將 firstDownbeat 設為 2，驗證結果一致
        draft.firstDownbeat = 2
        let mapFinal = try #require(draft.makeMap(duration: duration))
        #expect(mapFinal.firstDownbeat == 2)
        #expect(mapFinal.beats == [0.1, 0.6, 1.1])
        #expect(draft.makeMap(duration: duration) == mapFinal)
    }

    @Test(arguments: [StudioSavePlan.Intent.close, .background])
    func restoreAfterInterruptedRecording(intent: StudioSavePlan.Intent) throws {
        let map = BeatMap(beats: [0.125, 0.625, 1.125], beatsPerBar: 3, firstDownbeat: 1)
        let track = StudioTrack(id: StudioTrack.makeID(), title: "Waltz", composer: "",
                                audioFile: "test.wav", duration: 3, createdAt: Date(), beatMap: map)
        var partial = StudioDraft(map: map)
        partial.clear()
        partial.record(0.3, duration: track.duration)
        func save(_ source: StudioTrack, _ draft: StudioDraft) throws -> StudioTrack {
            var stored = source
            _ = try StudioSavePlan.execute(track: source, title: source.title, composer: "",
                draft: draft, intent: intent, didCommit: false) { stored = $0 }
            return try JSONDecoder().decode(StudioTrack.self, from: JSONEncoder().encode(stored))
        }
        let reopened = try save(track, partial)
        #expect(reopened.draft == partial)
        #expect(reopened.beatMap == map)
        let restored = try save(reopened, StudioDraft(map: reopened.beatMap))
        #expect(restored.draft == nil)
        #expect(restored.beatMap == map)
        let editor = restored.draft ?? StudioDraft(map: restored.beatMap)
        #expect(editor.makeMap(duration: restored.duration) == map)
    }

    @Test func earlyBeatOffsetRoundTrip() throws {
        var draft = StudioDraft()
        for time in [-0.3, 0.1, 0.2, 0.85, 0.99] { draft.record(time, duration: 1) }
        let original = draft.taps
        for shift in [-5.0, -300, 300, 0] {
            draft.shiftMs = shift
            let beats = try #require(draft.makeMap(duration: 1)).beats
            #expect(beats.count == original.count)
            #expect(beats.allSatisfy { $0 >= 0 && $0 < 1 })
            #expect(zip(beats, beats.dropFirst()).allSatisfy { $0 < $1 })
            if shift < 0 { #expect(beats.first == 0) }
            if shift == 0 { #expect(beats == original) }
        }
    }

    @Test func testStudioRetakeLogic() throws {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0]
        
        // 1. 有效的重錄
        let retake = StudioRetake(draft: draft, index: 1, duration: duration)
        #expect(retake != nil)
        let r = try #require(retake)
        #expect(r.index == 1)
        #expect(r.targetTime == 2.0)
        #expect(r.playbackStart == 0.0) // max(0, 2.0 - 3.0)
        
        // 2. 後續拍點的播放起點
        let retake2 = StudioRetake(draft: draft, index: 2, duration: duration)
        #expect(retake2?.playbackStart == 0.0) // max(0, 3.0 - 3.0)
        
        let retake3 = StudioRetake(draft: draft, index: 10, duration: 100.0) // 超出範圍
        #expect(retake3 == nil)
        
        // 3. 非有限時間
        var badDraft = StudioDraft()
        badDraft.taps = [Double.nan]
        #expect(StudioRetake(draft: badDraft, index: 0, duration: duration) == nil)
        
        // 4. 接受度判斷 (Accepts)
        let r4 = StudioRetake(draft: draft, index: 1, duration: duration)!
        #expect(r4.accepts(1.9) == false)
        #expect(r4.accepts(2.0) == true)
        #expect(r4.accepts(2.1) == true)
        #expect(r4.accepts(Double.nan) == false)
        #expect(r4.accepts(Double.infinity) == false)
        
        // 4b. 指定目標與預備起點的重錄（例如：目標 7.5s，預備起點 4.5s）
        var draftLong = StudioDraft()
        draftLong.taps = [1.0, 7.5]
        let rLong = StudioRetake(draft: draftLong, index: 1, duration: duration)!
        #expect(rLong.targetTime == 7.5)
        #expect(rLong.playbackStart == 4.5) // 7.5 - 3.0
        #expect(rLong.accepts(4.4) == false) // 預備起點前（雖然 accepts 僅檢查目標時間）
        #expect(rLong.accepts(7.4) == false) // 預備起點後，目標時間前
        #expect(rLong.accepts(7.5) == true)  // 正好到達目標
        #expect(rLong.accepts(7.6) == true)  // 超過目標
        
        // 5. shiftMs 不應影響重錄的目標時間
        draft.shiftMs = 100.0
        let retakeShifted = StudioRetake(draft: draft, index: 1, duration: duration)
        #expect(retakeShifted?.targetTime == 2.0)
    }

    @Test(arguments: [StudioSavePlan.Intent.close, .background])
    func testTruncatedDraftSaveRoundTrip(intent: StudioSavePlan.Intent) throws {
        let map = BeatMap(beats: [1.0, 2.0, 3.0, 4.0], beatsPerBar: 4, firstDownbeat: 1)
        let track = StudioTrack(id: StudioTrack.makeID(), title: "Test", composer: "Composer",
                                audioFile: "test.wav", duration: 10.0, createdAt: Date(), beatMap: map)
        
        var draft = StudioDraft(map: map)
        draft.shiftMs = 10.0
        draft.firstDownbeat = 2
        
        // 截斷至 2 拍
        _ = draft.truncateForRecording(from: 2)
        // 現在 taps = [1.0, 2.0], firstDownbeat = 2 (超出範圍)
        
        func saveAndReload(_ source: StudioTrack, _ d: StudioDraft) throws -> StudioTrack {
            var stored = source
            _ = try StudioSavePlan.execute(track: source, title: source.title, composer: source.composer,
                draft: d, intent: intent, didCommit: false) { stored = $0 }
            return try JSONDecoder().decode(StudioTrack.self, from: JSONEncoder().encode(stored))
        }
        
        let reloaded = try saveAndReload(track, draft)
        
        // 驗證
        #expect(reloaded.draft?.taps == [1.0, 2.0])
        #expect(reloaded.draft?.beatsPerBar == 4)
        #expect(reloaded.draft?.firstDownbeat == 2) // 保留，未被強制限制
        #expect(reloaded.draft?.shiftMs == 10.0)
        #expect(reloaded.beatMap == map) // 保留原始地圖
    }

    
    @Test func testFirstDownbeatAdjustment() {
        var draft = StudioDraft()
        draft.taps = [1.0, 2.0] // count = 2, indices 0, 1
        
        // 情況 1：超出範圍，減少時應跳至最後一個有效索引
        draft.firstDownbeat = 5
        draft.adjustFirstDownbeat(delta: -1)
        #expect(draft.firstDownbeat == 1)
        
        // 情況 2：正常範圍，減少
        draft.adjustFirstDownbeat(delta: -1)
        #expect(draft.firstDownbeat == 0)
        
        // 情況 3：下限
        draft.adjustFirstDownbeat(delta: -1)
        #expect(draft.firstDownbeat == 0)
        
        // 情況 4：正常範圍，增加
        draft.adjustFirstDownbeat(delta: 1)
        #expect(draft.firstDownbeat == 1)
        
        // 情況 5：上限
        draft.adjustFirstDownbeat(delta: 1)
        #expect(draft.firstDownbeat == 1)
        
        // 情況 6：超出範圍，增加時應保持超出範圍（UI 會禁用按鈕）
        draft.firstDownbeat = 5
        draft.adjustFirstDownbeat(delta: 1)
        #expect(draft.firstDownbeat == 6)
        
        // 情況 7：負數範圍，增加時應跳至 0
        draft.firstDownbeat = -5
        draft.adjustFirstDownbeat(delta: 1)
        #expect(draft.firstDownbeat == 0)
    }

    @Test func testDraftRecording() {
        var draft = StudioDraft()
        let duration = 10.0
        
        // 有效拍點
        draft.record(1.0, duration: duration)
        #expect(draft.taps == [1.0])
        
        // 過近 (< 80ms)
        draft.record(1.05, duration: duration)
        #expect(draft.taps == [1.0])
        
        // 有效拍點
        draft.record(1.1, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // 超出範圍
        draft.record(11.0, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // 負值 (太早)
        draft.record(-1.0, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
        
        // 非有限值
        draft.record(.infinity, duration: duration)
        #expect(draft.taps == [1.0, 1.1])
    }

    @Test func testDraftRecordingEarlyFirstBeat() {
        // 1. 首拍容錯 (-0.3 到 0)
        let toleranceValues = [-0.3, -0.1, -0.001, 0.0]
        for val in toleranceValues {
            var draft = StudioDraft()
            draft.record(val, duration: 10.0)
            #expect(draft.taps == [0.0], "Value \(val) should be normalized to 0.0")
        }
        
        // 2. 拒絕 < -0.3 或非有限值
        let rejectedValues = [-0.3001, -1.0, Double.nan, Double.infinity, -Double.infinity]
        for val in rejectedValues {
            var draft = StudioDraft()
            draft.record(val, duration: 10.0)
            #expect(draft.taps == [], "Value \(val) should be rejected")
        }
        
        // 3. 序列測試：-0.2, 然後負值, 0, 0.079, 0.08
        var seqDraft = StudioDraft()
        seqDraft.record(-0.2, duration: 10.0) // [0.0]
        #expect(seqDraft.taps == [0.0])
        
        seqDraft.record(-0.1, duration: 10.0) // 拒絕 (歸零後 0.0 <= 0.0)
        seqDraft.record(0.0, duration: 10.0)   // 拒絕 (0.0 <= 0.0)
        seqDraft.record(0.079, duration: 10.0) // 拒絕 (0.079 - 0.0 < 0.08)
        #expect(seqDraft.taps == [0.0])
        
        seqDraft.record(0.08, duration: 10.0)  // 接受 (0.08 - 0.0 >= 0.08)
        #expect(seqDraft.taps == [0.0, 0.08])
    }

    @Test func testDraftRecordingDurationBoundaries() {
        var draft = StudioDraft()
        
        // 長度為 0：無論時間為何，都不應錄製
        draft.record(0.0, duration: 0.0)
        #expect(draft.taps == [])
        
        // 時間等於長度：應被拒絕 (normalizedTime < duration)
        draft.record(10.0, duration: 10.0)
        #expect(draft.taps == [])
    }


    @Test func testPreviewBeats() {
        var draft = StudioDraft()
        let duration = 10.0
        draft.taps = [1.0, 2.0, 3.0, 4.0]
        draft.shiftMs = 10.0 // +10ms
        
        // 1. 測試限制
        #expect(draft.previewBeats(duration: duration, limit: 2) == [3.01, 4.01])
        
        // 2. 測試限制 > 拍數
        #expect(draft.previewBeats(duration: duration, limit: 10) == [1.01, 2.01, 3.01, 4.01])
        
        // 3. 測試限制 <= 0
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
        
        // 測試平移後超出範圍
        draft.taps = [0.0, 9.995]
        draft.shiftMs = 10.0
        // 0.0 + 0.01 = 0.01 (OK)
        // 9.995 + 0.01 = 10.005 (強制限制)
        #expect(draft.cleanedBeats(duration: duration) == [0.01, 9.999])
        
        // 測試捨入後重複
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
        
        // 拍數太少
        draft.taps = [1.0]
        #expect(draft.makeMap(duration: duration) == nil)
        
        // 無效強拍索引
        draft.taps = [1.0, 2.0]
        draft.firstDownbeat = 5
        #expect(draft.makeMap(duration: duration) == nil)
        
        // 無效拍號 (應被強制限制)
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
        
        // 測試 undo 會強制限制 firstDownbeat
        draft.undo() // taps: [1.0, 2.0]
        #expect(draft.firstDownbeat == 1)
        
        draft.undo() // taps: [1.0]
        #expect(draft.firstDownbeat == 0)
        
        draft.undo() // taps: []
        #expect(draft.firstDownbeat == 0)
        
        // 測試 clear 會重置除拍號以外的所有內容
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
        
        // 有效平移
        draft.shiftMs = 10.0
        #expect(draft.makeMap(duration: duration) != nil)
        
        // 平移至末端仍保留兩拍
        draft.shiftMs = 1000.0 // +1s
        #expect(draft.makeMap(duration: duration)?.beats == [0.998, 0.999])
        
        // 重置平移可恢復地圖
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
        #expect(track.hasSavedDraft == false)
        #expect(track.playbackPiece.isPlaceholder == true)
        
        // 有效地圖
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
        #expect(readyTrack.hasSavedDraft == false)
        #expect(readyTrack.readyPiece != nil)
        #expect(readyTrack.readyPiece?.isPlaceholder == false)
        #expect(readyTrack.readyPiece?.id == "studio-123")
        
        // 地圖拍點無效 (超出長度)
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
        #expect(badTrack.hasSavedDraft == false)
    }

    @Test func testStudioTrackDraftStatus() {
        let duration = 10.0
        let trackBase = StudioTrack(
            id: "studio-123",
            title: "Test",
            composer: "Test",
            audioFile: "test.m4a",
            duration: duration,
            createdAt: Date(),
            beatMap: nil
        )

        // 1. 沒有 draft
        let trackNoDraft = trackBase
        #expect(trackNoDraft.hasSavedDraft == false)

        // 2. 有 draft 但 taps 是空的
        var emptyDraft = StudioDraft()
        emptyDraft.taps = []
        let trackEmptyDraft = StudioTrack(
            id: trackBase.id,
            title: trackBase.title,
            composer: trackBase.composer,
            audioFile: trackBase.audioFile,
            duration: trackBase.duration,
            createdAt: trackBase.createdAt,
            beatMap: trackBase.beatMap,
            draft: emptyDraft
        )
        #expect(trackEmptyDraft.hasSavedDraft == false)

        // 3. draft 有拍點
        var validDraft = StudioDraft()
        validDraft.record(1.0, duration: duration)
        let trackWithDraft = StudioTrack(
            id: trackBase.id,
            title: trackBase.title,
            composer: trackBase.composer,
            audioFile: trackBase.audioFile,
            duration: trackBase.duration,
            createdAt: trackBase.createdAt,
            beatMap: trackBase.beatMap,
            draft: validDraft
        )
        #expect(trackWithDraft.hasSavedDraft == true)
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
        draft.firstDownbeat = 5 // 超出範圍
        
        let map = draft.makeMap(duration: duration)
        #expect(map == nil, "Map should be nil if firstDownbeat is out of bounds")
    }

    @Test func testMoveBeatPrecision() {
        var draft = StudioDraft()
        let duration = 10.0
        
        // 1. 從 0.030 秒連續提前三次成功抵達 0 秒
        draft.taps = [0.030]
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == true) // ~0.020
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == true) // ~0.010
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == true) // 0.000
        #expect(draft.taps[0] == 0.0)
        
        // 2. 第四次提前失敗且維持 0 秒
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == false)
        #expect(draft.taps[0] == 0.0)
        
        // 3. 0.005 秒提前仍失敗
        draft.taps = [0.005]
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == false)
        #expect(draft.taps[0] == 0.005)
    }

    @Test func testStudioDraftEditing() {
        let duration = 10.0
        
        // --- 移動拍點 ---
        var draft = StudioDraft()
        draft.taps = [1.0, 1.1] // 100ms 間隔
        
        // 向後移動：1.0 -> 1.01
        #expect(draft.moveBeat(at: 0, direction: .later, duration: duration) == true)
        #expect(draft.taps[0] == 1.01)
        
        // 向前移動：1.01 -> 1.0
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == true)
        #expect(draft.taps[0] == 1.0)
        
        // 邊界：0s
        draft.taps = [0.005]
        #expect(draft.moveBeat(at: 0, direction: .earlier, duration: duration) == false)
        #expect(draft.taps[0] == 0.005)
        
        // 邊界：duration
        draft.taps = [duration - 0.005]
        #expect(draft.moveBeat(at: 0, direction: .later, duration: duration) == false)
        #expect(draft.taps[0] == duration - 0.005)
        
        // 間隔：正好 80ms
        draft.taps = [1.0, 1.08]
        #expect(draft.moveBeat(at: 0, direction: .later, duration: duration) == false) // 1.01, 間隔 70ms -> False
        
        // 重新測試：
        draft.taps = [1.0, 1.09] // 90ms 間隔
        #expect(draft.moveBeat(at: 0, direction: .later, duration: duration) == true) // 1.01, 間隔 80ms -> True
        #expect(draft.taps[0] == 1.01)
        
        // 間隔：< 80ms
        #expect(draft.moveBeat(at: 0, direction: .later, duration: duration) == false) // 1.02, 間隔 70ms -> False
        #expect(draft.taps[0] == 1.01)
        
        // 無效索引
        #expect(draft.moveBeat(at: 10, direction: .later, duration: duration) == false)
        
        // --- 插入拍點 ---
        draft.taps = [1.0, 1.2] // 200ms 間隔
        #expect(draft.insertBeat(after: 0) == true)
        #expect(draft.taps == [1.0, 1.1, 1.2])
        
        // 間隔：正好 160ms
        draft.taps = [1.0, 1.16]
        #expect(draft.insertBeat(after: 0) == true)
        #expect(draft.taps == [1.0, 1.08, 1.16])
        
        // 間隔：159ms
        draft.taps = [1.0, 1.159]
        #expect(draft.insertBeat(after: 0) == false)
        
        // 最後一拍之後不能插入
        draft.taps = [1.0, 1.2, 1.4]
        #expect(draft.insertBeat(after: 2) == false)
        
        // 無效索引
        #expect(draft.insertBeat(after: -1) == false)
        
        // --- 刪除拍點 ---
        draft.taps = [1.0, 1.1, 1.2]
        draft.firstDownbeat = 1 // 1.1 是強拍
        
        // 刪除強拍之前的拍點
        #expect(draft.deleteBeat(at: 0) == true)
        #expect(draft.taps == [1.1, 1.2])
        #expect(draft.firstDownbeat == 0) // 1.1 仍是強拍
        
        // 刪除強拍本身
        #expect(draft.deleteBeat(at: 0) == true)
        #expect(draft.taps == [1.2])
        #expect(draft.firstDownbeat == 0) // 強制限制至剩餘拍點
        
        // 刪除直到清空
        #expect(draft.deleteBeat(at: 0) == true)
        #expect(draft.taps == [])
        #expect(draft.firstDownbeat == 0)
        
        // 無效索引
        #expect(draft.deleteBeat(at: 0) == false)
        
        // --- 截斷錄製 ---
        draft.taps = [1.0, 1.1, 1.2]
        draft.firstDownbeat = 1
        draft.beatsPerBar = 4
        draft.shiftMs = 10.0
        
        // 截斷中間
        #expect(draft.truncateForRecording(from: 2) == true)
        #expect(draft.taps == [1.0, 1.1])
        #expect(draft.firstDownbeat == 1)
        #expect(draft.beatsPerBar == 4)
        #expect(draft.shiftMs == 10.0)
        
        // 截斷首拍
        #expect(draft.truncateForRecording(from: 1) == true)
        #expect(draft.taps == [1.0])
        
        // 截斷全部
        #expect(draft.truncateForRecording(from: 0) == true)
        #expect(draft.taps == [])
        
        // 超出範圍
        #expect(draft.truncateForRecording(from: 10) == false)
        #expect(draft.truncateForRecording(from: -1) == false)
        
        // --- 可移動 / 可插入 ---
        draft.taps = [1.0, 1.2]
        #expect(draft.canMoveBeat(at: 0, direction: .later, duration: duration) == true)
        #expect(draft.canInsertBeat(after: 0) == true)
        #expect(draft.taps == [1.0, 1.2]) // 原始拍點未改變
    }

    @Test func testSavePlanExecution() {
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
        
        // 1. 成功提交：應更新地圖並清空草稿
        let draftValid = StudioDraft(map: map)
        var writtenTrack: StudioTrack?
        let res1 = try! StudioSavePlan.execute(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: draftValid,
            intent: .commit,
            didCommit: false,
            write: { writtenTrack = $0 }
        )
        #expect(res1.isCommit == true)
        #expect(res1.track?.beatMap == map)
        #expect(res1.track?.draft == nil)
        #expect(writtenTrack != nil)
        #expect(writtenTrack?.beatMap == map)

        // 2. 模擬寫入失敗：提交時拋錯，後續關閉應能保存草稿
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
        
        // 嘗試提交但寫入拋錯
        do {
            _ = try StudioSavePlan.execute(
                track: trackNoMap,
                title: "No Map",
                composer: "Composer",
                draft: draftWithTaps,
                intent: .commit,
                didCommit: false,
                write: { _ in throw NSError(domain: "test", code: 1) }
            )
            #expect(Bool(false), "應拋出寫入錯誤")
        } catch {
            // 預期拋錯
        }
        
        // 接著執行關閉：應將拍點保存至草稿
        var writtenDraftTrack: StudioTrack?
        let res2 = try! StudioSavePlan.execute(
            track: trackNoMap,
            title: "No Map",
            composer: "Composer",
            draft: draftWithTaps,
            intent: .close,
            didCommit: false,
            write: { writtenDraftTrack = $0 }
        )
        #expect(res2.isCommit == false)
        #expect(writtenDraftTrack?.draft == draftWithTaps)
        #expect(res2.canDismiss == true)

        // 3. 成功提交後，後續關閉不應再次寫入
        let res3 = try! StudioSavePlan.execute(
            track: track,
            title: "Original",
            composer: "Composer",
            draft: draftValid,
            intent: .close,
            didCommit: true,
            write: { _ in #expect(Bool(false), "提交成功後不應再次寫入") }
        )
        #expect(res3.track == nil)
        #expect(res3.canDismiss == true)

        // 4. 空白曲名阻止關閉，補上曲名後應能寫出所有新增拍點
        let trackEmptyTitle = track
        var draftNewTaps = StudioDraft(map: map)
        draftNewTaps.record(3.0, duration: duration)
        
        do {
            _ = try StudioSavePlan.execute(
                track: trackEmptyTitle,
                title: "  ",
                composer: "Composer",
                draft: draftNewTaps,
                intent: .close,
                didCommit: false,
                write: { _ in }
            )
            #expect(Bool(false), "應拋出 emptyTitle")
        } catch StudioSavePlan.Failure.emptyTitle {
            // OK
        } catch {
            #expect(Bool(false), "應拋出 emptyTitle, 但拋出了 \(error)")
        }
        
        // 補上曲名後再次關閉
        var writtenFinalTrack: StudioTrack?
        let res4 = try! StudioSavePlan.execute(
            track: trackEmptyTitle,
            title: "Fixed Title",
            composer: "Composer",
            draft: draftNewTaps,
            intent: .close,
            didCommit: false,
            write: { writtenFinalTrack = $0 }
        )
        #expect(writtenFinalTrack?.title == "Fixed Title")
        #expect(writtenFinalTrack?.draft == draftNewTaps)
        #expect(res4.canDismiss == true)

        // 5. 無效地圖提交失敗：若已有正式地圖，禁止覆蓋
        var draftInvalid = StudioDraft()
        draftInvalid.record(1.0, duration: duration) // 只有一拍，無效
        do {
            _ = try StudioSavePlan.execute(
                track: track, // 已有 map
                title: "Original",
                composer: "Composer",
                draft: draftInvalid,
                intent: .commit,
                didCommit: false,
                write: { _ in }
            )
            #expect(Bool(false), "應拋出 invalidMap")
        } catch StudioSavePlan.Failure.invalidMap {
            // OK
        } catch {
            #expect(Bool(false), "應拋出 invalidMap, 但拋出了 \(error)")
        }

        // 6. 背景保存允許空白曲名，且應保存拍點草稿
        var writtenBgTrack: StudioTrack?
        let res6 = try! StudioSavePlan.execute(
            track: track,
            title: "  ",
            composer: "New Composer",
            draft: draftNewTaps,
            intent: .background,
            didCommit: false,
            write: { writtenBgTrack = $0 }
        )
        #expect(res6.track != nil)
        #expect(writtenBgTrack?.title == "Original") // 沿用原曲名
        #expect(writtenBgTrack?.composer == "New Composer")
        #expect(writtenBgTrack?.draft == draftNewTaps)
        #expect(writtenBgTrack?.beatMap == map) // 原 beatMap 不變

        // 7. 僅修改元數據 (曲名)：應觸發寫入並保留地圖
        var writtenMetaTrack: StudioTrack?
        _ = try! StudioSavePlan.execute(
            track: track,
            title: "New Title",
            composer: "Composer",
            draft: draftValid, // 假設 draft 與 map 一致，不視為變更
            intent: .close,
            didCommit: false,
            write: { writtenMetaTrack = $0 }
        )
        #expect(writtenMetaTrack != nil)
        #expect(writtenMetaTrack?.title == "New Title")
        #expect(writtenMetaTrack?.beatMap == map)
        #expect(writtenMetaTrack?.composer == "Composer")
        #expect(writtenMetaTrack?.draft == nil)

        // 8. 僅修改元數據 (作曲家)：應觸發寫入並保留地圖
        var writtenComposerTrack: StudioTrack?
        let res8 = try! StudioSavePlan.execute(
            track: track,
            title: "Original",
            composer: "New Composer",
            draft: draftValid,
            intent: .close,
            didCommit: false,
            write: { writtenComposerTrack = $0 }
        )
        #expect(writtenComposerTrack != nil)
        #expect(writtenComposerTrack?.composer == "New Composer")
        #expect(writtenComposerTrack?.title == "Original")
        #expect(writtenComposerTrack?.beatMap == map)
        #expect(writtenComposerTrack?.draft == nil)
        #expect(res8.canDismiss == true)
    }
}
