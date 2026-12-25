import Foundation
import Testing
@testable import patina

@Suite("StudioAppModel Tests") struct StudioAppModelTests {
    
    /// 建立一個暫存的 StudioStore 用於測試。
    func makeTestStore() -> StudioStore {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return StudioStore(folder: tempDir)
    }

    /// 使用專案內現有音檔作為測資。
    func getTestAudioURL() -> URL {
        let currentFile = URL(fileURLWithPath: #filePath)
        let projectRoot = currentFile.deletingLastPathComponent() // PatinaTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Logic
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Root
        return projectRoot.appendingPathComponent("patina/Clips/D9-1-ending.m4a")
    }

    @Test func testStudioIntegration() async throws {
        let store = makeTestStore()
        let app = AppModel(studioStore: store)
        
        // 1. 初始狀態：沒有個人曲目，且不影響 gamePieces。
        #expect(app.studioTracks.isEmpty)
        let initialGamePiecesCount = app.gamePieces.count
        
        // 2. 匯入音檔：建立草稿，不應進入 pieces。
        let wavURL = getTestAudioURL()
        
        let track = try await app.importStudioAudio(from: wavURL)
        #expect(app.studioTracks.count == 1)
        #expect(app.studioTracks[0].id == track.id)
        #expect(app.pieces[track.id] == nil, "草稿不應進入 pieces")
        #expect(app.gamePieces.count == initialGamePiecesCount, "個人曲目不應進入 gamePieces")
        
        // 3. 保存拍點：完成後應進入 pieces。
        var readyTrack = track
        readyTrack.beatMap = BeatMap(beats: [0.1, 0.5, 0.9], beatsPerBar: 3, firstDownbeat: 0)
        // 修正 duration 以符合拍點
        readyTrack = StudioTrack(
            id: readyTrack.id,
            title: readyTrack.title,
            composer: readyTrack.composer,
            audioFile: readyTrack.audioFile,
            duration: 1.0,
            createdAt: readyTrack.createdAt,
            beatMap: readyTrack.beatMap
        )
        
        try app.saveStudioTrack(readyTrack)
        #expect(app.pieces[readyTrack.id] != nil, "完成拍點後應進入 pieces")
        #expect(app.pieces[readyTrack.id]?.id == readyTrack.id)
        
        // 4. 重啟/重讀：驗證狀態恢復。
        let app2 = AppModel(studioStore: store)
        #expect(app2.studioTracks.count == 1)
        #expect(app2.pieces[readyTrack.id] != nil)
        
        // 5. 重拍取代：更新拍點後 pieces 應同步更新。
        var updatedTrack = readyTrack
        updatedTrack.beatMap = BeatMap(beats: [0.2, 0.6, 1.0], beatsPerBar: 3, firstDownbeat: 0)
        // 修正 duration
        updatedTrack = StudioTrack(
            id: updatedTrack.id,
            title: updatedTrack.title,
            composer: updatedTrack.composer,
            audioFile: updatedTrack.audioFile,
            duration: 1.1,
            createdAt: updatedTrack.createdAt,
            beatMap: updatedTrack.beatMap
        )
        
        try app.saveStudioTrack(updatedTrack)
        #expect(app.pieces[updatedTrack.id]?.beatMap.beats == [0.2, 0.6, 1.0])
        
        // 6. 刪除：移除後應從 pieces 消失。
        try app.deleteStudioTrack(id: readyTrack.id)
        #expect(app.studioTracks.isEmpty)
        #expect(app.pieces[readyTrack.id] == nil)
        
        // 7. 導覽驗證：無效 ID 不會改變路徑。
        let oldPath = app.path
        let oldTab = app.selectedTab
        app.conductStudioTrack(id: "invalid-id")
        #expect(app.path == oldPath)
        #expect(app.selectedTab == oldTab)
        #expect(app.studioError == "This track is not ready or its audio file is missing.")
        
        // 8. 音檔遺失驗證：手動移除音檔後拒絕導覽。
        let app3 = AppModel(studioStore: store)
        let track4 = try await app3.importStudioAudio(from: wavURL)
        var readyTrack4 = track4
        readyTrack4.beatMap = BeatMap(beats: [0.1, 0.5, 0.9], beatsPerBar: 3, firstDownbeat: 0)
        readyTrack4 = StudioTrack(
            id: readyTrack4.id,
            title: readyTrack4.title,
            composer: readyTrack4.composer,
            audioFile: readyTrack4.audioFile,
            duration: 1.0,
            createdAt: readyTrack4.createdAt,
            beatMap: readyTrack4.beatMap
        )
        try app3.saveStudioTrack(readyTrack4)
        let trackID4 = readyTrack4.id
        
        // 模擬音檔被刪除
        if let url = store.audioURL(id: trackID4, file: readyTrack4.audioFile) {
            try? FileManager.default.removeItem(at: url)
        }
        
        let oldPath3 = app3.path
        let oldTab3 = app3.selectedTab
        app3.conductStudioTrack(id: trackID4)
        #expect(app3.path == oldPath3)
        #expect(app3.selectedTab == oldTab3)
        #expect(app3.studioError == "The audio file is missing. Please import it again.")
    }

    @Test func testStudioSamplePreparation() async throws {
        let store = makeTestStore()
        
        // 1. .home 和 nil 不建立範例
        try DebugScreen.prepareStudioSample(for: .home, in: store)
        try DebugScreen.prepareStudioSample(for: nil, in: store)
        #expect(try store.load().isEmpty)
        
        // 2. 建立範例
        try DebugScreen.prepareStudioSample(for: .studio, in: store)
        let tracks = try store.load()
        #expect(tracks.count == 1)
        let sample = tracks.first
        #expect(sample != nil)
        #expect(sample?.id == DebugScreen.studioSampleID)
        #expect(sample?.isReady == true)
        #expect(sample?.audioFile == "Sample-Waltz.wav")
        #expect(sample?.beatMap?.beatsPerBar == 3)
        #expect(sample?.beatMap?.beats.count == 12)
        
        // 驗證 duration 與音檔長度一致
        let expectedDuration = ClickTrack.leadIn + Double(12) * 60 / ClickTrack.bpm
        #expect(sample?.duration == expectedDuration)
        
        let audioURL = store.audioURL(id: sample?.id ?? "", file: sample?.audioFile ?? "")
        #expect(audioURL != nil)
        
        // 驗證 WAV 檔案大小 (3拍/小節, 4小節 = 12拍)
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: audioURL!.path))?[.size] as? Int
        // framesPerBeat = 44100 * 60 / 100 = 26460
        // leadInFrames = 44100 * 0.5 = 22050
        // dataSize = (22050 + 12 * 26460) * 2 = 679140
        // fileSize = 44 + 679140 = 679184
        #expect(fileSize == 679184)
        
        // 3. 重複建立不增加數量
        try DebugScreen.prepareStudioSample(for: .studio, in: store)
        #expect(try store.load().count == 1)
        
        // 4. 驗證使用者編輯後不被覆寫
        var editedSample = sample!
        editedSample.beatMap = BeatMap(beats: [0.1, 0.2], beatsPerBar: 2, firstDownbeat: 0)
        try store.save(editedSample)
        
        try DebugScreen.prepareStudioSample(for: .studio, in: store)
        let tracksAfter = try store.load()
        let sampleAfter = tracksAfter.first(where: { $0.id == DebugScreen.studioSampleID })
        #expect(sampleAfter?.beatMap?.beats == [0.1, 0.2], "使用者編輯的拍點不應被覆寫")
        
        // 5. 建立其他曲目後，範例仍存在且不影響其他曲目
        let wavURL = getTestAudioURL()
        let app = AppModel(studioStore: store)
        _ = try await app.importStudioAudio(from: wavURL)
        
        let finalTracks = try store.load()
        #expect(finalTracks.count == 2)
        #expect(finalTracks.contains(where: { $0.id == DebugScreen.studioSampleID }))
        
        // 6. 驗證 .studioEditor 路由
        #expect(DebugScreen.studioEditor.tab == .studio)
        #expect(DebugScreen.studioEditor.path == [])
    }
}
