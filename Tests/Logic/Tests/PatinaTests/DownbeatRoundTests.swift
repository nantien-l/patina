import Foundation
import Testing
@testable import patina

/// 「抓第一拍」裁判：只能揮在第 1 拍。
struct DownbeatRoundTests {
    /// 一小節 2 秒、4 拍（一拍 0.5 秒），地圖只記下拍，第一個下拍在第 1 秒。
    static let map = BeatMap(beats: (0..<10).map { 1 + Double($0) * 2 }, beatsPerBar: 1)

    @Test func swingOnDownbeatScores() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        if case .hit(let bar, let offset, let perfect) = round.swing(atSourceTime: 1.03) {
            #expect(bar == 1)
            #expect(abs(offset - 0.03) < 1e-9)
            #expect(perfect)
        } else {
            Issue.record("should hit bar 1")
        }
        if case .hit(let bar, _, let perfect) = round.swing(atSourceTime: 3.12) {
            #expect(bar == 2)
            #expect(!perfect)
        } else {
            Issue.record("should hit bar 2")
        }
        #expect(round.hits == 2)
        #expect(round.perfects == 1)
    }

    @Test func swingOnBeatThreeDies() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        _ = round.swing(atSourceTime: 1.0)
        #expect(round.swing(atSourceTime: 2.0) == .died(.wrongBeat(bar: 1, beat: 3)))
        #expect(round.death != nil)
        // 出局後不再判定
        #expect(round.swing(atSourceTime: 3.0) == .ignored)
    }

    @Test func slightlyOutsideWindowIsEarlyOrLate() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        if case .died(.late(let bar, let seconds)) = round.swing(atSourceTime: 1.22) {
            #expect(bar == 1)
            #expect(abs(seconds - 0.22) < 1e-9)
        } else {
            Issue.record("should be late")
        }
        var other = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        if case .died(.early(let bar, _)) = other.swing(atSourceTime: 2.75) {
            #expect(bar == 2)
        } else {
            Issue.record("should be early")
        }
    }

    @Test func missingADownbeatDies() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        // 判定範圍 0.16 秒 + 多等 0.12 秒 = 第 1.28 秒才算漏拍。
        #expect(round.advance(toSourceTime: 1.1) == nil)
        #expect(round.advance(toSourceTime: 1.26) == nil)
        #expect(round.advance(toSourceTime: 1.3) == .died(.missed(bar: 1)))
    }

    @Test func lateReportedSwingStillHits() {
        // 偵測晚回報：時間已經走到下拍後 0.2 秒，才收到「下拍後 0.15 秒」的那一下。
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.advance(toSourceTime: 1.2) == nil)
        if case .hit(let bar, let offset, _) = round.swing(atSourceTime: 1.15) {
            #expect(bar == 1)
            #expect(abs(offset - 0.15) < 1e-9)
        } else {
            Issue.record("should hit")
        }
    }

    @Test func warmupForgivesMistakes() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 1)
        #expect(round.swing(atSourceTime: 1.5) == .warmupSlip)
        #expect(round.advance(toSourceTime: 1.5) == nil)
        #expect(round.advance(toSourceTime: 3.26) == nil)
        #expect(round.advance(toSourceTime: 3.3) == .died(.missed(bar: 2)))
    }

    @Test func fasterPlaybackShrinksSourceWindow() {
        // 1.5 倍速：一拍剩 0.333 秒，窗口縮成 ±0.117 秒（真實）。
        // 錄音偏 0.15 秒 = 真實偏 0.1 秒，揮中；錄音偏 0.2 秒 = 真實 0.133 秒，太晚。
        var round = DownbeatRound(map: Self.map, meter: 4, rate: 1.5, warmupBars: 0)
        if case .hit(_, let offset, _) = round.swing(atSourceTime: 1.15) {
            #expect(abs(offset - 0.1) < 1e-9)
        } else {
            Issue.record("should hit")
        }
        var late = DownbeatRound(map: Self.map, meter: 4, rate: 1.5, warmupBars: 0)
        if case .died(.late) = late.swing(atSourceTime: 1.2) {} else { Issue.record("should be late") }
    }

    @Test func pickupAndTailAreIgnored() {
        var round = DownbeatRound(map: Self.map, meter: 4, warmupBars: 0)
        #expect(round.swing(atSourceTime: 0.2) == .ignored)
        // 最後一個下拍在第 19 秒，等晚到的揮拍也過了才換首。
        #expect(!round.isFinished(atSourceTime: 19.27))
        #expect(round.isFinished(atSourceTime: 19.5))
        #expect(!round.isFinished(atSourceTime: 18.5))
    }

    @Test func everyClipHasAMeterAndBars() throws {
        for piece in try ClipsTests.pieces() where !DownbeatMeter.unsuitable.contains(piece.id) {
            let round = DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece))
            #expect(round.barCount >= 8, "\(piece.id)")
            #expect(DownbeatMeter.known[piece.id] != nil, "\(piece.id)")
        }
    }
}
