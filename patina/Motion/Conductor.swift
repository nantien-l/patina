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
}

/// 指揮的大腦：把「揮拍」轉成「樂團什麼時候進來、用多快的速度」。
///
/// - 起奏：先揮預備拍（預設 2 下）。用預備拍的間隔算出你要的速度，
///   預測下一下落在什麼時候，音樂提前排好在那一刻響起，所以不會慢半拍。
/// - 演奏中：每揮一下，樂團的速度就往你的速度靠（不揮的話，樂團照目前速度繼續演奏）。
/// - 收拍（按鈕）：樂團淡出停下；再給預備拍，就從停下的地方接下去。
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
    }

    @Published private(set) var phase: Phase = .ready
    /// 起奏前的預備拍數。0 = 揮下去就進來；1 = 一下預備（用錄音原速）；2 = 兩下預備（用你的速度，預設）。
    @Published var countInBeats = 2
    /// 從地圖上的第幾拍開始。
    @Published var startBeat = 0
    /// 開著：演奏中樂團會跟著你的速度變快變慢。
    @Published var followsTempo = true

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
    /// 你一下幾秒（平滑後的估計）。
    private var gapEstimate: Double?
    /// 上一下指揮拍的時間。
    private var previousBeatTime: Double?
    /// 收拍時停在第幾拍，續奏從這裡接。
    private var heldBeat: Double?
    /// 目前的播放倍率。
    private var baseRate: Double = 1
    private var cancellables: Set<AnyCancellable> = []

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
        detector.stop()
        // 先離開演奏狀態，停下音樂才不會被當成曲終
        phase = .ready
        countIn = []
        audio.stop()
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
        finale = PerformanceRecord(averageBPM: averageBPM, averageOffset: averageOffset, duration: playedSeconds)
        heldBeat = nil
        countIn = []
        phase = .ready
    }

    // MARK: - 處理每一拍

    private func handle(_ beat: ConductorBeat) {
        guard finale == nil else { return } // 曲終畫面上揮拍不起奏
        switch phase {
        case .ready, .countingIn, .paused:
            countInBeat(at: beat.time)
        case .scheduled(let entry):
            // 下拍前一點點的揮拍就是「下拍本身」，也算進來。更早的忽略。
            guard beat.time > entry - 0.25 else { return }
            measureOffset(at: beat.time)
            followTempo(at: beat.time)
        }
    }

    // MARK: - 起奏

    private func countInBeat(at time: Double) {
        // 預備拍之間停太久（超過 2.5 秒），就重新開始數。
        if let last = countIn.last, time - last > 2.5 { countIn = [] }
        countIn.append(time)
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
            playedSeconds = 0
            finale = nil
        }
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
        let userGap = measuredGap ?? (resuming ? gapEstimate : nil) ?? recordedGap / k

        baseRate = min(max(recordedGap / (userGap * k), 0.5), 2.0)
        audio.playbackRate = Float(baseRate)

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
        gapEstimate = userGap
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

    /// 每揮一下，更新你的速度，並把樂團的速度往你靠過去。
    /// 1. 速度：你一下幾秒（平滑過，不會因為一下手抖就暴衝）→ 換算成播放倍率。
    ///    用的是錄音「在這個位置」原本的速度，所以錄音本身的快慢起伏會被抵銷。
    /// 2. 對齊：你比樂團早，樂團暫時再快一點追上你；比較晚，就稍微等你。
    private func followTempo(at time: Double) {
        guard let previous = previousBeatTime, let estimate = gapEstimate,
              let map = audio.beatMap, let heard = audio.audibleBeat(atHost: time) else {
            previousBeatTime = time
            return
        }
        previousBeatTime = time

        // 這一下和上一下的間隔；漏抓一下時間隔會變兩倍，除以二還原。
        var gap = time - previous
        if gap > estimate * 1.6 && gap < estimate * 2.4 { gap /= 2 }
        guard gap > estimate * 0.6 && gap < estimate * 1.6 else { return } // 太離譜的不採用

        // 平滑：新的速度只採用 40%。
        let smoothed = estimate + 0.4 * (gap - estimate)
        gapEstimate = smoothed
        conductedBPM = 60 / smoothed
        bpmSamples.append(60 / smoothed)

        guard followsTempo else { return }
        let k = Double(subdivision)
        let recordedGap = 60 / map.recordedBPM(atBeat: heard)
        var target = recordedGap / (smoothed * k)
        if let offset = lastOffset {
            target *= min(max(1 - 0.3 * offset / smoothed, 0.85), 1.15)
        }
        target = min(max(target, 0.5), 2.0)

        // 往目標靠 60%，聽起來是「追上來」而不是「跳過去」。
        baseRate += 0.6 * (target - baseRate)
        audio.playbackRate = Float(baseRate)
    }

    /// 比較你這一下和樂團最近的拍點（含細分拍）差多少。
    private func measureOffset(at time: Double) {
        let k = Double(subdivision)
        guard let heard = audio.audibleBeat(atHost: time),
              let orchestra = audio.hostTime(whenBeatSounds: (heard * k).rounded() / k) else { return }
        lastOffset = time - orchestra
        offsetSamples.append(time - orchestra)
    }
}
