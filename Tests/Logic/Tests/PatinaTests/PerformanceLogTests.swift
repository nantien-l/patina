import Foundation
import Testing
@testable import patina

/// 演出紀錄的統計和存檔。
struct PerformanceLogTests {
    private func log(gaps: [Double], offsets: [Double?]) -> PerformanceLog {
        var log = PerformanceLog(pieceID: "test", startedAt: Date(timeIntervalSince1970: 0), duration: 0)
        var t = 0.0
        for (index, offset) in offsets.enumerated() {
            if index > 0 { t += gaps[(index - 1) % gaps.count] }
            log.beats.append(.init(t: t, strength: 0.5, offset: offset, bpm: 60 / gaps[0],
                                   musicBeat: Double(index), isSimulated: false))
        }
        log.duration = t
        return log
    }

    @Test func perfectPerformanceScoresHundred() {
        let perfect = log(gaps: [0.5], offsets: Array(repeating: 0, count: 16))
        #expect(perfect.averageOffset == 0)
        #expect(perfect.steadiness == 1)
        #expect(perfect.onBeatRatio == 1)
        #expect(perfect.score == 100)
        #expect(perfect.grade == "Magnifico")
    }

    @Test func offsetsLowerTheScore() {
        let late = log(gaps: [0.5], offsets: Array(repeating: 0.09, count: 16))
        // 準度 0.4，穩定度滿分：0.65 × 40 + 35 = 61
        #expect(late.score == 61)
        #expect(late.bias! > 0)
        #expect(late.onBeatRatio == 0)
    }

    @Test func steadinessIgnoresGentleRitardando() {
        // 每一下慢 2%：刻意漸慢，幾乎不扣分。
        var gaps: [Double] = []
        var gap = 0.5
        for _ in 0..<15 { gaps.append(gap); gap *= 1.02 }
        let ritardando = log(gaps: gaps, offsets: Array(repeating: 0, count: 16))
        #expect(ritardando.steadiness! > 0.9)
        // 忽快忽慢：扣很多。
        let erratic = log(gaps: [0.4, 0.6], offsets: Array(repeating: 0, count: 16))
        #expect(erratic.steadiness! < 0.2)
    }

    @Test func steadinessForgivesMissedBeatsAndRebounds() {
        // 穩穩地揮，但偶爾漏抓一拍（間隔變兩倍）：還是很穩。
        var missed = log(gaps: [0.6, 0.6, 0.6, 1.2, 0.6, 0.6, 0.6, 0.6, 1.2, 0.6, 0.6, 0.6],
                         offsets: Array(repeating: 0, count: 13))
        #expect(missed.steadiness! > 0.9)
        // 偶爾手腕回彈多抓一下（0.6 拆成 0.15 + 0.45 不算，0.2 + 0.4 這種略過）。
        missed = log(gaps: [0.6, 0.6, 0.2, 0.4, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6],
                     offsets: Array(repeating: 0, count: 11))
        #expect(missed.steadiness! > 0.8)
    }

    @Test func steadinessSkipsCutOffs() {
        var paused = log(gaps: [0.5, 0.5, 0.5, 0.5, 2.0, 0.5, 0.5, 0.5, 0.5],
                         offsets: Array(repeating: 0, count: 10))
        paused.events = [.init(t: 2.1, kind: .cutOff), .init(t: 3.9, kind: .resume)]
        #expect(paused.steadiness == 1)
    }

    @Test func noMeasuredOffsetsMeansNoScore() {
        let empty = log(gaps: [0.5], offsets: [nil, nil, nil])
        #expect(empty.score == nil)
        #expect(empty.grade == "—")
    }

    @Test func roundTripsThroughJSON() throws {
        var original = log(gaps: [0.5], offsets: [0.01, -0.02, nil, 0.03])
        original.tempo = [.init(t: 0.1, conductedBPM: 120, orchestraBPM: 118, rate: 0.98, musicBeat: 0.2)]
        original.motion = [.init(t: 0.02, value: -0.4)]
        original.attitude = [.init(t: 0.03, x: 0, y: 0, z: 0, w: 1, pitch: 0.1, roll: 0, yaw: -0.2)]
        original.events = [.init(t: 0, kind: .entry), .init(t: 1.5, kind: .finale)]
        let decoded = try PerformanceLog.decode(original.encoded())
        #expect(decoded == original)
    }
}
