import Foundation
import Combine

/// 一次完整演出的紀錄，曲終畫面用。
nonisolated struct PerformanceRecord: Equatable, Sendable {
    /// 你的平均速度（BPM，以你揮的拍為單位）。
    var averageBPM: Double?
    /// 你和樂團的平均誤差（秒，取絕對值）。
    var averageOffset: Double?
    /// 實際演奏的時間（秒，不含收拍停下的時間）。
    var duration: Double
    /// 協奏曲：跟獨奏家黏得多緊。不是協奏曲（或沒記到）時是 nil。
    var ensemble: EnsembleReport? = nil
}

/// 指揮的大腦：把「揮拍」轉成「樂團什麼時候進來、用多快的速度」。
///
/// - 起奏：先揮預備拍（預設 2 下）。用預備拍的間隔算出你要的速度，
///   預測下一下落在什麼時候，音樂提前排好在那一刻響起，所以不會慢半拍。
/// - 演奏中：每揮一下，樂團的速度就往你的速度靠（不揮的話，樂團照目前速度繼續演奏）。
/// - 強弱：揮得越大越大聲、越小越小聲（預備拍的大小當作中強，算式在 `DynamicsFollower`）。
///   和變速是分開的兩層，關掉其中一個不影響另一個。
/// - 收拍（按鈕）：樂團淡出停下；再給預備拍，就從停下的地方接下去。
/// - 協奏曲：獨奏永遠照錄音原速，只有樂團跟著你。開頭若是獨奏的前奏（`Concerto.orchestraEntry`），
///   揮一下就開始播前奏，樂團進來前跳提示；前奏最後幾下揮拍當作預備拍，量出樂團進來的速度。
final class Conductor: ObservableObject {
    enum Phase: Equatable {
        /// 等你開始。
        case ready
        /// 預備拍打到第幾下了。
        case countingIn(count: Int)
        /// 演奏中；entry 是樂團進來的真實時間。
        case scheduled(entry: Double)
        /// 收拍了，等預備拍續奏。
        case paused
        /// 協奏曲的獨奏前奏正在照原速播；entry 是樂團該進來（交給你指揮）的真實時間。
        case soloIntro(entry: Double)
    }

    @Published private(set) var phase: Phase = .ready {
        didSet { updateEnsembleSampling() }
    }
    /// 起奏前的預備拍數。0 = 揮下去就進來；1 = 一下預備（用錄音原速）；2 = 兩下預備（用你的速度，預設）。
    @Published var countInBeats = 2
    /// 從地圖上的第幾拍開始。
    @Published var startBeat = 0
    /// 開著：演奏中樂團會跟著你的速度變快變慢。
    @Published var followsTempo = true
    /// 開著：揮得越大樂團越大聲。關掉時音量回到錄音原本的大小。
    @Published var followsDynamics = false {
        didSet {
            guard followsDynamics != oldValue else { return }
            audio.fadeMusic(to: followsDynamics ? dynamics.volume : 1, over: 0.3)
        }
    }

    /// 最近一次指揮拍和樂團拍點差幾秒：正數 = 你比樂團晚，負數 = 你比樂團早。
    @Published private(set) var lastOffset: Double?
    /// 你在拍點地圖的「一拍」裡揮幾下（地圖一小節記一個點、你一小節揮兩下 → 2）。
    @Published private(set) var subdivision = 1
    /// 估計的你的速度（BPM，以你揮的拍為單位）。
    @Published private(set) var conductedBPM: Double?
    /// 音樂自己播到結尾時的演出紀錄；還沒曲終是 nil。曲終後揮拍不會再起奏，要先 `reset()`。
    @Published private(set) var finale: PerformanceRecord?

    let audio: AudioManager
    let detector = BeatDetector()

    private var countIn: [Double] = []
    /// 預備拍每一下的幅度，起奏時拿來當「中強」的基準。
    private var countInAmplitudes: [Double] = []
    private var dynamics = DynamicsFollower()
    /// 你的速度和樂團的倍率；起奏時建立，收拍後留著給續奏用。
    private var follower: TempoFollower?
    /// 上一下指揮拍的時間。
    private var previousBeatTime: Double?
    /// 收拍時停在第幾拍，續奏從這裡接。
    private var heldBeat: Double?
    private var cancellables: Set<AnyCancellable> = []
    /// 協奏曲：演奏中每 0.1 秒記一次樂團和獨奏差多少。
    private var ensembleSamples: [EnsembleReport.Sample] = []
    private var ensembleTask: Task<Void, Never>?
    /// 獨奏前奏播到樂團進來那一刻，把指揮交給你。
    private var takeOverTask: Task<Void, Never>?

    /// 樂團進來前多少秒開始跳提示。
    static let cueSeconds = 6.0

    // 演出紀錄
    private var bpmSamples: [Double] = []
    private var offsetSamples: [Double] = []
    private var playedSeconds: Double = 0
    /// 這一段開始發聲的真實時間（收拍時累加進 playedSeconds）。
    private var segmentStart: Double?

    init(audio: AudioManager) {
        self.audio = audio
        detector.onBeat = { [weak self] beat in self?.handle(beat) }
        // 音樂自己播完了：曲終，回到「準備」狀態
        audio.$isPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                guard let self, !playing, case .scheduled = self.phase else { return }
                self.finish()
            }
            .store(in: &cancellables)
    }

    func start() { detector.start() }
    func stop() {
        cancelTakeOver()
        detector.stop()
        // 先離開演奏狀態，停下音樂才不會被當成曲終
        phase = .ready
        countIn = []
        countInAmplitudes = []
        audio.stop()
        // 離開指揮台後，其他頁面用原本的音量播放。
        audio.fadeMusic(to: 1, over: 0)
    }

    /// 模擬器 / 沒感測器時：點畫面或按空白鍵當作一拍。
    func tap() { detector.simulateBeat() }

    // MARK: - 保險按鈕

    /// 收拍：樂團淡出停下，再給預備拍就從下一下接著演奏。
    func cutOff() {
        guard case .scheduled = phase, let current = audio.currentBeat else { return }
        let k = Double(subdivision)
        audio.pause(fade: 0.2)
        heldBeat = (current * k).rounded(.up) / k
        countIn = []
        if let start = segmentStart { playedSeconds += max(0, AudioManager.now() - start) }
        segmentStart = nil
        phase = .paused
    }

    /// 收拍後不給預備拍，直接從停下的地方接下去（沿用停下前的速度）。
    func resumeNow() {
        guard phase == .paused, finale == nil else { return }
        let now = AudioManager.now()
        countIn = [now]
        enter(now: now)
    }

    /// 回到開頭，重新起奏。
    func reset() {
        cancelTakeOver()
        // 先離開演奏狀態，停下音樂才不會被當成曲終
        phase = .ready
        audio.resetPosition()
        countIn = []
        heldBeat = nil
        lastOffset = nil
        finale = nil
        segmentStart = nil
    }

    /// 曲終：整理這次演出的紀錄。
    private func finish() {
        if let start = segmentStart { playedSeconds += max(0, AudioManager.now() - start) }
        segmentStart = nil
        let averageBPM = bpmSamples.isEmpty ? nil : bpmSamples.reduce(0, +) / Double(bpmSamples.count)
        let averageOffset = offsetSamples.isEmpty
            ? nil : offsetSamples.map { abs($0) }.reduce(0, +) / Double(offsetSamples.count)
        finale = PerformanceRecord(averageBPM: averageBPM, averageOffset: averageOffset, duration: playedSeconds,
                                   ensemble: ensembleSamples.count >= 10 ? EnsembleReport(samples: ensembleSamples) : nil)
        heldBeat = nil
        countIn = []
        phase = .ready
    }

    // MARK: - 處理每一拍

    private func handle(_ beat: ConductorBeat) {
        guard finale == nil else { return } // 曲終畫面上揮拍不起奏
        switch phase {
        case .ready where soloIntroBeat != nil:
            startSoloIntro()
        case .ready, .countingIn, .paused:
            countInBeat(at: beat.time, amplitude: beat.amplitude)
        case .soloIntro(let entry):
            // 前奏最後幾秒的揮拍當作預備拍（量速度和大小）；更早的不理。
            guard beat.time > entry - Self.cueSeconds else { return }
            if beat.time > entry - 0.25 {
                takeOver(at: entry)
                handle(beat)
                return
            }
            if let last = countIn.last, beat.time - last > 2.5 {
                countIn = []
                countInAmplitudes = []
            }
            countIn.append(beat.time)
            if let amplitude = beat.amplitude { countInAmplitudes.append(amplitude) }
        case .scheduled(let entry):
            // 下拍前一點點的揮拍就是「下拍本身」，也算進來。更早的忽略。
            guard beat.time > entry - 0.25 else { return }
            measureOffset(at: beat.time)
            followTempo(at: beat.time)
            followDynamics(beat)
        }
    }

    // MARK: - 協奏曲的獨奏前奏

    /// 這一次要先播獨奏前奏：協奏曲、從頭開始、樂團不是一開始就進來。
    private var soloIntroBeat: Int? {
        guard audio.isConcerto, heldBeat == nil, finale == nil,
              let entry = audio.piece?.concerto?.orchestraEntry, entry > startBeat else { return nil }
        return entry
    }

    /// 樂團該進來時，還有幾秒（前奏中才有值）。
    var secondsUntilOrchestra: Double? {
        guard case .soloIntro(let entry) = phase else { return nil }
        return max(0, entry - AudioManager.now())
    }

    private func startSoloIntro() {
        guard let entryBeat = soloIntroBeat else { return }
        countIn = []
        countInAmplitudes = []
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
        audio.play(fromBeat: Double(startBeat))
        guard let entry = audio.hostTime(whenBeatSounds: Double(entryBeat)) else { return }
        phase = .soloIntro(entry: entry)
        takeOverTask = Task { @MainActor [weak self] in
            let wait = entry - AudioManager.now()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, case .soloIntro = self.phase else { return }
            self.takeOver(at: entry)
        }
    }

    /// 樂團進來了，從這一刻起照你的速度。前奏最後有揮兩下以上，就用你揮的速度；不然先照錄音。
    private func takeOver(at entry: Double) {
        cancelTakeOver()
        guard let map = audio.beatMap, let entryBeat = audio.piece?.concerto?.orchestraEntry else { return }
        bpmSamples = []
        offsetSamples = []
        ensembleSamples = []
        playedSeconds = 0
        dynamics = DynamicsFollower()
        dynamics.calibrate(with: countInAmplitudes)
        audio.fadeMusic(to: followsDynamics ? dynamics.volume : 1, over: 0.3)
        countInAmplitudes = []

        let recordedGap = 60 / map.recordedBPM(atBeat: Double(entryBeat))
        var measuredGap: Double?
        if countIn.count >= 2 {
            let gaps = zip(countIn.dropFirst(), countIn).map { $0 - $1 }
            measuredGap = gaps.reduce(0, +) / Double(gaps.count)
        }
        subdivision = resolveSubdivision(map: map, recordedGap: recordedGap, measuredGap: measuredGap)
        let k = Double(subdivision)
        let userGap = measuredGap ?? recordedGap / k
        let entryFollower = TempoFollower(gap: userGap, rate: recordedGap / (userGap * k))
        follower = entryFollower
        if followsTempo { audio.glide(to: entryFollower.rate, over: min(userGap, 0.8)) }
        previousBeatTime = countIn.last
        conductedBPM = 60 / userGap
        bpmSamples.append(60 / userGap)
        segmentStart = entry
        countIn = []
        lastOffset = nil
        phase = .scheduled(entry: entry)
    }

    // MARK: - 協奏曲：記下跟獨奏差多少

    /// 只在演奏中、而且是協奏曲時記錄；收拍、曲終、離開就停。
    private func updateEnsembleSampling() {
        guard case .scheduled(let entry) = phase, audio.isConcerto else {
            ensembleTask?.cancel()
            ensembleTask = nil
            return
        }
        guard ensembleTask == nil else { return }
        ensembleTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                // 樂團還沒真的進來（預備拍排好、還沒響）不算。
                guard AudioManager.now() >= entry, let lead = self.audio.orchestraLead,
                      let beat = self.audio.currentBeat, let map = self.audio.beatMap else { continue }
                let bar = max(map.barAndBeat(ofBeat: Int(beat.rounded(.down))).bar, 1)
                self.ensembleSamples.append(.init(bar: bar, lead: lead))
            }
        }
    }

    private func cancelTakeOver() {
        takeOverTask?.cancel()
        takeOverTask = nil
    }

    // MARK: - 起奏

    private func countInBeat(at time: Double, amplitude: Double?) {
        // 預備拍之間停太久（超過 2.5 秒），就重新開始數。
        if let last = countIn.last, time - last > 2.5 {
            countIn = []
            countInAmplitudes = []
        }
        countIn.append(time)
        if let amplitude { countInAmplitudes.append(amplitude) }
        if countIn.count > countInBeats {
            // 預備拍數為 0：這一下本身就是下拍，馬上進來。
            enter(now: time)
        } else if countIn.count == countInBeats {
            enter(now: nil)
        } else {
            phase = .countingIn(count: countIn.count)
        }
    }

    /// 算速度、決定一小節揮幾下、排程音樂。
    /// - now: 有值代表「這一下就是下拍」，立刻開始；nil 代表依預備拍預測下拍時刻。
    private func enter(now downbeat: Double?) {
        guard let map = audio.beatMap, let lastSwing = countIn.last else { return }
        let resuming = heldBeat != nil
        let entryBeat = heldBeat ?? Double(startBeat)
        if !resuming {
            bpmSamples = []
            offsetSamples = []
            ensembleSamples = []
            playedSeconds = 0
            finale = nil
            // 新的一次演出：預備拍的大小就是中強，從中強開始。續奏則沿用停下前的強弱。
            dynamics = DynamicsFollower()
            dynamics.calibrate(with: countInAmplitudes)
            audio.fadeMusic(to: followsDynamics ? dynamics.volume : 1, over: 0)
        }
        countInAmplitudes = []
        let recordedGap = 60 / map.recordedBPM(atBeat: entryBeat) // 錄音一拍（地圖單位）幾秒

        // 兩下以上的預備拍才量得到你的速度；不然先用錄音原速。
        let prep = downbeat == nil ? countIn : Array(countIn.dropLast())
        var measuredGap: Double?
        if prep.count >= 2 {
            let gaps = zip(prep.dropFirst(), prep).map { $0 - $1 }
            measuredGap = gaps.reduce(0, +) / Double(gaps.count)
        }
        // 續奏時沿用原本的「一小節揮幾下」；量不到新速度就沿用停下前的速度。
        if !resuming {
            subdivision = resolveSubdivision(map: map, recordedGap: recordedGap, measuredGap: measuredGap)
        }
        let k = Double(subdivision)
        let userGap = measuredGap ?? (resuming ? follower?.gap : nil) ?? recordedGap / k

        let entryFollower = TempoFollower(gap: userGap, rate: recordedGap / (userGap * k))
        follower = entryFollower
        audio.playbackRate = Float(entryFollower.rate)

        if let downbeat {
            audio.play(fromBeat: entryBeat)
            previousBeatTime = downbeat
            let entry = AudioManager.now()
            segmentStart = entry
            phase = .scheduled(entry: entry)
        } else {
            // 預測下拍：最後一下預備拍再過一個間隔，音樂提前排好在那一刻響起。
            let entry = lastSwing + userGap
            audio.play(fromBeat: entryBeat, soundingAt: entry)
            previousBeatTime = lastSwing
            segmentStart = entry
            phase = .scheduled(entry: entry)
        }
        conductedBPM = 60 / userGap
        bpmSamples.append(60 / userGap)
        heldBeat = nil
        countIn = []
        lastOffset = nil
    }

    /// 你在地圖的一拍裡揮幾下：曲目有指定就照指定；量得到速度就找最接近錄音原速的；
    /// 都沒有就挑讓你一下約 0.7 秒的那個（大多數人揮起來舒服的速度）。
    private func resolveSubdivision(map: BeatMap, recordedGap: Double, measuredGap: Double?) -> Int {
        if let fixed = map.swingsPerBeat, fixed >= 1 { return fixed }
        let reference = measuredGap ?? 0.7
        let ratio = recordedGap / reference
        return (1...4).min { abs(log(ratio / Double($0))) < abs(log(ratio / Double($1))) } ?? 1
    }

    // MARK: - 變速

    /// 每揮一下，更新你的速度，並把樂團的速度往你靠過去（算式在 `TempoFollower`）。
    /// 用的是錄音「在這個位置」原本的速度，所以錄音本身的快慢起伏會被抵銷。
    private func followTempo(at time: Double) {
        guard let previous = previousBeatTime, var next = follower,
              let map = audio.beatMap, let heard = audio.audibleBeat(atHost: time) else {
            previousBeatTime = time
            return
        }
        previousBeatTime = time

        guard next.measure(gap: time - previous) else {
            follower = next
            return
        }
        conductedBPM = 60 / next.gap
        bpmSamples.append(60 / next.gap)

        if followsTempo {
            let recordedGap = 60 / map.recordedBPM(atBeat: heard) / Double(subdivision)
            // 還在滑向新速度時先不對齊，不然兩邊會互相拉扯。
            next.follow(recordedGap: recordedGap, offset: audio.isGliding ? nil : lastOffset)
            audio.glide(to: next.rate, over: next.glideSeconds)
        }
        follower = next
    }

    // MARK: - 強弱

    /// 每揮一下，依幅度更新音量目標，並用大約半拍到一拍的時間柔和地變過去。
    /// 模擬的拍（點螢幕、空白鍵）沒有幅度，音量不變。
    private func followDynamics(_ beat: ConductorBeat) {
        guard let amplitude = beat.amplitude, dynamics.measure(amplitude: amplitude),
              followsDynamics else { return }
        let gap = follower?.gap ?? 0.6
        audio.fadeMusic(to: dynamics.volume, over: min(max(gap * 0.9, 0.25), 0.9))
    }

    /// 比較你這一下和樂團最近的拍點（含細分拍）差多少。
    private func measureOffset(at time: Double) {
        let k = Double(subdivision)
        guard let map = audio.beatMap, let heard = audio.audibleBeat(atHost: time),
              let orchestra = audio.hostTime(whenBeatSounds: (heard * k).rounded() / k) else { return }
        let period = 60 / map.recordedBPM(atBeat: heard) / k / Double(audio.playbackRate)
        let nearest = time - orchestra
        let offset = follower?.resolveOffset(nearest, period: period) ?? nearest
        lastOffset = offset
        offsetSamples.append(offset)
    }
}
