import Foundation
import Testing
@testable import patina

/// 變速：照著揮拍時間走一遍，樂團用理想時鐘（100 BPM 的錄音），不需要音訊。
struct TempoFollowerTests {
    /// 理想樂團：和 AudioManager 一樣滑到新速度，算出播到哪。
    struct Orchestra {
        var glide: RateGlide
        var now = 0.0
        /// 播到錄音的第幾秒。
        var source: Double

        init(rate: Double, source: Double = 0) {
            glide = RateGlide(from: rate, to: rate, start: 0, duration: 0)
            self.source = source
        }

        var rate: Double { glide.rate(at: now) }

        mutating func play(until time: Double) {
            while now < time {
                let step = min(0.002, time - now)
                source += glide.rate(at: now + step / 2) * step
                now = step < 0.002 ? time : now + step
            }
        }

        /// 和 `Conductor` 一樣的順序：量誤差、更新你的速度、滑過去。
        mutating func swing(_ follower: inout TempoFollower, gap: Double, recordedGap: Double, offset: Double) {
            let isGliding = now < glide.end
            let resolved = follower.resolveOffset(offset, period: recordedGap / rate)
            guard follower.measure(gap: gap) else { return }
            follower.follow(recordedGap: recordedGap, offset: isGliding ? nil : resolved)
            glide = RateGlide(from: rate, to: follower.rate, start: now, duration: follower.glideSeconds)
        }
    }

    /// 回傳每一下揮拍當時聽到的速度（BPM），最後再多等一下。dropped 是漏抓的那幾下。
    func orchestra(from start: Double, to bpm: Double, swings: Int, dropped: Set<Int> = []) -> [Double] {
        var follower = TempoFollower(gap: 60 / start, rate: start / 100)
        var music = Orchestra(rate: start / 100)
        var previous = 0.0, result: [Double] = []
        for i in 1...swings + 1 where !dropped.contains(i) {
            let time = Double(i) * 60 / bpm
            music.play(until: time)
            result.append(music.rate * 100)
            let beat = music.source / 0.6
            music.swing(&follower, gap: time - previous, recordedGap: 0.6,
                        offset: (beat - beat.rounded()) * 0.6 / music.rate)
            previous = time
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
    func suddenSlowdownGlidesFromTheSecondSwing(start: Double, bpm: Double) {
        let tempos = orchestra(from: start, to: bpm, swings: 16)
        #expect(tempos[2] < start - (start - bpm) * 0.8, "第 2 下就開始放慢，第 3 下已經差不多：\(tempos)")
        for tempo in tempos.dropFirst(3) { #expect(abs(tempo - bpm) < bpm * 0.11, "\(tempos)") }
        #expect(abs(tempos.last! - bpm) < 1)
    }

    @Test(arguments: [(80.0, 200.0), (80, 140), (100, 180)])
    func suddenSpeedupGlidesFromTheThirdSwing(start: Double, bpm: Double) {
        let tempos = orchestra(from: start, to: bpm, swings: 16)
        for tempo in tempos.dropFirst(4) { #expect(abs(tempo - bpm) < bpm * 0.12, "\(tempos)") }
        #expect(abs(tempos.last! - bpm) < 1)
    }

    @Test func glideIsGradualAndStopsExactlyAtTheTarget() {
        for (from, to) in [(2.0, 0.8), (0.7, 1.6)] {
            let glide = RateGlide(from: from, to: to, start: 10, duration: 0.9)
            #expect(glide.rate(at: 9) == from)
            #expect(glide.rate(at: 10.9) == to)
            #expect(glide.rate(at: 99) == to)
            let rates = (0...57).map { glide.rate(at: 10 + Double($0) * 0.016) }
            for (a, b) in zip(rates, rates.dropFirst()) {
                #expect((b - a) * (to - from) >= 0) // 只往目標走，不會超過或折返
                #expect(abs(b - a) < abs(to - from) * 0.03) // 每一小步都很小
            }
        }
        #expect(RateGlide(from: 1, to: 2, start: 0, duration: 0).rate(at: 0) == 2)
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
        // 因為是滑過去，還沒慢多少就回來了；之後會稍微快一點補回對齊。
        #expect(tempos.min()! > 90, "\(tempos)")
        #expect(tempos.filter { $0 < 114 }.count <= 1, "\(tempos)")
        #expect(abs(tempos.last! - 120) < 4, "\(tempos)")
    }

    /// App 裡真的樂曲：速度會浮動，而且地圖一拍要揮好幾下，規則要和節拍器一樣。
    @Test func realPiecesFollowTheSameWay() throws {
        for piece in try ClipsTests.pieces() {
            let map = piece.beatMap
            // 親手標的片段有真的速度突變（1812 結尾轉快板、拉三鋼琴獨奏時樂團停很久、拉二慢板很自由），
            // 那時錄音本身就跳速，不是跟拍的問題；只拿開頭一段速度平穩的片段來測。
            let opening = zip(map.beats.prefix(24), map.beats.dropFirst().prefix(24)).map { $1 - $0 }
            guard let shortest = opening.min(), let longest = opening.max(), longest / shortest < 1.6 else { continue }
            let first = 60 / map.recordedBPM(atBeat: 0)
            // 和起奏一樣：沒指定就挑一下約 0.7 秒的揮法。
            let swings = Double(map.swingsPerBeat ?? min(max(Int((first / 0.7).rounded()), 1), 4))
            let natural = first / swings
            var follower = TempoFollower(gap: natural, rate: 1)
            var music = Orchestra(rate: 1, source: map.beats[0])
            var time = 0.0

            // (你的速度是原速的幾倍, 揮幾下, 第幾下之後要跟上)
            for (speed, count, settled) in [(1.0, 6, 0), (1.8, 8, 5), (0.7, 8, 4)] {
                let gap = natural / speed
                for i in 1...count {
                    time += gap
                    music.play(until: time)
                    let beat = map.beat(atTime: music.source)
                    let recordedGap = 60 / map.recordedBPM(atBeat: beat) / swings
                    let heard = music.rate / recordedGap * gap // 1 = 和你一樣快
                    if i >= settled { #expect(abs(heard - 1) < 0.2, "\(piece.id) ×\(speed) 第 \(i) 下：\(heard)") }
                    let nearest = map.time(atBeat: (beat * swings).rounded() / swings)
                    music.swing(&follower, gap: gap, recordedGap: recordedGap,
                                offset: (music.source - nearest) / music.rate)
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
