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
