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

    /// 還沒打到曲尾：最後一拍之後，剩下的音樂明顯比拍子的間隔長。
    /// 曲尾的延長音、靜音和掌聲不算，所以至少要剩十秒，也至少要剩三拍。
    func isUnfinished(duration: Double) -> Bool {
        guard let last = taps.last else { return false }
        let recent = Array(taps.suffix(5))
        let gap = zip(recent.dropFirst(), recent).map { $0 - $1 }.max() ?? 0
        return duration - last > max(10, gap * 3)
    }

    /// 套用平移後每一拍的時間，附上它在 `taps` 裡的位置（進度條用）。
    func shiftedMarks(duration: Double) -> [StudioTimeline.Mark] {
        cleanedEntries(duration: duration).map { StudioTimeline.Mark(index: $0.originalIndex, time: $0.time) }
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
    /// 第一拍可以比原本的位置早按這麼多秒。
    static let earlyAllowance = 0.15

    let index: Int
    let targetTime: Double
    /// 從第幾秒開始收拍：比目標早一點，但不超過和前一拍的中點，跟著打前一拍不會被當成這一拍。
    let acceptFrom: Double
    
    var playbackStart: Double {
        max(0, targetTime - 3)
    }
    
    init?(draft: StudioDraft, index: Int, duration: Double) {
        guard index >= 0, index < draft.taps.count else { return nil }
        let time = draft.taps[index]
        guard time.isFinite, time >= 0, time < duration else { return nil }
        
        self.index = index
        self.targetTime = time
        let previousGap = index > 0 ? time - draft.taps[index - 1] : .infinity
        self.acceptFrom = max(0, time - min(Self.earlyAllowance, previousGap / 2))
    }
    
    func accepts(_ sourceTime: Double) -> Bool {
        sourceTime.isFinite && sourceTime >= acceptFrom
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

/// 錄製暫停後要從哪裡接回去：從最後一拍前面幾秒開始放，讓人先跟上音樂。
/// 每次都看當下的草稿，所以暫停時 Undo 或刪拍後，會從剩下的最後一拍接。
nonisolated struct StudioResume: Equatable, Sendable {
    static let leadIn = 3.0

    let playbackStart: Double
    /// 從第幾秒開始收拍；還沒有任何拍點時不限制。
    let acceptFrom: Double?

    init(draft: StudioDraft, pausedAt: Double, retake: StudioRetake?) {
        if let retake, draft.taps.count <= retake.index {
            // 重錄還沒補到拍：照原本的重錄規則再來一次。
            playbackStart = retake.playbackStart
            acceptFrom = retake.acceptFrom
        } else if let last = draft.taps.last {
            // 預備時跟著打最後一拍不能重複記；真正的下一拍早一點按也要收得到。
            // 所以從最近幾拍中最短間隔的一半開始收。
            let recent = Array(draft.taps.suffix(5))
            let gap = zip(recent.dropFirst(), recent).map { $0 - $1 }.min() ?? 0.5
            playbackStart = max(0, last - Self.leadIn)
            acceptFrom = last + min(0.5, max(0.08, gap / 2))
        } else {
            playbackStart = max(0, pausedAt - Self.leadIn)
            acceptFrom = nil
        }
    }

    func accepts(_ sourceTime: Double) -> Bool {
        sourceTime.isFinite && sourceTime >= (acceptFrom ?? 0)
    }

    /// 開始收拍前，實際還要等幾秒；太短時由播放端補足。
    func wait(rate: Double) -> Double {
        ((acceptFrom ?? playbackStart) - playbackStart) / max(0.1, rate)
    }
}
