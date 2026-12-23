import XCTest
import AVFoundation
@testable import patina

final class StudioStoreTests: XCTestCase {
    var store: StudioStore!
    var tempFolder: URL!

    override func setUp() {
        super.setUp()
        let tempDir = FileManager.default.temporaryDirectory
        tempFolder = tempDir.appendingPathComponent("StudioStoreTests-\(UUID().uuidString)")
        store = StudioStore(folder: tempFolder)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempFolder)
        super.tearDown()
    }

    /// 建立一個簡單的靜音 WAV 檔作為測試素材。
    func createTestAudioFile(at url: URL, duration: Double = 1.0) throws {
        let sampleRate = 44100.0
        let frameCount = UInt32(duration * sampleRate)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ]
        let audioFile = try AVAudioFile(forWriting: url, settings: settings)
        try audioFile.write(from: buffer)
    }

    func testImportAndRead() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        let track = try store.importAudio(from: sourceURL)
        XCTAssertTrue(track.id.hasPrefix("studio-"))
        XCTAssertEqual(track.title, "test-audio")
        XCTAssertGreaterThan(track.duration, 0)
        
        // 驗證檔案確實被複製
        let audioURL = store.audioURL(id: track.id, file: track.audioFile)
        XCTAssertNotNil(audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL!.path))
        
        // 移除原檔，確認副本仍可讀
        try FileManager.default.removeItem(at: sourceURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL!.path))
        
        // 驗證可重新載入
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, track.id)
    }

    func testDuplicateImport() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("dup-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        let track1 = try store.importAudio(from: sourceURL)
        let track2 = try store.importAudio(from: sourceURL)
        
        XCTAssertNotEqual(track1.id, track2.id)
        
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 2)
        
        // 刪除其中一首，另一首應不受影響
        try store.delete(id: track1.id)
        let remaining = try store.load()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.id, track2.id)
    }

    func testSaveAndReloadBeats() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("beats-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        var track = try store.importAudio(from: sourceURL)
        
        // 建立一個簡單的拍點地圖
        let map = BeatMap(beats: [0.1, 0.5, 1.0], beatsPerBar: 4, firstDownbeat: 0)
        track.beatMap = map
        
        try store.save(track)
        
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.beatMap?.beats, map.beats)
    }

    func testInvalidAudioCleanup() throws {
        // 建立一個非音檔的文字檔，偽裝成 .wav
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("bad-audio.wav")
        try "Not an audio file".write(to: sourceURL, atomically: true, encoding: .utf8)
        
        XCTAssertThrowsError(try store.importAudio(from: sourceURL)) { error in
            XCTAssertTrue(error is StudioStore.StoreError)
        }
        
        // 確認沒有留下半成品目錄
        let contents = try FileManager.default.contentsOfDirectory(at: tempFolder, includingPropertiesForKeys: nil)
        XCTAssertTrue(contents.isEmpty)
    }

    func testPathProtection() throws {
        // 測試非法 ID
        XCTAssertThrowsError(try store.delete(id: "../something")) { error in
            XCTAssertTrue(error is StudioStore.StoreError)
        }
        
        // 測試含路徑的檔名
        let id = "studio-1234567890abcdef"
        let badFile = "../../etc/passwd"
        let url = store.audioURL(id: id, file: badFile)
        XCTAssertNil(url, "Should reject files with path components")
    }
    
    func testDraftPersistence() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("draft-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        // 建立一個未完成的草稿 (只有 1 拍，不足以形成 BeatMap)
        var draft = StudioDraft()
        draft.taps = [0.1]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        draft.shiftMs = 10.0
        
        track.draft = draft
        try store.save(track)
        
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.draft?.taps, [0.1])
        XCTAssertEqual(loaded.first?.draft?.shiftMs, 10.0)
    }

    func testDraftDoesNotOverwriteBeatMap() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("overwrite-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        // 1. 建立正式 BeatMap
        let map = BeatMap(beats: [0.1, 0.5, 1.0], beatsPerBar: 4, firstDownbeat: 0)
        track.beatMap = map
        try store.save(track)
        
        // 2. 建立一個不完整的草稿
        var draft = StudioDraft()
        draft.taps = [0.2] // 只有一拍
        track.draft = draft
        try store.save(track)
        
        // 3. 驗證 BeatMap 依然存在且未被損壞
        let loaded = try store.load()
        XCTAssertEqual(loaded.first?.beatMap?.beats, map.beats)
        XCTAssertEqual(loaded.first?.draft?.taps, [0.2])
    }

    func testSaveClearsDraft() throws {
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("clear-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        // 建立草稿
        var draft = StudioDraft()
        draft.taps = [0.1, 0.5, 1.0]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        track.draft = draft
        
        // 模擬正式儲存：將草稿轉為 BeatMap 並清除草稿
        if let map = draft.makeMap(duration: track.duration) {
            track.beatMap = map
            track.draft = nil
        }
        
        try store.save(track)
        
        let loaded = try store.load()
        XCTAssertNotNil(loaded.first?.beatMap)
        XCTAssertNil(loaded.first?.draft)
    }

    func testBackwardCompatibility() throws {
        // 建立一個測試音檔
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("compat-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        // 匯入以建立目錄結構
        let track = try store.importAudio(from: sourceURL)
        let trackDir = tempFolder.appendingPathComponent(track.id)
        
        // 手動寫入不含 "draft" 欄位的 JSON
        let jsonString = """
        {
            "id": "\(track.id)",
            "title": "\(track.title)",
            "composer": "",
            "audioFile": "\(track.audioFile)",
            "duration": \(track.duration),
            "createdAt": \(track.createdAt.timeIntervalSince1970),
            "beatMap": null
        }
        """
        try jsonString.write(to: trackDir.appendingPathComponent("track.json"), atomically: true, encoding: .utf8)
        
        // 驗證可正常載入且 draft 為 nil
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, track.id)
        XCTAssertNil(loaded.first?.draft)
    }

    func testCorruptedItemsIgnored() throws {
        // 建立一個正常項目
        let sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("normal.wav")
        try createTestAudioFile(at: sourceURL)
        let track = try store.importAudio(from: sourceURL)
        
        // 建立一個損壞的項目（只有目錄，沒有 json）
        let corruptedDir = tempFolder.appendingPathComponent("studio-corrupted")
        try FileManager.default.createDirectory(at: corruptedDir, withIntermediateDirectories: true)
        
        // 建立一個 ID 不符的項目
        let mismatchDir = tempFolder.appendingPathComponent("studio-mismatch")
        try FileManager.default.createDirectory(at: mismatchDir, withIntermediateDirectories: true)
        let mismatchTrack = StudioTrack(id: "studio-other", title: "Mismatch", composer: "", audioFile: "audio.wav", duration: 1.0, createdAt: Date(), beatMap: nil)
        let data = try JSONEncoder().encode(mismatchTrack)
        try data.write(to: mismatchDir.appendingPathComponent("track.json"))
        
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, track.id)
    }
}
