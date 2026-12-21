import Foundation
import Testing
@testable import patina

/// 「抓第一拍」裁判：只該揮在第 1 拍，揮錯不停，播完算正確率。
struct DownbeatRoundTests {
    /// 一小節 2 秒、4 拍（一拍 0.5 秒），地圖只記下拍，第一個下拍在第 1 秒。共 10 小節，最後一個下拍在第 19 秒。
    /// 揮中範圍 = min(0.30, 0.5 × 50%) = 0.25 秒；漏拍要等 0.25 + 0.12 = 0.37 秒。
    static let map = BeatMap(beats: (0..<10).map { 1 + Double($0) * 2 }, beatsPerBar: 1)
    /// 慢曲：一小節 4 秒、4 拍（一拍 1 秒），揮中範圍到上限 0.30 秒。共 6 小節。
    static let slowMap = BeatMap(beats: (0..<6).map { 1 + Double($0) * 4 }, beatsPerBar: 1)
    /// 很慢：一小節 5 秒，只示範一小節。
    static let largoMap = BeatMap(beats: (0..<6).map { 1 + Double($0) * 5 }, beatsPerBar: 1)

    @Test func swingOnDownbeatScores() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        if case .hit(let bar, let offset, let perfect, let warmup) = round.swing(atSourceTime: 1.07) {
            #expect(bar == 1)
            #expect(abs(offset - 0.07) < 1e-9)
            #expect(perfect)
            #expect(!warmup)
        } else {
            Issue.record("should hit bar 1")
        }
        if case .hit(let bar, _, let perfect, _) = round.swing(atSourceTime: 2.85) {
            #expect(bar == 2)
            #expect(!perfect)
        } else {
            Issue.record("should hit bar 2")
        }
        #expect(round.hits == 2)
        #expect(round.perfects == 1)
        #expect(round.goods == 1)
    }

    @Test func windowIsLenient() {
        // 一拍 0.5 秒：偏 0.24 秒還算揮中（窗口是半拍 0.25 秒）；偏 0.09 秒算完美。
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        if case .hit(_, let offset, let perfect, _) = round.swing(atSourceTime: 1.24) {
            #expect(abs(offset - 0.24) < 1e-9)
            #expect(!perfect)
        } else {
            Issue.record("0.24 s late should still hit")
        }
        if case .hit(_, _, let perfect, _) = round.swing(atSourceTime: 2.91) {
            #expect(perfect)
        } else {
            Issue.record("0.09 s early should be perfect")
        }
        // 慢曲：偏 0.29 秒還算揮中（上限 0.30 秒）。
        var slow = DownbeatRound(map: Self.slowMap, meter: 4, warmupBars: 0)
        if case .hit = slow.swing(atSourceTime: 1.29) {} else { Issue.record("0.29 s late should hit a slow bar") }
        #expect(DownbeatRound.maxHitWindow == 0.30)
        #expect(DownbeatRound.hitWindowShare == 0.5)
        #expect(DownbeatRound.perfectWindow == 0.10)
        #expect(DownbeatRound.missGrace == 0.12)
    }

    @Test func strayDoesNotEndTheRound() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        _ = round.swing(atSourceTime: 1.0)
        #expect(round.swing(atSourceTime: 2.0) == .stray(.wrongBeat(bar: 1, beat: 3), warmup: false))
        #expect(round.strays == 1)
        // 揮錯之後照樣判定
        if case .hit(let bar, _, _, _) = round.swing(atSourceTime: 3.0) {
            #expect(bar == 2)
        } else {
            Issue.record("should keep judging after a stray swing")
        }
        #expect(round.hits == 2)
    }

    @Test func slightlyOutsideWindowIsEarlyOrLateStray() {
        // 慢曲（一拍 1 秒）：偏 0.35 秒超過 0.30 秒的窗口，但還離第 1 拍最近。
        var round = DownbeatRound(map: Self.slowMap, meter: 4, warmupBars: 0)
        if case .stray(.late(let bar, let seconds), _) = round.swing(atSourceTime: 1.35) {
            #expect(bar == 1)
            #expect(abs(seconds - 0.35) < 1e-9)
        } else {
            Issue.record("should be late")
        }
        if case .stray(.early(let bar, _), _) = round.swing(atSourceTime: 4.65) {
            #expect(bar == 2)
        } else {
            Issue.record("should be early")
        }
        #expect(round.strays == 2)
    }

    @Test func missedDownbeatsAreCounted() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.advance(toSourceTime: 1.3).isEmpty)
        #expect(round.advance(toSourceTime: 1.36).isEmpty)
        #expect(round.advance(toSourceTime: 1.38) == [.missed(bar: 1)])
        // 一次跳過好幾小節，每個都記
        #expect(round.advance(toSourceTime: 5.4) == [.missed(bar: 2), .missed(bar: 3)])
        #expect(round.missed == 3)
        // 漏拍後下一拍照樣能揮中
        if case .hit(let bar, _, _, _) = round.swing(atSourceTime: 7.0) {
            #expect(bar == 4)
        } else {
            Issue.record("should hit after misses")
        }
    }

    @Test func lateReportedSwingStillHits() {
        // 偵測晚回報：時間已經走到下拍後 0.3 秒，才收到「下拍後 0.2 秒」的那一下。
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.advance(toSourceTime: 1.3).isEmpty)
        if case .hit(let bar, let offset, _, _) = round.swing(atSourceTime: 1.2) {
            #expect(bar == 1)
            #expect(abs(offset - 0.2) < 1e-9)
        } else {
            Issue.record("should hit")
        }
    }

    @Test func accuracyCountsHitsAgainstDownbeatsAndStrays() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.accuracy == nil)
        // 10 個下拍揮中 8 個（第 3、7 小節漏掉），另外多揮 2 下。
        for bar in 0..<10 where bar != 2 && bar != 6 {
            _ = round.advance(toSourceTime: 1 + Double(bar) * 2 - 0.05)
            _ = round.swing(atSourceTime: 1 + Double(bar) * 2 + 0.03)
        }
        _ = round.swing(atSourceTime: 4.0)   // 第 2 小節第 3 拍
        _ = round.swing(atSourceTime: 10.5)  // 第 5 小節第 4 拍
        _ = round.advance(toSourceTime: 30)
        #expect(round.hits == 8)
        #expect(round.missed == 2)
        #expect(round.strays == 2)
        #expect(round.hits + round.missed == round.scoredBars)
        #expect(abs((round.accuracy ?? 0) - 8.0 / 12.0) < 1e-9)
        #expect(abs((round.averageOffset ?? 0) - 0.03) < 1e-9)
    }

    @Test func perfectRunIsHundredPercent() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        for bar in 0..<10 { _ = round.swing(atSourceTime: 1 + Double(bar) * 2) }
        _ = round.advance(toSourceTime: 30)
        #expect(round.accuracy == 1)
        #expect(round.isFinished(atSourceTime: 30))
    }

    @Test func warmupDoesNotCount() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 1)
        #expect(round.swing(atSourceTime: 1.5) == .stray(.wrongBeat(bar: 1, beat: 2), warmup: true))
        #expect(round.advance(toSourceTime: 1.5).isEmpty) // 暖身的下拍漏掉不算
        #expect(round.strays == 0)
        #expect(round.missed == 0)
        #expect(round.accuracy == nil)
        #expect(round.scoredBars == 9)
        #expect(round.advance(toSourceTime: 3.3).isEmpty)
        #expect(round.advance(toSourceTime: 3.4) == [.missed(bar: 2)])
    }

    @Test func warmupHitIsNotScored() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 1)
        #expect(round.swing(atSourceTime: 1.0) == .hit(bar: 1, offset: 0, perfect: true, warmup: true))
        #expect(round.hits == 0)
    }

    @Test func fasterPlaybackUsesRealSeconds() {
        // 慢曲一拍 1 秒。原速時錄音偏 0.35 秒 = 真實 0.35 秒，超過 0.30 秒，太晚；
        // 2 倍速時同樣偏 0.35 秒的錄音只差真實 0.175 秒，窗口 = min(0.30, 0.25) = 0.25 秒，揮中。
        var normal = DownbeatRound(map: Self.slowMap, meter: 4, warmupBars: 0)
        if case .stray(.late, _) = normal.swing(atSourceTime: 1.35) {} else { Issue.record("should be late") }
        var fast = DownbeatRound(map: Self.slowMap, meter: 4, rate: 2, warmupBars: 0)
        if case .hit(_, let offset, _, _) = fast.swing(atSourceTime: 1.35) {
            #expect(abs(offset - 0.175) < 1e-9)
        } else {
            Issue.record("should hit at double speed")
        }
    }

    @Test func demoIsTwoBarsOrOneForLongBars() {
        let round = DownbeatRound(map: Self.map, meter: 4)
        #expect(round.warmupBars == 2)
        #expect(round.demoDownbeatTimes == [1, 3])
        #expect(round.scoredBars == 8)
        // 一小節 4 秒還算兩小節示範
        #expect(DownbeatRound(map: Self.slowMap, meter: 4).warmupBars == 2)
        // 一小節超過 4 秒（Largo）只示範一小節
        let largo = DownbeatRound(map: Self.largoMap, meter: 4)
        #expect(largo.warmupBars == 1)
        #expect(largo.demoDownbeatTimes == [1])
    }

    @Test func pickupAndTailAreIgnored() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.swing(atSourceTime: 0.2) == .ignored)
        #expect(round.swing(atSourceTime: 19.6) == .ignored)
        #expect(round.strays == 0)
        // 最後一個下拍在第 19 秒，等晚到的揮拍也過了才結算。
        #expect(!round.isFinished(atSourceTime: 19.3))
        #expect(round.isFinished(atSourceTime: 19.5))
    }

    @Test func secondSwingOnSameDownbeatIsIgnored() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        _ = round.swing(atSourceTime: 0.95)
        #expect(round.swing(atSourceTime: 1.15) == .ignored)
        #expect(round.hits == 1)
        #expect(round.strays == 0)
    }

    @Test func barResultsFollowTheScoreInOrder() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 2)
        _ = round.swing(atSourceTime: 1.0)      // 示範：不記
        _ = round.swing(atSourceTime: 5.02)     // 第 3 小節完美
        _ = round.swing(atSourceTime: 6.0)      // 第 3 小節第 3 拍：多揮
        _ = round.advance(toSourceTime: 7.5)    // 第 4 小節漏掉
        _ = round.swing(atSourceTime: 9.2)      // 第 5 小節不錯
        _ = round.advance(toSourceTime: 30)
        #expect(round.barResults.count == round.scoredBars)
        #expect(Array(round.barResults.prefix(3)) == [.perfect, .missed, .good])
        #expect(round.strayPositions.count == 1)
        #expect(abs(round.strayPositions[0] - 0.5) < 1e-9)
        #expect(round.hits + round.missed == round.scoredBars)
    }

    @Test func hittingTheNextBarCountsTheSkippedOneAsMissed() {
        // 一小節 0.6 秒的極快片段：第 1 小節還沒判漏拍，就揮中了第 2 小節。
        let fast = BeatMap(beats: (0..<10).map { 1 + Double($0) * 0.6 }, beatsPerBar: 1)
        var round = DownbeatRound(map: fast, meter: 1, warmupBars: 0)
        if case .hit(let bar, _, _, _) = round.swing(atSourceTime: 1.55) {
            #expect(bar == 2)
        } else {
            Issue.record("should hit bar 2")
        }
        #expect(round.missed == 1)
        #expect(round.barResults == [.missed, .perfect])
    }

    @Test func gradeUsesConcertWords() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        for bar in 0..<10 { _ = round.swing(atSourceTime: 1 + Double(bar) * 2) }
        #expect(round.grade == "Bravo")
        #expect(DownbeatRound(map: Self.map, meter: 4).grade == "From the Top")
    }

    @Test func everyPlayableClipHasAMeterAndBars() throws {
        let pieces = try ClipsTests.pieces()
        #expect(pieces.contains(where: DownbeatMeter.isPlayable))
        for piece in pieces where DownbeatMeter.isPlayable(piece) {
            let round = DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece))
            #expect(round.barCount >= 8, "\(piece.id)")
            #expect(DownbeatMeter.known[piece.id] != nil, "\(piece.id)")
        }
    }
}
