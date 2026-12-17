import Foundation

/// 拍點地圖：一段錄音裡「每一拍」發生在第幾秒。
///
/// 現場錄音沒有節拍器，速度會浮動，所以不能用「BPM × 時間」去算拍子在哪裡，
/// 而是把每一拍的時間點逐一記下來。兩拍之間用直線內插，
/// 例如第 3.5 拍就是第 3 拍和第 4 拍時間的正中間。
///
/// 「拍」指的是使用者實際要揮的拍子。例如〈英雄〉開頭通常打一小節一拍，
/// 那麼 `beatsPerBar` 就填 1，每個小節只記一個時間點。
nonisolated struct BeatMap: Codable, Equatable, Sendable {
    /// 每一拍在錄音中的時間（秒，從音檔開頭算起），必須嚴格遞增。
    var beats: [Double]
    /// 一小節揮幾拍（指揮實際打的拍數）。
    var beatsPerBar: Int = 4
    /// 第一個「小節第 1 拍」是 `beats` 裡的第幾個（從 0 算）。
    /// 錄音若從弱起拍開始，就填弱起拍的數量；沒有弱起拍填 0。
    var firstDownbeat: Int = 0
    /// 第一拍之前若有弱起的音（例如第一拍前就先出來的幾個音），填它們從第幾秒開始。
    /// 從第一拍起奏時，這段會先播，讓第一拍剛好落在預測的時刻。沒有就省略。
    var pickupStart: Double?
    /// 指揮時，地圖上的「一拍」要揮幾下。例如地圖一小節只記一個拍點、你想一小節揮兩下，就填 2。
    /// 省略時，起奏會依你空拍的速度自動判斷。
    var swingsPerBeat: Int?

    init(beats: [Double], beatsPerBar: Int = 4, firstDownbeat: Int = 0,
         pickupStart: Double? = nil, swingsPerBeat: Int? = nil) {
        self.beats = beats
        self.beatsPerBar = beatsPerBar
        self.firstDownbeat = firstDownbeat
        self.pickupStart = pickupStart
        self.swingsPerBeat = swingsPerBeat
    }

    // 讓 JSON 裡 beatsPerBar / firstDownbeat 可以省略。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        beats = try c.decode([Double].self, forKey: .beats)
        beatsPerBar = try c.decodeIfPresent(Int.self, forKey: .beatsPerBar) ?? 4
        firstDownbeat = try c.decodeIfPresent(Int.self, forKey: .firstDownbeat) ?? 0
        pickupStart = try c.decodeIfPresent(Double.self, forKey: .pickupStart)
        swingsPerBeat = try c.decodeIfPresent(Int.self, forKey: .swingsPerBeat)
    }

    /// 固定速度的假地圖，只在還沒標拍點時拿來測試。
    static func constant(bpm: Double, duration: Double, beatsPerBar: Int = 4) -> BeatMap {
        let step = 60.0 / bpm
        let count = max(2, Int(duration / step) + 1)
        return BeatMap(beats: (0..<count).map { Double($0) * step }, beatsPerBar: beatsPerBar)
    }

    var count: Int { beats.count }
    var lastBeatIndex: Int { beats.count - 1 }

    // MARK: - 檢查

    enum Problem: Error, CustomStringConvertible {
        case tooFewBeats
        case notIncreasing(index: Int)
        case badBeatsPerBar
        case badFirstDownbeat
        case badPickupStart

        var description: String {
            switch self {
            case .tooFewBeats: return "拍點至少要有 2 個"
            case .notIncreasing(let i): return "第 \(i) 拍的時間沒有比前一拍晚"
            case .badBeatsPerBar: return "beatsPerBar 必須 ≥ 1"
            case .badFirstDownbeat: return "firstDownbeat 超出拍點範圍"
            case .badPickupStart: return "pickupStart 必須在 0 秒和第一拍之間"
            }
        }
    }

    /// 回傳發現的問題；空陣列代表地圖可以用。
    func validate() -> [Problem] {
        var problems: [Problem] = []
        if beats.count < 2 { problems.append(.tooFewBeats) }
        for i in beats.indices.dropFirst() where beats[i] <= beats[i - 1] {
            problems.append(.notIncreasing(index: i))
        }
        if beatsPerBar < 1 { problems.append(.badBeatsPerBar) }
        if firstDownbeat < 0 || firstDownbeat >= max(beats.count, 1) { problems.append(.badFirstDownbeat) }
        if let p = pickupStart, p < 0 || p > (beats.first ?? 0) { problems.append(.badPickupStart) }
        return problems
    }

    // MARK: - 拍 ⇄ 秒

    /// 「第幾拍」（可以有小數）對應到錄音的第幾秒。
    /// 超出範圍時，用最前面或最後面那一拍的間隔往外延伸。
    func time(atBeat beat: Double) -> Double {
        guard beats.count >= 2 else { return beats.first ?? 0 }
        let i = min(max(Int(beat.rounded(.down)), 0), beats.count - 2)
        let fraction = beat - Double(i)
        return beats[i] + fraction * (beats[i + 1] - beats[i])
    }

    /// 錄音的第幾秒對應到「第幾拍」（有小數），是 `time(atBeat:)` 的反向。
    func beat(atTime time: Double) -> Double {
        guard beats.count >= 2 else { return 0 }
        let i = segmentIndex(containing: time)
        return Double(i) + (time - beats[i]) / (beats[i + 1] - beats[i])
    }

    /// 找出 time 落在哪兩拍之間，回傳前一拍的編號（範圍 0...count-2）。
    private func segmentIndex(containing time: Double) -> Int {
        var low = 0
        var high = beats.count - 1
        // 二分搜尋：找最後一個 beats[i] <= time
        while low < high {
            let mid = (low + high + 1) / 2
            if beats[mid] <= time { low = mid } else { high = mid - 1 }
        }
        return min(low, beats.count - 2)
    }

    // MARK: - 速度

    /// 第 index 拍到下一拍的間隔（秒）。
    func interval(afterBeat index: Int) -> Double {
        guard beats.count >= 2 else { return 0.5 }
        let i = min(max(index, 0), beats.count - 2)
        return beats[i + 1] - beats[i]
    }

    /// 錄音在某一拍附近原本的速度（BPM），取前後 `window` 個間隔平均，讓數字比較穩。
    func recordedBPM(atBeat beat: Double, window: Int = 2) -> Double {
        guard beats.count >= 2 else { return 120 }
        let center = Int(beat.rounded(.down))
        let from = min(max(center - window + 1, 0), beats.count - 2)
        let to = min(max(center + window, from + 1), beats.count - 1)
        let seconds = (beats[to] - beats[from]) / Double(to - from)
        return 60.0 / seconds
    }

    // MARK: - 小節與拍號

    /// 第 index 拍是第幾小節的第幾拍（都從 1 算）。弱起拍的小節編號是 0。
    func barAndBeat(ofBeat index: Int) -> (bar: Int, beat: Int) {
        let offset = index - firstDownbeat
        let bpb = max(beatsPerBar, 1)
        let bar = Int((Double(offset) / Double(bpb)).rounded(.down))
        let beatInBar = offset - bar * bpb
        return (bar + 1, beatInBar + 1)
    }

    /// 這一拍是不是小節的第 1 拍。
    func isDownbeat(_ index: Int) -> Bool {
        barAndBeat(ofBeat: index).beat == 1
    }

    /// 在 time 之後（含）的第一個整數拍；續奏時用來決定從哪一拍接回去。
    func nextBeatIndex(atOrAfter time: Double, tolerance: Double = 0.03) -> Int? {
        beats.firstIndex { $0 >= time - tolerance }
    }
}
