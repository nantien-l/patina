import Testing
import AVFoundation
@testable import patina

@Suite("StudioStore Tests")
struct StudioStoreTests {
    func setupStore() throws -> (StudioStore, URL) {
        let rootDir = FileManager.default.temporaryDirectory.appendingPathComponent("StudioStoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        let storeFolder = rootDir.appendingPathComponent("Studio")
        let store = StudioStore(folder: storeFolder)
        return (store, rootDir)
    }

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

    @Test("Import and Read")
    func testImportAndRead() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("test-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        let track = try store.importAudio(from: sourceURL)
        #expect(track.id.hasPrefix("studio-"))
        #expect(track.title == "test-audio")
        #expect(track.duration > 0)
        
        let audioURL = store.audioURL(id: track.id, file: track.audioFile)
        #expect(audioURL != nil)
        #expect(FileManager.default.fileExists(atPath: audioURL!.path))
        
        try FileManager.default.removeItem(at: sourceURL)
        #expect(FileManager.default.fileExists(atPath: audioURL!.path))
        
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == track.id)
    }

    @Test("Duplicate Import")
    func testDuplicateImport() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("dup-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        let track1 = try store.importAudio(from: sourceURL)
        let track2 = try store.importAudio(from: sourceURL)
        
        #expect(track1.id != track2.id)
        
        let loaded = try store.load()
        #expect(loaded.count == 2)
        
        try store.delete(id: track1.id)
        let remaining = try store.load()
        #expect(remaining.count == 1)
        #expect(remaining.first?.id == track2.id)
    }

    @Test("Save and Reload Beats")
    func testSaveAndReloadBeats() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("beats-audio.wav")
        try createTestAudioFile(at: sourceURL, duration: 1.0)
        
        var track = try store.importAudio(from: sourceURL)
        
        // Fix: last beat 0.9 to be within [0, 1.0)
        let map = BeatMap(beats: [0.1, 0.5, 0.9], beatsPerBar: 4, firstDownbeat: 0)
        track.beatMap = map
        
        try store.save(track)
        
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.beatMap?.beats == map.beats)
    }

    @Test("Invalid Audio Cleanup")
    func testInvalidAudioCleanup() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("bad-audio.wav")
        try "Not an audio file".write(to: sourceURL, atomically: true, encoding: .utf8)
        
        #expect(throws: StudioStore.StoreError.self) {
            try store.importAudio(from: sourceURL)
        }
        
        let storeFolder = rootDir.appendingPathComponent("Studio")
        let contents = try FileManager.default.contentsOfDirectory(at: storeFolder, includingPropertiesForKeys: nil)
        #expect(contents.isEmpty)
    }

    @Test("Path Protection")
    func testPathProtection() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        // Test invalid ID
        #expect(throws: StudioStore.StoreError.self) {
            try store.delete(id: "../something")
        }
        
        // Test filename with path components
        let id = StudioTrack.makeID()
        let badFile = "../../etc/passwd"
        let url = store.audioURL(id: id, file: badFile)
        #expect(url == nil, "Should reject files with path components")
        
        // Test saving with bad filename
        let sourceURL = rootDir.appendingPathComponent("path-test.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        track.audioFile = badFile
        
        #expect(throws: StudioStore.StoreError.self) {
            try store.save(track)
        }
    }

    @Test("Draft Persistence")
    func testDraftPersistence() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("draft-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        var draft = StudioDraft()
        draft.taps = [0.1]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        draft.shiftMs = 10.0
        
        track.draft = draft
        try store.save(track)
        
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.draft?.taps == [0.1])
        #expect(loaded.first?.draft?.shiftMs == 10.0)
    }

    @Test("Draft Does Not Overwrite BeatMap")
    func testDraftDoesNotOverwriteBeatMap() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("overwrite-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        let map = BeatMap(beats: [0.1, 0.5, 0.9], beatsPerBar: 4, firstDownbeat: 0)
        track.beatMap = map
        try store.save(track)
        
        var draft = StudioDraft()
        draft.taps = [0.2]
        track.draft = draft
        try store.save(track)
        
        let loaded = try store.load()
        #expect(loaded.first?.beatMap?.beats == map.beats)
        #expect(loaded.first?.draft?.taps == [0.2])
    }

    @Test("Save Clears Draft")
    func testSaveClearsDraft() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("clear-audio.wav")
        try createTestAudioFile(at: sourceURL)
        var track = try store.importAudio(from: sourceURL)
        
        var draft = StudioDraft()
        draft.taps = [0.1, 0.5, 0.9]
        draft.beatsPerBar = 4
        draft.firstDownbeat = 0
        track.draft = draft
        
        if let map = draft.makeMap(duration: track.duration) {
            track.beatMap = map
            track.draft = nil
        }
        
        try store.save(track)
        
        let loaded = try store.load()
        #expect(loaded.first?.beatMap != nil)
        #expect(loaded.first?.draft == nil)
    }

    @Test("Backward Compatibility")
    func testBackwardCompatibility() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("compat-audio.wav")
        try createTestAudioFile(at: sourceURL)
        
        let track = try store.importAudio(from: sourceURL)
        let trackDir = rootDir.appendingPathComponent("Studio").appendingPathComponent(track.id)
        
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
        
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == track.id)
        #expect(loaded.first?.draft == nil)
    }

    @Test("Corrupted Items Ignored")
    func testCorruptedItemsIgnored() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("normal.wav")
        try createTestAudioFile(at: sourceURL)
        let track = try store.importAudio(from: sourceURL)
        
        let storeFolder = rootDir.appendingPathComponent("Studio")
        let corruptedDir = storeFolder.appendingPathComponent("studio-corrupted")
        try FileManager.default.createDirectory(at: corruptedDir, withIntermediateDirectories: true)
        
        let mismatchDir = storeFolder.appendingPathComponent("studio-mismatch")
        try FileManager.default.createDirectory(at: mismatchDir, withIntermediateDirectories: true)
        let mismatchTrack = StudioTrack(id: "studio-other", title: "Mismatch", composer: "", audioFile: "audio.wav", duration: 1.0, createdAt: Date(), beatMap: nil)
        let data = try JSONEncoder().encode(mismatchTrack)
        try data.write(to: mismatchDir.appendingPathComponent("track.json"))
        
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == track.id)
    }

    @Test("Save Rejects Invalid ID")
    func testSaveRejectsInvalidID() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        // Create a track with an invalid ID manually
        let track = StudioTrack(
            id: "invalid-id-123",
            title: "Invalid ID Track",
            composer: "",
            audioFile: "audio.wav",
            duration: 1.0,
            createdAt: Date(),
            beatMap: nil
        )
        
        #expect(throws: StudioStore.StoreError.self) {
            try store.save(track)
        }
    }

    @Test("Save Rejects Out of Bounds Beats")
    func testSaveRejectsOutOfBoundsBeats() throws {
        let (store, rootDir) = try setupStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }
        
        let sourceURL = rootDir.appendingPathComponent("bounds-test.wav")
        try createTestAudioFile(at: sourceURL, duration: 1.0)
        var track = try store.importAudio(from: sourceURL)
        
        // Beat at 1.1s for a 1.0s audio file
        let map = BeatMap(beats: [0.1, 1.1], beatsPerBar: 4, firstDownbeat: 0)
        track.beatMap = map
        
        #expect(throws: StudioStore.StoreError.self) {
            try store.save(track)
        }
    }
}
