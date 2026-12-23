import Foundation
import AVFoundation

/// 樂曲工作室儲存管理：負責本機音檔的匯入、保存與刪除。
nonisolated struct StudioStore: Sendable {
    let folder: URL

    static var standard: StudioStore {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Studio")
        return StudioStore(folder: url)
    }

    enum StoreError: LocalizedError {
        case invalidID
        case invalidAudioFile
        case audioReadError(Error)
        case writeError(Error)
        case deleteError(Error)
        case missingAudioFile
        case invalidTrackData(String)

        var errorDescription: String? {
            switch self {
            case .invalidID: return "Invalid track ID."
            case .invalidAudioFile: return "The audio file is invalid or unsupported."
            case .audioReadError(let e): return "Failed to read audio file: \(e.localizedDescription)"
            case .writeError(let e): return "Failed to save track data: \(e.localizedDescription)"
            case .deleteError(let e): return "Failed to delete track: \(e.localizedDescription)"
            case .missingAudioFile: return "Audio file is missing from the track folder."
            case .invalidTrackData(let reason): return "Invalid track data: \(reason)"
            }
        }
    }

    /// 載入所有儲存的曲目。
    func load() throws -> [StudioTrack] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        
        let contents = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        var tracks: [StudioTrack] = []

        for dir in contents {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, let id = dir.lastPathComponent as String?, StudioTrack.isStudioID(id) else {
                continue
            }

            do {
                let trackDir = dir
                let jsonURL = trackDir.appendingPathComponent("track.json")
                let data = try Data(contentsOf: jsonURL)
                let track = try JSONDecoder().decode(StudioTrack.self, from: data)
                
                // 驗證 ID 是否匹配
                guard track.id == id else { continue }
                
                // 驗證音檔是否存在且路徑合法
                guard let audioURL = audioURL(id: track.id, file: track.audioFile),
                      fm.fileExists(atPath: audioURL.path) else { continue }
                
                tracks.append(track)
            } catch {
                // 忽略個別損壞的項目
                continue
            }
        }

        return tracks.sorted { $0.createdAt > $1.createdAt }
    }

    /// 匯入音檔並建立新曲目。
    func importAudio(from source: URL) throws -> StudioTrack {
        let fm = FileManager.default
        
        // 處理 Security Scoped Resource
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }

        // 1. 驗證副檔名
        let ext = source.pathExtension.lowercased()
        let supported = ["m4a", "mp3", "wav", "aif", "aiff", "caf"]
        guard supported.contains(ext) else {
            throw StoreError.invalidAudioFile
        }

        // 2. 建立目錄
        let id = StudioTrack.makeID()
        let trackDir = folder.appendingPathComponent(id, isDirectory: true)
        
        // 確保父目錄存在
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: trackDir, withIntermediateDirectories: true)

        do {
            // 3. 複製音檔
            let audioFileName = "audio.\(ext)"
            let destinationURL = trackDir.appendingPathComponent(audioFileName)
            try fm.copyItem(at: source, to: destinationURL)

            // 4. 使用 AVAudioFile 驗證可讀性與獲取資訊
            let audioFile = try AVAudioFile(forReading: destinationURL)
            let sampleRate = audioFile.fileFormat.sampleRate
            let channelCount = audioFile.fileFormat.channelCount
            let frameCount = audioFile.length
            
            guard frameCount > 0, frameCount <= UInt32.max, (channelCount == 1 || channelCount == 2) else {
                throw StoreError.invalidAudioFile
            }
            
            let duration = Double(frameCount) / sampleRate
            guard duration.isFinite && duration > 0 else {
                throw StoreError.invalidAudioFile
            }

            // 5. 建立 StudioTrack
            let title = source.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = title.isEmpty ? "Untitled" : title

            let track = StudioTrack(
                id: id,
                title: finalTitle,
                composer: "",
                audioFile: audioFileName,
                duration: duration,
                createdAt: Date(),
                beatMap: nil
            )

            // 6. 保存 JSON
            try save(track)
            return track

        } catch {
            // 失敗時清理目錄
            try? fm.removeItem(at: trackDir)
            if let storeError = error as? StoreError {
                throw storeError
            } else {
                throw StoreError.audioReadError(error)
            }
        }
    }

    /// 保存曲目資訊。
    func save(_ track: StudioTrack) throws {
        // 驗證 ID
        guard StudioTrack.isStudioID(track.id) else {
            throw StoreError.invalidID
        }

        // 驗證基本資料
        guard track.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw StoreError.invalidTrackData("Title cannot be empty.")
        }
        guard track.duration > 0, track.duration.isFinite else {
            throw StoreError.invalidTrackData("Invalid duration.")
        }

        let fm = FileManager.default
        let trackDir = folder.appendingPathComponent(track.id, isDirectory: true)
        
        // 驗證目錄與音檔
        guard fm.fileExists(atPath: trackDir.path) else {
            throw StoreError.invalidID
        }
        let audioURL = audioURL(id: track.id, file: track.audioFile)
        guard let validAudioURL = audioURL, fm.fileExists(atPath: validAudioURL.path) else {
            throw StoreError.missingAudioFile
        }

        // 驗證拍點地圖（若存在）
        if let map = track.beatMap {
            // 必須符合 isReady (包含 validate() 與 duration 檢查)
            guard track.isReady else {
                let validation = map.validate()
                if !validation.isEmpty {
                    throw StoreError.invalidTrackData("Invalid beat map: \(validation.map { $0.description }.joined(separator: ", "))")
                } else {
                    throw StoreError.invalidTrackData("Beats must be within [0, duration) range.")
                }
            }
        }

        do {
            let data = try JSONEncoder().encode(track)
            let jsonURL = trackDir.appendingPathComponent("track.json")
            try data.write(to: jsonURL, options: .atomic)
        } catch {
            throw StoreError.writeError(error)
        }
    }

    /// 刪除曲目及其所有檔案。
    func delete(id: String) throws {
        guard StudioTrack.isStudioID(id) else {
            throw StoreError.invalidID
        }
        
        let fm = FileManager.default
        let trackDir = folder.appendingPathComponent(id, isDirectory: true)
        
        guard fm.fileExists(atPath: trackDir.path) else { return }
        
        do {
            try fm.removeItem(at: trackDir)
        } catch {
            throw StoreError.deleteError(error)
        }
    }

    /// 獲取音檔路徑。
    func audioURL(id: String, file: String) -> URL? {
        guard StudioTrack.isStudioID(id) else { return nil }
        
        // 防止路徑穿越：file 不應包含路徑分隔符
        if file.contains("/") || file.contains("..") {
            return nil
        }
        
        let trackDir = folder.appendingPathComponent(id, isDirectory: true)
        return trackDir.appendingPathComponent(file)
    }
}
