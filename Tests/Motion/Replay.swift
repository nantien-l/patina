// swiftc patina/Motion/BeatDetector.swift Tests/Motion/Replay.swift -o /tmp/patina-replay && /tmp/patina-replay
import Foundation

// Standalone replay never needs an audio device or a live clock.
enum AudioManager { static func now() -> Double { 0 } }

@main struct Replay {
    static func main() {
        UserDefaults.standard.setVolatileDomain(
            ["beatThreshold": 0.2, "beatMinimumInterval": 0.3],
            forName: UserDefaults.argumentDomain)
        func detector() -> BeatDetector {
            let d = BeatDetector()
            d.start()
            return d
        }
        let d = detector()
        for t in [0, 0.5, 1, 1.5, 2.5, 2.98, 3.48] { d.simulateBeat(at: t) }
        print("After a missed beat:", d.beatTimes)
        precondition(d.beatCount == 7)
        d.simulateBeat(at: 3.6)
        precondition(d.beatCount == 7)
        let still = detector()
        for i in 0..<500 {
            still.process(up: 0.07 * sin(Double(i)), time: Double(i)/100)
        }
        precondition(still.beatCount == 0)
        for hz in [50, 100, 125] {
            let sensor = detector()
            for i in 0..<(hz * 5) {
                let t = Double(i) / Double(hz)
                let phase = t.truncatingRemainder(dividingBy: 0.5)
                let up = phase < 0.1 ? -0.45 : phase < 0.18 ? 0.65 : 0
                sensor.process(up: up + 0.025 * sin(t * 171), time: t)
            }
            print(hz, sensor.beatCount)
            precondition(sensor.beatCount == 10)
        }
        let interrupted = detector()
        for i in 0..<12 { interrupted.process(up: i < 9 ? -0.6 : 0.8, time: Double(i)/100) }
        interrupted.process(up: 0, time: 1)
        precondition(interrupted.beatCount == 0)
        print("Stale peaks after interruption:", interrupted.beatCount)
    }
}
