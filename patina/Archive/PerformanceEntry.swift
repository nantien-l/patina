import Foundation
import SwiftData

/// 檔案館裡的一筆演出。常用來排序、篩選的欄位直接存，完整紀錄存成 JSON。
@Model
final class PerformanceEntry {
    var id: UUID = UUID()
    var pieceID: String = ""
    var date: Date = Date()
    var duration: Double = 0
    var averageBPM: Double?
    var averageOffset: Double?
    var score: Int?
    var beatCount: Int = 0
    /// 演出時的場地（Venue.rawValue）。
    var venue: String = ""
    @Attribute(.externalStorage) var logData: Data = Data()
    /// REC 錄下的影片檔名（在 `PerformanceVideoStore.folder` 裡）；沒錄是 nil。
    var videoFileName: String?
    var studioTitle: String?
    var studioComposer: String?

    init(log: PerformanceLog, venue: Venue) {
        pieceID = log.pieceID
        date = log.startedAt
        duration = log.duration
        averageBPM = log.averageBPM
        averageOffset = log.averageOffset
        score = log.score
        beatCount = log.beats.count
        self.venue = venue.rawValue
        logData = (try? log.encoded()) ?? Data()
    }

    /// 完整紀錄；讀不出來是 nil。
    var log: PerformanceLog? { try? PerformanceLog.decode(logData) }

    var program: Repertoire.Program? { Repertoire.locate(pieceID) }

    var displayTitle: String {
        if let program = program {
            return "\(program.work.title) · \(program.movementTitle)"
        }
        if let title = studioTitle {
            return title
        }
        if StudioTrack.isStudioID(pieceID) {
            return "My recording"
        }
        return pieceID
    }

    var displayComposer: String {
        if let program = program {
            return program.work.composer
        }
        return studioComposer ?? ""
    }

    /// 影片檔案真的在（錄好了）。
    var videoURL: URL? {
        PerformanceVideoStore.exists(videoFileName) ? videoFileName.map(PerformanceVideoStore.url(for:)) : nil
    }
}

/// 檔案館的讀寫。
enum Archive {
    /// 存一筆，回傳存好的那筆，和它是不是這首曲子的新紀錄（第一次演出不算新紀錄）。
    @discardableResult
    static func save(_ log: PerformanceLog, venue: Venue,
                     in context: ModelContext, studioPiece: Piece? = nil) -> (entry: PerformanceEntry, isNewBest: Bool) {
        let previousBest = bestScore(for: log.pieceID, in: context)
        let entry = PerformanceEntry(log: log, venue: venue)
        
        if StudioTrack.isStudioID(log.pieceID), let piece = studioPiece, piece.id == log.pieceID {
            entry.studioTitle = piece.title
            entry.studioComposer = piece.composer.isEmpty ? nil : piece.composer
        }
        
        context.insert(entry)
        try? context.save()
        guard let score = log.score, let previousBest else { return (entry, false) }
        return (entry, score > previousBest)
    }

    /// 刪掉一筆，連同它的影片。
    static func delete(_ entry: PerformanceEntry, in context: ModelContext) {
        PerformanceVideoStore.delete(entry.videoFileName)
        context.delete(entry)
        try? context.save()
    }

    /// 片段改名前存的演出改成新代號，同一段的紀錄才會排在一起、比得到最佳分數。
    static func migrateRenamedPieces(in context: ModelContext) {
        let old = Array(Repertoire.renamedIDs.keys)
        let descriptor = FetchDescriptor<PerformanceEntry>(predicate: #Predicate<PerformanceEntry> { old.contains($0.pieceID) })
        let entries = (try? context.fetch(descriptor)) ?? []
        guard !entries.isEmpty else { return }
        for entry in entries { entry.pieceID = Repertoire.currentID(entry.pieceID) }
        try? context.save()
    }

    /// 分數的算法改過（2026-12-21 穩定度不再把漏拍、回彈、收拍算成不穩）：舊的紀錄用新算法重算一次。
    static func recomputeScoresIfNeeded(in context: ModelContext) {
        let version = 2
        let key = "archiveScoreVersion"
        guard UserDefaults.standard.integer(forKey: key) < version else { return }
        let entries = (try? context.fetch(FetchDescriptor<PerformanceEntry>())) ?? []
        for entry in entries {
            guard let log = entry.log else { continue }
            entry.score = log.score
        }
        try? context.save()
        UserDefaults.standard.set(version, forKey: key)
    }

    static func bestScore(for pieceID: String, in context: ModelContext) -> Int? {
        let descriptor = FetchDescriptor<PerformanceEntry>(predicate: #Predicate<PerformanceEntry> { $0.pieceID == pieceID })
        return ((try? context.fetch(descriptor)) ?? []).compactMap(\.score).max()
    }
}
