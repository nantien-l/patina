import Foundation

/// 「抓第一拍」小遊戲的裁判：一首片段、一回合。
///
/// 規則很簡單，像 Chrome 的小恐龍：
/// - 只能揮在每小節的第 1 拍（拍點地圖記的下拍）。揮中就得分。
/// - 揮在第 2、3、4 拍，或第 1 拍偏太多，直接出局。
/// - 第 1 拍來了卻沒揮，也出局。
/// - 片段開頭幾小節是暖身：漏拍、揮錯都不算，揮中照樣得分。
///
/// 全部用「錄音時間」（音檔第幾秒）判斷，所以和播放速度、手機延遲無關；
/// 換算成真實秒數時才除以播放速度。
nonisolated struct DownbeatRound: Equatable, Sendable {

    enum Death: Equatable, Sendable {
        /// 揮在第 beat 拍（2…meter）。
        case wrongBeat(bar: Int, beat: Int)
        /// 離第 1 拍太早（秒，真實時間）。
        case early(bar: Int, seconds: Double)
        /// 離第 1 拍太晚（秒，真實時間）。
        case late(bar: Int, seconds: Double)
        /// 第 1 拍來了沒揮。
        case missed(bar: Int)

        /// 死在第幾小節（從 1 算）。
        var bar: Int {
            switch self {
            case .wrongBeat(let bar, _), .early(let bar, _), .late(let bar, _), .missed(let bar): return bar
            }
        }
    }

    enum Event: Equatable, Sendable {
        /// 揮中第 bar 小節（從 1 算）的第 1 拍；offset 正數 = 晚、負數 = 早（真實秒數）。
        case hit(bar: Int, offset: Double, perfect: Bool)
        /// 暖身時揮錯，不算。
        case warmupSlip
        /// 不在判定範圍（弱起、曲尾、同一拍揮第二下）。
        case ignored
        case died(Death)
    }

    let map: BeatMap
    /// 一小節幾拍（判斷「揮在第幾拍」用）。地圖常常一小節只記一個點，所以分開給。
    let meter: Int
    /// 播放速度倍率；判定窗口用真實秒數算。
    let rate: Double
    /// 前幾小節是暖身。
    let warmupBars: Int

    /// 下一個該揮的小節（從 0 算）。
    private(set) var nextBar = 0
    private(set) var hits = 0
    private(set) var perfects = 0
    private(set) var death: Death?

    /// 「完美」的範圍（真實秒數）。
    static let perfectWindow = 0.06
    /// 漏拍多等這麼久才判（真實秒數）：揮拍偵測要等動作的峰值過了才回報，
    /// 最多約晚 0.08 秒，太早判會把「偏晚但有揮中」當成漏拍。
    static let missGrace = 0.12

    init(map: BeatMap, meter: Int, rate: Double = 1, warmupBars: Int? = nil) {
        self.map = map
        self.meter = max(meter, 1)
        self.rate = max(rate, 0.1)
        let firstBarSeconds = map.time(atBeat: Double(map.firstDownbeat + max(map.beatsPerBar, 1)))
            - map.time(atBeat: Double(map.firstDownbeat))
        // 慢的曲子一小節就夠暖身，快的給兩小節。
        self.warmupBars = warmupBars ?? (firstBarSeconds / max(rate, 0.1) < 2 ? 2 : 1)
    }

    // MARK: - 小節 ⇄ 錄音時間

    private var stride: Int { max(map.beatsPerBar, 1) }

    /// 地圖裡有幾個小節的下拍。
    var barCount: Int {
        guard map.count > map.firstDownbeat else { return 0 }
        return (map.count - 1 - map.firstDownbeat) / stride + 1
    }

    /// 第 bar 小節（從 0 算）下拍的錄音時間。
    func downbeatTime(_ bar: Int) -> Double {
        map.time(atBeat: Double(map.firstDownbeat + bar * stride))
    }

    /// 錄音時間換成「第幾小節」（有小數，0 = 第一個下拍）。
    func barPosition(atSourceTime time: Double) -> Double {
        (map.beat(atTime: time) - Double(map.firstDownbeat)) / Double(stride)
    }

    /// 第 bar 小節一拍有多長（真實秒數）。
    func beatSeconds(nearBar bar: Int) -> Double {
        let b = min(max(bar, 0), max(barCount - 2, 0))
        return (downbeatTime(b + 1) - downbeatTime(b)) / Double(meter) / rate
    }

    /// 算揮中的範圍（真實秒數）：最多 ±0.16 秒，拍子很快時縮到一拍的 35%，不會碰到第 2 拍。
    func hitWindow(nearBar bar: Int) -> Double {
        min(0.16, beatSeconds(nearBar: bar) * 0.35)
    }

    /// 過了這個錄音時間，第 bar 小節還沒揮就算漏拍。
    private func missDeadline(_ bar: Int) -> Double {
        downbeatTime(bar) + (hitWindow(nearBar: bar) + Self.missGrace) * rate
    }

    /// 片段最後一個下拍已經過了，也等過晚到的揮拍（可以換下一首）。
    func isFinished(atSourceTime time: Double) -> Bool {
        guard barCount > 0 else { return true }
        return time > missDeadline(barCount - 1) + 0.05
    }

    // MARK: - 判定

    /// 在錄音的第 time 秒揮了一下。
    mutating func swing(atSourceTime time: Double) -> Event {
        guard death == nil, barCount > 0 else { return .ignored }
        let position = barPosition(atSourceTime: time)
        let nearest = Int(position.rounded())
        let window = hitWindow(nearBar: nearest)

        // 離第一個下拍太遠（弱起）、或最後一個下拍已經過了，都不判定。
        if nearest < 0 || position < -0.5 { return .ignored }
        if nearest >= barCount, time > downbeatTime(barCount - 1) + window * rate { return .ignored }

        let offset = (time - downbeatTime(nearest)) / rate
        if abs(offset) <= window {
            // 同一個下拍揮第二下：不算分也不出局。
            guard nearest >= nextBar else { return .ignored }
            hits += 1
            let perfect = abs(offset) <= Self.perfectWindow
            if perfect { perfects += 1 }
            nextBar = nearest + 1
            return .hit(bar: nearest + 1, offset: offset, perfect: perfect)
        }

        // 第一個下拍之前、最後一個下拍之後，沒揮中也不算錯。
        if position < 0 || position > Double(barCount - 1) { return .ignored }

        // 沒揮中：看離哪一拍最近。
        let bar = Int(position.rounded(.down))
        let fraction = position - Double(bar)
        let beatIndex = Int((fraction * Double(meter)).rounded())
        if nearest < warmupBars { return .warmupSlip }

        let result: Death
        if beatIndex == 0 || beatIndex == meter {
            result = offset < 0 ? .early(bar: nearest + 1, seconds: -offset) : .late(bar: nearest + 1, seconds: offset)
        } else {
            result = .wrongBeat(bar: bar + 1, beat: beatIndex + 1)
        }
        death = result
        return .died(result)
    }

    /// 時間往前走到錄音的第 time 秒：該揮的第 1 拍過了還沒揮，就出局。
    mutating func advance(toSourceTime time: Double) -> Event? {
        guard death == nil else { return nil }
        while nextBar < barCount, time > missDeadline(nextBar) {
            if nextBar < warmupBars {
                nextBar += 1
                continue
            }
            let result = Death.missed(bar: nextBar + 1)
            death = result
            return .died(result)
        }
        return nil
    }
}

/// 小遊戲用的拍號：地圖常常一小節只記一個點，這裡補上實際一小節有幾拍。
nonisolated enum DownbeatMeter {
    static let known: [String: Int] = [
        "R2-1-opening": 2,      // Moderato 2/2（開頭是鋼琴獨奏的和弦）
        "R3-1-opening": 4,      // Allegro ma non tanto 4/4
        "D9-1-intro": 4,        // Adagio 4/8
        "D9-1-ending": 2,    // Allegro molto 2/4
        "D9-2-theme": 4,        // Largo 4/4
        "D9-4-epic": 4,   // Allegro con fuoco 4/4
        "T6-1-madness": 4,                 // Allegro vivo 4/4
        "T6-1-mercy": 4,                   // Andante 4/4
        "T6-4-sadness": 3,                 // Adagio lamentoso 3/4
        "T6-4-despair": 3,                 // Andante 3/4
        "T6-4-dead": 3,                    // Andante 3/4
        "W-beginning": 3,                // Andante maestoso 3/4
        "W-crazy": 4,                    // Allegro 4/4
        "B3-1-opening": 3,                       // Allegro con brio 3/4
        "B3-2-fugue": 2,                   // Adagio assai 2/4
        "B3-3-scherzo": 3,                   // Scherzo 3/4
        "B3-4-ending": 2,                  // Presto 2/4
        "R2-1-theme": 4,                   // Moderato，記譜 2/2，照四分音符數
        "R2-1-high": 4,              // Maestoso，同上
        "R2-2-ending": 4,                   // Adagio sostenuto 4/4
        "R2-3-entry": 2,             // Allegro scherzando 2/2
        "R2-3-ending": 2,
        "B4-1-ending": 2,                // Allegro non troppo 2/2
        "MD-fairies": 2,                 // Allegro di molto 2/2
        "1812-opening": 4,
        "1812-ending": 4,
        "TRJ-first-attempt": 4,
        "TRJ-ultra-hard": 4,             // Allegro giusto 4/4
        "TRJ-epic": 4,
        "TRJ-struggle": 4,
    ]

    /// 地圖記的是每一拍、中途又換拍號的片段，分不出哪一點是第一拍，小遊戲不用。
    /// 拉二前兩個樂章獨奏速度很自由，拍點初稿還沒用耳朵確認過，先不拿來考人。
    /// 羅密歐與茱麗葉、1812 結尾的初稿也是每一拍一點，等 lnt 點完每小節第一拍再開放。
    static let unsuitable: Set<String> = ["W-ending", "R2-1-theme", "R2-1-high", "R2-2-ending", "B4-1-ending", "MD-fairies", "1812-opening",
                                              "1812-ending", "TRJ-first-attempt", "TRJ-ultra-hard", "TRJ-epic", "TRJ-struggle",
                                              "R2-1-opening", "R3-1-opening"]

    static func meter(for piece: Piece) -> Int {
        if let m = known[piece.id] { return m }
        return piece.beatMap.beatsPerBar > 1 ? piece.beatMap.beatsPerBar : 4
    }
}
