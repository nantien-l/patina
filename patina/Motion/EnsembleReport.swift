import Foundation

/// 協奏曲演完的「跟獨奏家黏得多緊」成績單。只有數字、不碰畫面和音訊，可以單獨測試。
///
/// 演奏中每 0.1 秒記一次「樂團比獨奏快了幾秒」（`AudioManager.orchestraLead`）和當時在第幾小節，
/// 演完整理成：每小節跟上 / 搶先 / 落後、黏住的比例、最長連續跟上幾小節、最大脫隊在哪裡、整體習慣搶還是拖。
nonisolated struct EnsembleReport: Equatable, Sendable {
    struct Sample: Equatable, Sendable {
        /// 第幾小節（地圖的小節編號，從 1 算）。
        var bar: Int
        /// 樂團比獨奏快了幾秒：正數 = 搶先，負數 = 落後。
        var lead: Double
    }

    enum BarResult: Equatable, Sendable {
        case together
        case ahead
        case behind
    }

    /// 差在這麼多秒以內就算「跟上」：大約是聽得出「不齊」的界線。
    static let togetherWindow = 0.08

    let samples: [Sample]

    init(samples: [Sample]) {
        self.samples = samples
    }

    var isEmpty: Bool { samples.isEmpty }

    /// 有黏住獨奏的時間比例（0…1）。
    var togetherShare: Double {
        guard !samples.isEmpty else { return 0 }
        return Double(samples.filter { abs($0.lead) <= Self.togetherWindow }.count) / Double(samples.count)
    }

    /// 每一小節的結果，照順序；用這一小節裡差距的中位數判斷，偶爾一瞬間的抖動不算。
    var barResults: [(bar: Int, result: BarResult)] {
        var order: [Int] = []
        var leads: [Int: [Double]] = [:]
        for sample in samples {
            if leads[sample.bar] == nil { order.append(sample.bar) }
            leads[sample.bar, default: []].append(sample.lead)
        }
        return order.map { bar in
            let sorted = leads[bar, default: [0]].sorted()
            let median = sorted[sorted.count / 2]
            let result: BarResult = abs(median) <= Self.togetherWindow ? .together : median > 0 ? .ahead : .behind
            return (bar, result)
        }
    }

    /// 最長連續跟上幾小節。
    var longestTogetherStreak: Int {
        var best = 0
        var run = 0
        for entry in barResults {
            run = entry.result == .together ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    /// 差最多的那一刻：差幾秒、在第幾小節。
    var biggestDrift: Sample? {
        samples.max { abs($0.lead) < abs($1.lead) }
    }

    /// 平均差幾秒（絕對值）。
    var averageGap: Double? {
        guard !samples.isEmpty else { return nil }
        return samples.map { abs($0.lead) }.reduce(0, +) / Double(samples.count)
    }

    /// 沒跟上的時候，比較常搶（+1）、比較常拖（−1），還是差不多（0）。
    var tendency: Int {
        let off = samples.filter { abs($0.lead) > Self.togetherWindow }
        guard off.count >= max(3, samples.count / 10) else { return 0 }
        let ahead = off.filter { $0.lead > 0 }.count
        let share = Double(ahead) / Double(off.count)
        return share > 0.65 ? 1 : share < 0.35 ? -1 : 0
    }

    var tendencyName: String {
        switch tendency {
        case 1: return "Rushing"
        case -1: return "Dragging"
        default: return "Balanced"
        }
    }

    /// 一句話的評等。
    var grade: String {
        switch togetherShare {
        case 0.9...: return "Glued to the Soloist"
        case 0.75..<0.9: return "In Good Company"
        case 0.5..<0.75: return "Chasing the Soloist"
        case 0.25..<0.5: return "Two Separate Concerts"
        default: return "The Soloist Left Without You"
        }
    }
}
