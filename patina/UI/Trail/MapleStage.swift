import SwiftUI
import Combine

/// 演奏中的光：記住最近幾拍、漆上到多深、舞台亮了多少。
/// 只讀 `Conductor` / `BeatDetector` 的公開狀態，不改變任何指揮邏輯。
final class MapleTrail: ObservableObject {
    struct Sweep {
        var time: Double
        /// 0.25…1.4：揮多用力。
        var strength: Double
        /// 0…1：跟樂團多準。
        var accuracy: Double
        /// −1…1：光斜著掃過去的方向（跟著手機左右傾斜）。
        var direction: Double
        /// 這道光出發時的拍距（秒），決定它掃多快。
        var period: Double
    }

    static let maxSweeps = 8

    private(set) var sweeps: [Sweep] = []
    /// 0…1：漆的深度，打得越準上得越快。
    private(set) var varnish: Double = 0
    /// 0…1：舞台底光，演得越久木頭越看得清楚。
    private(set) var reveal: Double = 0
    private(set) var lastBeatTime: Double?
    /// 最近的拍距（秒），呼吸光暈用。
    private(set) var period: Double = 0.6
    /// 上了幾層漆：演奏中夠準（準度 0.6 以上）的拍數。
    private(set) var coats = 0
    /// 曲終的時間；還沒曲終是 nil。
    private(set) var finaleAt: Double?

    /// 這次演奏的平均準度（曲終那道光的顏色用）。
    private var accuracySum: Double = 0
    private var playedBeats = 0

    private weak var conductor: Conductor?
    private var lastOffsetSeen: Double?
    private var cancellables: Set<AnyCancellable> = []

    func attach(to conductor: Conductor) {
        guard self.conductor !== conductor else { return }
        self.conductor = conductor
        cancellables = []
        // 晚一個 run loop 才讀：Conductor 處理完這一拍，lastOffset 才是這一拍的。
        conductor.detector.$beatCount
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.capture() }
            .store(in: &cancellables)
        // 「從頭」：phase 回到 ready、而且不是曲終 → 擦掉重來
        conductor.$phase
            .receive(on: RunLoop.main)
            .sink { [weak self, weak conductor] phase in
                guard let self, let conductor, phase == .ready, conductor.finale == nil else { return }
                self.clear()
            }
            .store(in: &cancellables)
        conductor.$finale
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] ended in
                if ended { self?.beginFinale() } else { self?.finaleAt = nil }
            }
            .store(in: &cancellables)
    }

    /// 曲終：最後一道慢慢的大光，掃完整片背板。
    private func beginFinale() {
        let now = AudioManager.now()
        finaleAt = now
        append(Sweep(time: now, strength: 1.4,
                     accuracy: playedBeats > 0 ? accuracySum / Double(playedBeats) : 0.7,
                     direction: 0, period: 1.3))
    }

    private func append(_ sweep: Sweep) {
        sweeps.append(sweep)
        if sweeps.count > Self.maxSweeps { sweeps.removeFirst(sweeps.count - Self.maxSweeps) }
    }

    func clear() {
        sweeps = []
        varnish = 0
        reveal = 0
        coats = 0
        accuracySum = 0
        playedBeats = 0
        finaleAt = nil
        lastBeatTime = nil
        lastOffsetSeen = nil
    }

    private func capture() {
        guard let conductor, let beat = conductor.detector.lastBeat, conductor.finale == nil else { return }
        let playing: Bool = { if case .scheduled = conductor.phase { return true } else { return false } }()

        let offset = conductor.lastOffset
        let fresh = offset != lastOffsetSeen ? offset : nil
        lastOffsetSeen = offset
        let accuracy = fresh.map { max(0, 1 - abs($0) / 0.15) } ?? (playing ? 0.7 : 0.45)

        // 真的揮：門檻約 0.2 g，用力揮可到 2 g 以上
        let raw = beat.isSimulated ? 0.85 : 0.3 + (beat.strength - 0.2) / 1.2
        let strength = min(max(raw, 0.25), 1.4) * (playing ? 1 : 0.55)

        let roll = conductor.detector.recentAttitude.last?.roll
        let direction = roll.map { min(max($0 / 0.6, -1), 1) }
            ?? (sweeps.count.isMultiple(of: 2) ? -0.7 : 0.7)

        if let last = lastBeatTime, beat.time - last < 2.5 {
            period = period * 0.6 + (beat.time - last) * 0.4
        }
        lastBeatTime = beat.time

        append(Sweep(time: beat.time, strength: strength, accuracy: accuracy, direction: direction, period: period))
        if playing {
            accuracySum += accuracy
            playedBeats += 1
            if accuracy >= 0.6 { coats += 1 }
            varnish = min(1, varnish + (0.3 + accuracy) / expectedSwings(conductor))
            reveal = min(1, reveal + 0.012)
        }
    }

    /// 這首從頭到尾大約要揮幾下：上漆的速度照曲子長短調整，
    /// 整首都準就會到克雷莫納紅，短的片段也看得到。
    private func expectedSwings(_ conductor: Conductor) -> Double {
        let beats = conductor.audio.beatMap?.count ?? 0
        return Double(max(24, beats * conductor.subdivision))
    }

    /// 給 shader 的拍子資料：每拍 5 個 float（經過秒數、力道、準度、方向、拍距），沒用到的填 −1。
    func shaderBeats(now: Double) -> [Float] {
        var out = [Float](repeating: -1, count: Self.maxSweeps * 5)
        for (i, s) in sweeps.enumerated() {
            out[i * 5] = Float(now - s.time)
            out[i * 5 + 1] = Float(s.strength)
            out[i * 5 + 2] = Float(s.accuracy)
            out[i * 5 + 3] = Float(s.direction)
            out[i * 5 + 4] = Float(s.period)
        }
        return out
    }
}

/// 指揮台背景：一片上了漆的虎紋楓木，每一拍有一道光掃過。
struct MapleStage: View {
    @ObservedObject var conductor: Conductor
    let trail: MapleTrail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // GeometryReader 要在外面：TimelineView 的內容一定要用到 context，
        // 不然 SwiftUI 會當成沒變而略過重畫，光就只在拍點上跳一格。
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let _ = context.date
                let now = AudioManager.now()
                let u = uniforms(now: now)
                Rectangle()
                    .fill(.black)
                    .colorEffect(ShaderLibrary.mapleFlame(
                        .float2(geo.size),
                        .float(Float(now.truncatingRemainder(dividingBy: 1000))),
                        .float(Float(trail.varnish)),
                        .float(Float(trail.reveal)),
                        .float(Float(u.breath)),
                        .float(Float(u.flash)),
                        .float(Float(u.tilt)),
                        .float(Float(u.lit)),
                        .floatArray(reduceMotion ? [] : trail.shaderBeats(now: now))
                    ))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { trail.attach(to: conductor) }
    }

    private func uniforms(now: Double) -> (breath: Double, flash: Double, tilt: Double, lit: Double) {
        var breath = 0.35 + 0.35 * sin(now * .pi)   // 等你起拍：慢慢呼吸
        if let last = trail.lastBeatTime, now - last < 2.5 {
            let frac = min(1, (now - last) / trail.period)
            breath = (1 - frac) * (1 - frac)
        }
        var flash = 0.0
        if case .scheduled(let entry) = conductor.phase, now >= entry {
            flash = exp(-(now - entry) / 0.6)       // 樂團進來那一下，整片木頭亮起
        }
        if conductor.phase == .paused { breath *= 0.3 }
        let attitude = conductor.detector.recentAttitude.last.map { $0.roll * 0.8 + $0.pitch * 0.4 }
        var tilt = attitude ?? 0
        var lit = 0.0
        if let finaleAt = trail.finaleAt {
            // 曲終：2.5 秒內整片亮起，傾斜的效果也一起放大，轉動手機就看得到虎紋翻面
            let t = min(1, max(0, (now - finaleAt) / 2.5))
            lit = t * t * (3 - 2 * t)
            breath = 0.3 * lit
            // 沒有感測器（模擬器）就自己慢慢晃；從 0 開始，不會跳一下
            tilt = attitude.map { $0 * (1 + 1.5 * lit) } ?? sin((now - finaleAt) * 0.6) * 0.6
        }
        return (breath, flash, reduceMotion ? 0 : tilt, lit)
    }
}
