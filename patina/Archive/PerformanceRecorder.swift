import Foundation
import Combine

/// 在旁邊聽指揮台發生的事，把一次演出記成 `PerformanceLog`。
/// 只「聽」`Conductor`、`BeatDetector`、`AudioManager` 公開的狀態，不改變速和起奏的邏輯。
///
/// 順序上靠的是 `@Published` 在值改變「之前」就通知：
/// 偵測器先發 `lastBeat`（我們記下一拍），接著 `Conductor` 處理這一拍時才更新
/// `lastOffset`、`conductedBPM`（我們補到剛剛那一拍上）。
final class PerformanceRecorder: ObservableObject {
    /// 錄到一半的紀錄；沒在演奏是 nil。
    @Published private(set) var current: PerformanceLog?
    /// 最近一次完成的演出（曲終時產生）。
    @Published private(set) var lastFinished: PerformanceLog?

    /// 曲終時呼叫，交給檔案館存檔。
    var onFinish: ((PerformanceLog) -> Void)?

    private weak var conductor: Conductor?
    private var cancellables: Set<AnyCancellable> = []
    private var sampler: AnyCancellable?
    /// t = 0 的真實時間（第一次起奏的那一刻）。
    private(set) var origin: Double = 0
    private var lastMotionTime = -Double.infinity
    private var lastAttitudeTime = -Double.infinity
    private var pieceID = ""

    /// 動作資料最密幾秒一筆（50 Hz）。
    private let motionSpacing = 0.02
    /// 姿態最密幾秒一筆（約 33 Hz）。
    private let attitudeSpacing = 0.03
    private let tempoSpacing = 0.1

    func attach(to conductor: Conductor, pieceID: String) {
        guard self.conductor !== conductor || self.pieceID != pieceID else { return }
        cancellables = []
        self.conductor = conductor
        self.pieceID = pieceID
        current = nil

        conductor.detector.$lastBeat
            .compactMap { $0 }
            .sink { [weak self] beat in self?.record(beat) }
            .store(in: &cancellables)
        conductor.$lastOffset
            .compactMap { $0 }
            .sink { [weak self] offset in self?.amendLastBeat { $0.offset = offset } }
            .store(in: &cancellables)
        conductor.$conductedBPM
            .compactMap { $0 }
            .sink { [weak self] bpm in self?.amendLastBeat { $0.bpm = bpm } }
            .store(in: &cancellables)
        conductor.$phase
            .removeDuplicates()
            .sink { [weak self] phase in self?.phaseChanged(to: phase) }
            .store(in: &cancellables)
        conductor.$finale
            .compactMap { $0 }
            .sink { [weak self] record in self?.finish(record) }
            .store(in: &cancellables)
    }

    func detach() {
        cancellables = []
        sampler = nil
        current = nil
        conductor = nil
    }

    // MARK: - 狀態

    private func phaseChanged(to phase: Conductor.Phase) {
        switch phase {
        case .scheduled(let entry):
            if current == nil {
                origin = entry
                lastMotionTime = AudioManager.now() - 1
                lastAttitudeTime = lastMotionTime
                current = PerformanceLog(pieceID: pieceID, startedAt: Date(), duration: 0)
                current?.events.append(.init(t: 0, kind: .entry))
            } else {
                current?.events.append(.init(t: entry - origin, kind: .resume))
            }
            startSampling()
        case .paused:
            current?.events.append(.init(t: AudioManager.now() - origin, kind: .cutOff))
            sampleMotion()
            sampler = nil
        case .ready:
            // 曲終會先送 finale（已經存好、清掉 current）。走到這裡還有紀錄 = 重來或離開，丟掉。
            sampler = nil
            current = nil
        case .countingIn, .soloIntro:
            break
        }
    }

    private func finish(_ record: PerformanceRecord) {
        guard var log = current else { return }
        sampleMotion()
        log.duration = record.duration
        log.events.append(.init(t: AudioManager.now() - origin, kind: .finale))
        current = nil
        sampler = nil
        lastFinished = log
        onFinish?(log)
    }

    // MARK: - 每一拍

    private func record(_ beat: ConductorBeat) {
        guard current != nil, case .scheduled(let entry) = conductor?.phase,
              beat.time > entry - 0.25 else { return }
        let music = conductor?.audio.audibleBeat(atHost: beat.time)
        current?.beats.append(.init(t: beat.time - origin, strength: beat.strength, offset: nil,
                                    bpm: nil, musicBeat: music, isSimulated: beat.isSimulated))
    }

    /// 把 `Conductor` 剛算出來的值補到最後一拍上（只補同一個瞬間的那一拍）。
    private func amendLastBeat(_ change: (inout PerformanceLog.Beat) -> Void) {
        guard var log = current, var beat = log.beats.last,
              let lastBeat = conductor?.detector.lastBeat,
              abs((beat.t + origin) - lastBeat.time) < 0.001 else { return }
        change(&beat)
        log.beats[log.beats.count - 1] = beat
        current = log
    }

    // MARK: - 取樣

    private func startSampling() {
        sampler = Timer.publish(every: tempoSpacing, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.sampleTempo()
                self?.sampleMotion()
            }
    }

    private func sampleTempo() {
        guard current != nil, let conductor else { return }
        let audio = conductor.audio
        let now = AudioManager.now()
        let rate = Double(audio.playbackRate)
        let music = audio.currentBeat
        var orchestra: Double?
        if let map = audio.beatMap, let music {
            orchestra = map.recordedBPM(atBeat: music) * rate * Double(conductor.subdivision)
        }
        current?.tempo.append(.init(t: now - origin, conductedBPM: conductor.conductedBPM,
                                    orchestraBPM: orchestra, rate: rate, musicBeat: music))
    }

    /// 偵測器只留最近約 2 秒的訊號，所以每 0.1 秒把新的部分搬過來。
    private func sampleMotion() {
        guard current != nil, let detector = conductor?.detector else { return }
        var added: [PerformanceLog.MotionSample] = []
        for sample in detector.recentSignal where sample.time >= lastMotionTime + motionSpacing {
            added.append(.init(t: sample.time - origin, value: sample.value))
            lastMotionTime = sample.time
        }
        if !added.isEmpty { current?.motion.append(contentsOf: added) }

        var turned: [PerformanceLog.AttitudeSample] = []
        for a in detector.recentAttitude where a.time >= lastAttitudeTime + attitudeSpacing {
            turned.append(.init(t: a.time - origin, x: a.x, y: a.y, z: a.z, w: a.w,
                                pitch: a.pitch, roll: a.roll, yaw: a.yaw))
            lastAttitudeTime = a.time
        }
        if !turned.isEmpty { current?.attitude.append(contentsOf: turned) }
    }
}
