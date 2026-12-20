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

        // 揮拍幅度：同樣的速度，揮得大（加速度大一倍）量到的幅度要比較大；拍點數不變。
        func amplitudes(scale: Double) -> [Double] {
            let sensor = detector()
            var sizes: [Double] = []
            sensor.onBeat = { if let a = $0.amplitude { sizes.append(a) } }
            for i in 0..<500 {
                let t = Double(i) / 100
                let phase = t.truncatingRemainder(dividingBy: 0.5)
                let up = phase < 0.1 ? -0.45 : phase < 0.18 ? 0.65 : 0
                sensor.process(up: up * scale + 0.025 * sin(t * 171), time: t)
            }
            precondition(sensor.beatCount == 10)
            return sizes
        }
        let small = amplitudes(scale: 1), big = amplitudes(scale: 2)
        let mean = { (xs: [Double]) in xs.reduce(0, +) / Double(xs.count) }
        print("Stroke size small / big:", mean(small), mean(big))
        precondition(small.count == 10 && big.count == 10)
        precondition(mean(big) > mean(small) * 1.6)
        var simulated: ConductorBeat?
        let tapper = detector()
        tapper.onBeat = { simulated = $0 }
        tapper.simulateBeat(at: 1)
        precondition(simulated?.amplitude == nil)
    }
}
