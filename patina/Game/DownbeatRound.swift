import Foundation

/// 「抓第一拍」小遊戲的裁判：一首片段從頭判到尾。
///
/// 規則：
/// - 只該揮在每小節的第 1 拍（拍點地圖記的下拍）。每個第 1 拍判成完美、不錯或漏掉。
/// - 揮在第 2、3、4 拍，或離第 1 拍太遠，算「多揮」一下，但音樂不停、繼續判。
/// - 正確率 = 揮中 ÷（該揮的第 1 拍 + 多揮的次數），亂揮一通會被扣分。
/// - 片段開頭兩小節是示範（一小節超過 4 秒的慢曲只示範一小節）：遊戲替你敲出第 1 拍，
///   這時揮中、揮錯、漏掉都不算。
///
/// 全部用「錄音時間」（音檔第幾秒）判斷，所以和播放速度、手機延遲無關；
/// 換算成真實秒數時才除以播放速度。
nonisolated struct DownbeatRound: Equatable, Sendable {

    /// 沒揮在第 1 拍上的一下。
    enum Stray: Equatable, Sendable {
        /// 揮在第 bar 小節（從 1 算）的第 beat 拍（2…meter）。
        case wrongBeat(bar: Int, beat: Int)
        /// 比第 1 拍早太多（秒，真實時間）。
        case early(bar: Int, seconds: Double)
        /// 比第 1 拍晚太多（秒，真實時間）。
        case late(bar: Int, seconds: Double)
    }

    /// 一個算分的第 1 拍最後的結果（結算頁的小節圖用）。
    enum BarResult: Equatable, Sendable {
        case perfect, good, missed
    }

    enum Event: Equatable, Sendable {
        /// 揮中第 bar 小節（從 1 算）的第 1 拍；offset 正數 = 晚、負數 = 早（真實秒數）。
        /// warmup 為 true 表示在暖身小節，不算分。
        case hit(bar: Int, offset: Double, perfect: Bool, warmup: Bool)
        /// 多揮了一下。warmup 為 true 表示在暖身小節，不扣分。
        case stray(Stray, warmup: Bool)
        /// 第 bar 小節的第 1 拍沒揮。
        case missed(bar: Int)
        /// 不在判定範圍（弱起、曲尾、同一拍揮第二下）。
        case ignored
    }

    let map: BeatMap
    /// 一小節幾拍（判斷「揮在第幾拍」用）。地圖常常一小節只記一個點，所以分開給。
    let meter: Int
    /// 播放速度倍率；判定窗口用真實秒數算。
    let rate: Double
    /// 前幾小節是示範（暖身），不算分。
    let warmupBars: Int

    /// 下一個還沒判定的小節（從 0 算）。
    private(set) var nextBar = 0
    private(set) var perfects = 0
    private(set) var goods = 0
    private(set) var missed = 0
    private(set) var strays = 0
    /// 算分的揮中，偏差（真實秒數）加總，算平均早晚用。
    private(set) var offsetSum = 0.0
    /// 每個算分的第 1 拍的結果，照小節順序（第 0 個 = 示範之後的第一小節）。
    private(set) var barResults: [BarResult] = []
    /// 多揮的每一下在哪裡（第幾小節，有小數，從示範之後算起）。
    private(set) var strayPositions: [Double] = []

    /// 「完美」的範圍（真實秒數）：第 1 拍前後 0.1 秒內。
    static let perfectWindow = 0.10
    /// 算揮中的範圍上限（真實秒數）：第 1 拍前後 0.3 秒內都算。
    static let maxHitWindow = 0.30
    /// 拍子很快時，揮中範圍最多佔一拍的一半，不會和第 2 拍重疊。
    static let hitWindowShare = 0.5
    /// 示範幾小節；一小節超過 `longBarSeconds`（真實秒數）的慢曲只示範一小節。
    static let demoBars = 2
    static let longBarSeconds = 4.0
    /// 漏拍多等這麼久才判（真實秒數）：揮拍偵測要等動作的峰值過了才回報，
    /// 最多約晚 0.08 秒，太早判會把「偏晚但有揮中」當成漏拍。
    static let missGrace = 0.12

    init(map: BeatMap, meter: Int, rate: Double = 1, warmupBars: Int? = nil) {
        self.map = map
        self.meter = max(meter, 1)
        self.rate = max(rate, 0.1)
        let firstBarSeconds = map.time(atBeat: Double(map.firstDownbeat + max(map.beatsPerBar, 1)))
            - map.time(atBeat: Double(map.firstDownbeat))
        // 示範兩小節；一小節很長的慢曲（例如 Largo）一小節就夠。
        self.warmupBars = warmupBars
            ?? (firstBarSeconds / max(rate, 0.1) > Self.longBarSeconds ? 1 : Self.demoBars)
    }

    // MARK: - 成績

    /// 揮中幾個（不含暖身）。
    var hits: Int { perfects + goods }

    /// 算分的第 1 拍有幾個（不含暖身）。
    var scoredBars: Int { max(barCount - warmupBars, 0) }

    /// 示範小節第 1 拍的錄音時間：遊戲在這些時間替玩家敲出第 1 拍。
    var demoDownbeatTimes: [Double] {
        (0..<min(warmupBars, barCount)).map(downbeatTime)
    }

    /// 目前為止的正確率（0…1）；還沒有任何判定時是 nil。播完時就是最後成績。
    var accuracy: Double? {
        let judged = hits + missed + strays
        guard judged > 0 else { return nil }
        return Double(hits) / Double(judged)
    }

    /// 揮中時平均偏早（負）或偏晚（正）多少秒；沒揮中過是 nil。
    var averageOffset: Double? {
        hits > 0 ? offsetSum / Double(hits) : nil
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

    /// 算揮中的範圍（真實秒數）。
    func hitWindow(nearBar bar: Int) -> Double {
        min(Self.maxHitWindow, beatSeconds(nearBar: bar) * Self.hitWindowShare)
    }

    /// 過了這個錄音時間，第 bar 小節還沒揮就算漏拍。
    private func missDeadline(_ bar: Int) -> Double {
        downbeatTime(bar) + (hitWindow(nearBar: bar) + Self.missGrace) * rate
    }

    /// 片段最後一個下拍已經過了，也等過晚到的揮拍（可以結算）。
    func isFinished(atSourceTime time: Double) -> Bool {
        guard barCount > 0 else { return true }
        return time > missDeadline(barCount - 1) + 0.05
    }

    // MARK: - 判定

    /// 在錄音的第 time 秒揮了一下。
    mutating func swing(atSourceTime time: Double) -> Event {
        guard barCount > 0 else { return .ignored }
        let position = barPosition(atSourceTime: time)
        let nearest = Int(position.rounded())
        let window = hitWindow(nearBar: nearest)

        // 離第一個下拍太遠（弱起）、或最後一個下拍已經過了，都不判定。
        if nearest < 0 || position < -0.5 { return .ignored }
        if nearest >= barCount, time > downbeatTime(barCount - 1) + window * rate { return .ignored }

        let offset = (time - downbeatTime(nearest)) / rate
        if abs(offset) <= window {
            // 同一個下拍揮第二下、或已經判漏拍的下拍：不算分也不扣分。
            guard nearest >= nextBar else { return .ignored }
            // 拍子極快時，前一小節還沒判漏拍就揮中了下一小節：前一小節記成漏拍。
            while nextBar < nearest {
                if nextBar >= warmupBars {
                    missed += 1
                    record(.missed, bar: nextBar)
                }
                nextBar += 1
            }
            nextBar = nearest + 1
            let perfect = abs(offset) <= Self.perfectWindow
            let warmup = nearest < warmupBars
            if !warmup {
                if perfect { perfects += 1 } else { goods += 1 }
                offsetSum += offset
                record(perfect ? .perfect : .good, bar: nearest)
            }
            return .hit(bar: nearest + 1, offset: offset, perfect: perfect, warmup: warmup)
        }

        // 第一個下拍之前、最後一個下拍之後，沒揮中也不算錯。
        if position < 0 || position > Double(barCount - 1) { return .ignored }

        // 沒揮中：看離哪一拍最近。
        let bar = Int(position.rounded(.down))
        let fraction = position - Double(bar)
        let beatIndex = Int((fraction * Double(meter)).rounded())
        let stray: Stray
        if beatIndex == 0 || beatIndex == meter {
            stray = offset < 0 ? .early(bar: nearest + 1, seconds: -offset) : .late(bar: nearest + 1, seconds: offset)
        } else {
            stray = .wrongBeat(bar: bar + 1, beat: beatIndex + 1)
        }
        let warmup = nearest < warmupBars
        if !warmup {
            strays += 1
            strayPositions.append(position - Double(warmupBars))
        }
        return .stray(stray, warmup: warmup)
    }

    /// 記下第 bar 小節（從 0 算，含示範）的結果。中間跳過的小節之後一定會被 advance 補成漏拍。
    private mutating func record(_ result: BarResult, bar: Int) {
        let index = bar - warmupBars
        guard index >= 0 else { return }
        while barResults.count <= index { barResults.append(.missed) }
        barResults[index] = result
    }

    /// 時間往前走到錄音的第 time 秒：過了的第 1 拍還沒揮，就記一次漏拍（可能一次好幾個）。
    mutating func advance(toSourceTime time: Double) -> [Event] {
        var events: [Event] = []
        while nextBar < barCount, time > missDeadline(nextBar) {
            if nextBar >= warmupBars {
                missed += 1
                record(.missed, bar: nextBar)
                events.append(.missed(bar: nextBar + 1))
            }
            nextBar += 1
        }
        return events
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
        "1812-opening": 3,               // Largo 3/4
        "1812-ending": 4,
        "TRJ-first-attempt": 4,
        "TRJ-ultra-hard": 4,             // Allegro giusto 4/4
        "TRJ-epic": 4,
        "TRJ-struggle": 4,
    ]

    /// 中途換拍號的片段（唐懷瑟結尾），一小節幾拍不固定，小遊戲不用。
    static let unsuitable: Set<String> = ["W-ending"]

    /// 能拿來玩：lnt 親手標過每小節第一拍（機器初稿不拿來考人）、拍號固定、不是節拍器。
    /// 之後新加的片段標好拍點就會自動出現在選曲清單。
    static func isPlayable(_ piece: Piece) -> Bool {
        piece.handTapped == true && !unsuitable.contains(piece.id) && piece.id != ClickTrack.piece.id
    }

    static func meter(for piece: Piece) -> Int {
        if let m = known[piece.id] { return m }
        return piece.beatMap.beatsPerBar > 1 ? piece.beatMap.beatsPerBar : 4
    }
}
