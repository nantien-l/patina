import Foundation

/// 個人曲目：使用者匯入的音檔及其標記的拍點。
nonisolated struct StudioTrack: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var composer: String
    var audioFile: String
    var duration: Double
    let createdAt: Date
    var beatMap: BeatMap?
    var draft: StudioDraft?

    static func makeID() -> String {
        "studio-\(UUID().uuidString.lowercased())"
    }

    static func isStudioID(_ id: String) -> Bool {
        guard id.hasPrefix("studio-") else { return false }
        let uuidPart = id.dropFirst(7)
        return UUID(uuidString: uuidPart.uppercased()) != nil
    }

    /// 檢查地圖是否有效且符合音檔長度。
    var isReady: Bool {
        guard let map = beatMap else { return false }
        // 1. 基礎驗證（拍數 >= 2, 遞增, 拍號 >= 1, firstDownbeat 範圍）
        guard map.validate().isEmpty else { return false }
        // 2. 檢查時間是否有限且在音檔範圍內 [0, duration)
        for beat in map.beats {
            if !beat.isFinite || beat < 0 || beat >= duration {
                return false
            }
        }
        return true
    }

    /// 檢查是否有已儲存的拍點草稿。
    var hasSavedDraft: Bool {
        guard let draft = draft else { return false }
        return !draft.taps.isEmpty
    }

    /// 用於試聽校正的曲目。若尚未準備好，則提供 120 BPM 的假地圖。
    var playbackPiece: Piece {
        if isReady {
            return readyPiece!
        } else {
            return Piece(
                id: id,
                title: title,
                composer: composer,
                audioFile: audioFile,
                beatMap: .constant(bpm: 120, duration: duration),
                isPlaceholder: true
            )
        }
    }

    /// 正式可用的曲目。
    var readyPiece: Piece? {
        guard isReady, let map = beatMap else { return nil }
        var piece = Piece(
            id: id,
            title: title,
            composer: composer,
            audioFile: audioFile,
            beatMap: map,
            concerto: nil
        )
        piece.handTapped = true
        return piece
    }
}

/// 拍點錄製草稿。
nonisolated struct StudioDraft: Codable, Equatable, Sendable {
    var taps: [Double] = []
    var beatsPerBar: Int = 1
    var firstDownbeat: Int = 0
    var shiftMs: Double = 0

    init() {}

    init(map: BeatMap? = nil) {
        if let map = map {
            self.taps = map.beats
            self.beatsPerBar = map.beatsPerBar
            self.firstDownbeat = map.firstDownbeat
        }
    }

    /// 錄製拍點。提前最多 300 毫秒會歸零；早於此值、非有限值、越界、倒序及小於 80 毫秒的連點仍拒絕。
    mutating func record(_ time: Double, duration: Double) {
        guard time.isFinite, time >= -0.3 else { return }
        let normalizedTime = max(0.0, time)
        guard normalizedTime < duration else { return }
        if let last = taps.last {
            guard normalizedTime > last, (normalizedTime - last) >= 0.08 else { return }
        }
        taps.append(normalizedTime)
    }

    enum BeatMove {
        case earlier, later
    }

    mutating func moveBeat(at index: Int, direction: BeatMove, duration: Double) -> Bool {
        guard index >= 0, index < taps.count else { return false }
        
        let delta = (direction == .earlier) ? -0.010 : 0.010
        var newTime = taps[index] + delta
        
        // 修正浮點誤差：若接近 0 則歸零
        if abs(newTime) < 1e-9 {
            newTime = 0
        }
        
        guard newTime.isFinite, newTime >= 0, newTime < duration else { return false }
        
        if index > 0 {
            if (newTime - taps[index - 1]) < 0.080 - 1e-9 { return false }
        }
        if index < taps.count - 1 {
            if (taps[index + 1] - newTime) < 0.080 - 1e-9 { return false }
        }
        
        taps[index] = newTime
        return true
    }

    mutating func deleteBeat(at index: Int) -> Bool {
        guard index >= 0, index < taps.count else { return false }
        
        taps.remove(at: index)
        
        if index < firstDownbeat {
            firstDownbeat -= 1
        } else if index == firstDownbeat {
            firstDownbeat = min(firstDownbeat, max(0, taps.count - 1))
        }
        
        if taps.isEmpty {
            firstDownbeat = 0
        }
        
        return true
    }

    mutating func insertBeat(after index: Int) -> Bool {
        guard index >= 0, index < taps.count - 1 else { return false }
        
        let current = taps[index]
        let next = taps[index + 1]
        let interval = next - current
        
        guard interval >= 0.160 - 1e-9 else { return false }
        
        let mid = (current + next) / 2.0
        taps.insert(mid, at: index + 1)
        
        if index + 1 <= firstDownbeat {
            firstDownbeat += 1
        }
        
        return true
    }

    mutating func truncateForRecording(from index: Int) -> Bool {
        guard index >= 0, index <= taps.count else { return false }
        taps = Array(taps.prefix(index))
        return true
    }

    mutating func adjustFirstDownbeat(delta: Int) {
        let count = taps.count
        guard count > 0 else { return }
        
        if delta < 0 {
            if firstDownbeat >= count {
                firstDownbeat = count - 1
            } else {
                firstDownbeat = max(0, firstDownbeat - 1)
            }
        } else if delta > 0 {
            if firstDownbeat < 0 {
                firstDownbeat = 0
            } else if firstDownbeat >= count {
                firstDownbeat += 1
            } else {
                firstDownbeat = min(count - 1, firstDownbeat + 1)
            }
        }
    }

    func canMoveBeat(at index: Int, direction: BeatMove, duration: Double) -> Bool {
        var copy = self
        return copy.moveBeat(at: index, direction: direction, duration: duration)
    }

    func canInsertBeat(after index: Int) -> Bool {
        var copy = self
        return copy.insertBeat(after: index)
    }

    mutating func undo() {

        if !taps.isEmpty { taps.removeLast() }
        firstDownbeat = min(firstDownbeat, max(0, taps.count - 1))
    }

    mutating func clear() {
        taps = []
        firstDownbeat = 0
        shiftMs = 0
    }

    private func cleanedEntries(duration: Double) -> [(originalIndex: Int, time: Double)] {
        // 先按原始時間去重，避免平移到邊界時把不同拍點合併。
        var result: [(originalIndex: Int, time: Double)] = []
        for (index, t) in taps.enumerated() where t >= 0 && t < duration {
            let ms = (t * 1000).rounded()
            if result.last?.time == ms { continue }
            result.append((index, ms))
        }

        // 每拍在音檔兩端各預留足夠的毫秒位置，確保時間嚴格遞增。
        let end = (duration * 1000).rounded(.up)
        for i in result.indices {
            let latest = end - Double(result.count - i)
            let shifted = result[i].time + shiftMs.rounded()
            result[i].time = min(latest, max(Double(i), shifted)) / 1000
        }
        return result
    }

    /// 套用平移並保留毫秒精度。
    func cleanedBeats(duration: Double) -> [Double] {
        cleanedEntries(duration: duration).map { $0.time }
    }

    /// 修正平移後的強拍索引。
    func resolvedFirstDownbeat(duration: Double) -> Int? {
        guard firstDownbeat >= 0, firstDownbeat < taps.count else { return nil }
        
        let entries = cleanedEntries(duration: duration)
        let bpb = max(1, min(12, beatsPerBar))
        
        for (index, entry) in entries.enumerated() {
            if entry.originalIndex >= firstDownbeat && (entry.originalIndex - firstDownbeat) % bpb == 0 {
                return index
            }
        }
        return nil
    }

    /// 獲取清理後的拍點預覽（最多 limit 個）。
    func previewBeats(duration: Double, limit: Int = 32) -> [Double] {
        guard limit > 0 else { return [] }
        let beats = cleanedBeats(duration: duration)
        return Array(beats.suffix(limit))
    }

    /// 嘗試建立地圖。
    func makeMap(duration: Double) -> BeatMap? {
        let beats = cleanedBeats(duration: duration)
        guard beats.count >= 2 else { return nil }
        
        // 拍號限制 1-12
        let bpb = max(1, min(12, beatsPerBar))
        
        // 修正強拍索引
        guard let resolvedDownbeat = resolvedFirstDownbeat(duration: duration) else { return nil }
        
        let map = BeatMap(
            beats: beats,
            beatsPerBar: bpb,
            firstDownbeat: resolvedDownbeat
        )
        
        // 最終驗證
        guard map.validate().isEmpty else { return nil }
        return map
    }
}

/// 指定位置重錄的設定。
nonisolated struct StudioRetake: Equatable, Sendable {
    let index: Int
    let targetTime: Double
    
    var playbackStart: Double {
        max(0, targetTime - 3)
    }
    
    init?(draft: StudioDraft, index: Int, duration: Double) {
        guard index >= 0, index < draft.taps.count else { return nil }
        let time = draft.taps[index]
        guard time.isFinite, time >= 0, time < duration else { return nil }
        
        self.index = index
        self.targetTime = time
    }
    
    func accepts(_ sourceTime: Double) -> Bool {
        sourceTime.isFinite && sourceTime >= targetTime
    }
}

/// 儲存計畫：決定是否需要寫入檔案以及儲存後的行為。
nonisolated struct StudioSavePlan: Equatable, Sendable {
    enum Intent: Equatable, Sendable {
        case close, background, commit
    }

    enum Failure: Error, Equatable, Sendable {
        case emptyTitle
        case invalidMap
    }

    let track: StudioTrack?
    let canDismiss: Bool
    let isCommit: Bool

    /// 儲存結果。
    struct Result: Equatable, Sendable {
        let track: StudioTrack?
        let isCommit: Bool
        let canDismiss: Bool
    }

    /// 執行儲存計畫並寫入檔案。
    static func execute(
        track: StudioTrack,
        title: String,
        composer: String,
        draft: StudioDraft,
        intent: Intent,
        didCommit: Bool,
        write: (StudioTrack) throws -> Void
    ) throws -> Result {
        let plan = try make(track: track, title: title, composer: composer, draft: draft, intent: intent, didCommit: didCommit)
        
        if let updatedTrack = plan.track {
            try write(updatedTrack)
        }
        
        return Result(
            track: plan.track,
            isCommit: plan.isCommit,
            canDismiss: plan.canDismiss
        )
    }

    /// 計算儲存計畫。

    static func make(
        track: StudioTrack,
        title: String,
        composer: String,
        draft: StudioDraft,
        intent: Intent,
        didCommit: Bool
    ) throws -> StudioSavePlan {
        // 1. 若已正式提交成功，則不寫入且允許關閉。
        if didCommit {
            return StudioSavePlan(track: nil, canDismiss: true, isCommit: false)
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTitleEmpty = trimmedTitle.isEmpty

        // 2. 標題檢查
        if isTitleEmpty {
            if intent == .close || intent == .commit {
                throw Failure.emptyTitle
            }
            // background 時沿用原曲名，不拋錯。
        }

        // 3. 建立候選副本
        var candidate = track
        candidate.title = isTitleEmpty ? track.title : trimmedTitle
        candidate.composer = composer

        let baselineDraft = track.draft ?? StudioDraft(map: track.beatMap)
        let hasDraftChanged = draft != baselineDraft

        // 4. 處理草稿與地圖
        if intent == .commit {
            let map = draft.makeMap(duration: track.duration)
            if let map = map {
                // 有效地圖：正式寫入並清空草稿。
                candidate.beatMap = map
                candidate.draft = nil
                return StudioSavePlan(track: candidate, canDismiss: true, isCommit: true)
            } else {
                // 無效地圖：若已有正式地圖，則禁止覆蓋並拋錯。
                if track.beatMap != nil {
                    throw Failure.invalidMap
                }
                // 若原先就沒地圖，則退化為保存草稿。
            }
        }

        // 5. 保存草稿（close 或 background）
        if hasDraftChanged {
            candidate.draft = track.beatMap != nil && draft == StudioDraft(map: track.beatMap) ? nil : draft
        }

        // 6. 判斷是否需要寫入
        // 若僅修改曲名/作曲家，或修改了草稿，則需要寫入。
        let needsWrite = (candidate.title != track.title) || 
                         (candidate.composer != track.composer) || 
                         hasDraftChanged

        if !needsWrite {
            return StudioSavePlan(track: nil, canDismiss: (intent == .close), isCommit: false)
        }

        return StudioSavePlan(
            track: candidate,
            canDismiss: (intent == .close),
            isCommit: false
        )
    }

    /// 檢查是否有未儲存的變更。
    static func hasChanges(track: StudioTrack, title: String, composer: String, draft: StudioDraft) -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let baselineDraft = track.draft ?? StudioDraft(map: track.beatMap)
        return trimmedTitle != track.title || 
               composer != track.composer || 
               draft != baselineDraft
    }
}
