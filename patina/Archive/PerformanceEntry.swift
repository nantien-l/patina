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
}

/// 檔案館的讀寫。
enum Archive {
    /// 存一筆，回傳它是不是這首曲子的新紀錄（第一次演出不算新紀錄）。
    @discardableResult
    static func save(_ log: PerformanceLog, venue: Venue, in context: ModelContext) -> Bool {
        let previousBest = bestScore(for: log.pieceID, in: context)
        context.insert(PerformanceEntry(log: log, venue: venue))
        try? context.save()
        guard let score = log.score, let previousBest else { return false }
        return score > previousBest
    }

    static func bestScore(for pieceID: String, in context: ModelContext) -> Int? {
        let descriptor = FetchDescriptor<PerformanceEntry>(predicate: #Predicate<PerformanceEntry> { $0.pieceID == pieceID })
        return ((try? context.fetch(descriptor)) ?? []).compactMap(\.score).max()
    }
}
