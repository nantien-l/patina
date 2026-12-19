import Foundation
import Testing
@testable import patina

/// 變速：照著揮拍時間走一遍，樂團用理想時鐘（100 BPM 的錄音），不需要音訊。
struct TempoFollowerTests {
    /// 回傳每一下之後樂團的速度（BPM）。dropped 是漏抓的那幾下。
    func orchestra(from start: Double, to bpm: Double, swings: Int, dropped: Set<Int> = []) -> [Double] {
        var follower = TempoFollower(gap: 60 / start, rate: start / 100)
        var position = 0.0, previous = 0.0, result: [Double] = []
        for i in 1...swings where !dropped.contains(i) {
            let time = Double(i) * 60 / bpm
            position += (time - previous) * follower.rate / 0.6
            let period = 0.6 / follower.rate
            let offset = follower.resolveOffset((position - position.rounded()) * period, period: period)
            if follower.measure(gap: time - previous) { follower.follow(recordedGap: 0.6, offset: offset) }
            previous = time
            result.append(follower.rate * 100)
        }
        return result
    }

    @Test(arguments: [(150.0, 200.0), (160.0, 230.0), (100.0, 140.0)])
    func speedingUpNeverDropsBelowYourTempo(start: Double, bpm: Double) {
        let tempos = orchestra(from: start, to: bpm, swings: 20)
        // 還沒追上之前只能越來越快；追上之後不能掉到你的速度以下。
        let goal = min(bpm, 200) * 0.98
        for (before, after) in zip(tempos, tempos.dropFirst()) {
            #expect(after >= min(before, goal), "\(tempos)")
        }
        #expect(abs(tempos.last! - min(bpm, 200)) < 4)
    }

    @Test func missedBeatWhileSpeedingUpIsNotASlowdown() {
        // 160 → 200 時漏抓，間隔是原本的 1.2–1.6 倍。
        for missed in 1...6 {
            let tempos = orchestra(from: 160, to: 200, swings: 16, dropped: [missed])
            #expect(tempos.min()! >= 160, "漏第 \(missed) 下：\(tempos)")
            #expect(tempos.last! > 195)
        }
    }

    @Test func realSlowdownsAreStillFollowed() {
        for (start, bpm) in [(160.0, 110.0), (200, 150), (100, 80)] {
            #expect(abs(orchestra(from: start, to: bpm, swings: 20).last! - bpm) < 3)
        }
    }

    @Test(arguments: [(200.0, 80.0), (140, 70), (100, 50), (200, 100)])
    func suddenSlowdownIsFollowedInTwoSwings(start: Double, bpm: Double) {
        let tempos = orchestra(from: start, to: bpm, swings: 10)
        for tempo in tempos.dropFirst() { #expect(abs(tempo - bpm) < 3, "\(tempos)") }
    }

    @Test func suddenSpeedupIsFollowedInThreeSwings() {
        let tempos = orchestra(from: 80, to: 200, swings: 10)
        for tempo in tempos.dropFirst(2) { #expect(abs(tempo - 200) < 3, "\(tempos)") }
    }

    @Test func gradualSlowdownKeepsUp() {
        var follower = TempoFollower(gap: 60.0 / 200, rate: 2)
        for bpm in [180.0, 160, 140, 120, 100, 80, 80, 80] where follower.measure(gap: 60 / bpm) {
            follower.follow(recordedGap: 0.6, offset: nil)
        }
        #expect(abs(follower.rate * 100 - 80) < 8)
    }

    @Test(arguments: [80.0, 120, 180])
    func oneMissedBeatKeepsTheTempo(bpm: Double) {
        for tempo in orchestra(from: bpm, to: bpm, swings: 16, dropped: [6]) {
            #expect(abs(tempo - bpm) < 1)
        }
    }

    @Test func twoMissedBeatsRecoverOnTheNextSwing() {
        let tempos = orchestra(from: 120, to: 120, swings: 16, dropped: [5, 7])
        // 最多掉一下；之後會稍微快一點補回對齊，但不會再慢。
        #expect(tempos.filter { $0 < 119 }.count <= 1, "\(tempos)")
        #expect(abs(tempos.last! - 120) < 4, "\(tempos)")
    }

    /// App 裡真的樂曲：速度會浮動，而且地圖一拍要揮好幾下，規則要和節拍器一樣。
    @Test func realPiecesFollowTheSameWay() throws {
        for piece in try ClipsTests.pieces() {
            let map = piece.beatMap
            let first = 60 / map.recordedBPM(atBeat: 0)
            // 和起奏一樣：沒指定就挑一下約 0.7 秒的揮法。
            let swings = Double(map.swingsPerBeat ?? min(max(Int((first / 0.7).rounded()), 1), 4))
            let natural = first / swings
            var follower = TempoFollower(gap: natural, rate: 1)
            var source = map.beats[0]

            // (你的速度是原速的幾倍, 揮幾下, 第幾下之後要跟上)
            for (speed, count, settled) in [(1.0, 6, 0), (1.8, 8, 3), (0.7, 8, 2)] {
                let gap = natural / speed
                for i in 1...count {
                    source += gap * follower.rate
                    let beat = map.beat(atTime: source)
                    let recordedGap = 60 / map.recordedBPM(atBeat: beat) / swings
                    let nearest = map.time(atBeat: (beat * swings).rounded() / swings)
                    let offset = follower.resolveOffset((source - nearest) / follower.rate,
                                                        period: recordedGap / follower.rate)
                    if follower.measure(gap: gap) { follower.follow(recordedGap: recordedGap, offset: offset) }
                    let heard = follower.rate / recordedGap * gap // 1 = 和你一樣快
                    if i >= settled { #expect(abs(heard - 1) < 0.16, "\(piece.id) ×\(speed) 第 \(i) 下") }
                }
            }
        }
    }

    @Test func verySlowSwingsAreStillFollowed() {
        // Largo：一下將近 3 秒也要跟，不能當成停下來。
        var follower = TempoFollower(gap: 1.5, rate: 1)
        for gap in [1.7, 2.0, 2.4, 2.8, 2.8, 2.8, 2.8, 2.8] where follower.measure(gap: gap) {
            follower.follow(recordedGap: 1.5, offset: nil)
        }
        #expect(abs(follower.gap - 2.8) < 0.1)
        let settled = follower.gap
        let accepted = follower.measure(gap: 6) // 這才是停下來
        #expect(!accepted)
        #expect(follower.gap == settled)
    }

    @Test func detectorHearsFastSwings() {
        for bpm in [120.0, 180, 210, 240] {
            let detector = BeatDetector()
            detector.start()
            for i in 0..<1000 {
                let t = Double(i) / 100
                detector.process(up: sin(2 * .pi * bpm / 60 * t), time: t)
            }
            let expected = bpm / 60 * 10
            #expect(Double(detector.beatCount) > expected * 0.9, "\(bpm)")
            #expect(Double(detector.beatCount) <= expected, "\(bpm)")
        }
    }
}
