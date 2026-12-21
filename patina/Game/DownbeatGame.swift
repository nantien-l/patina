import Foundation
import Combine

/// 「抓第一拍」小遊戲的一局：一首片段、原速，從頭播到尾，每揮一下交給 `DownbeatRound` 判定。
///
/// 揮錯不會停：整首播完才結算正確率。
/// 只用播放器和揮拍偵測，不經過 `Conductor`：音樂照錄音的速度走，不會跟著你變速，
/// 這樣才練得到「不被音樂帶走、自己穩穩打在第一拍」。
final class DownbeatGame: ObservableObject {
    enum Stage: Equatable {
        case ready
        case playing
        case finished
    }

    /// 畫在跑道上的一下揮拍。
    struct Mark: Identifiable, Equatable {
        /// demo：示範小節裡遊戲替你敲的第 1 拍。
        enum Kind { case perfect, good, stray, missed, demo }
        let id = UUID()
        /// 在這首片段的第幾小節（有小數）。
        let position: Double
        let kind: Kind
    }

    let piece: Piece
    let audio: AudioManager
    let detector = BeatDetector()

    @Published private(set) var stage: Stage = .ready
    @Published private(set) var round: DownbeatRound
    /// 剛剛那一下的評語（Perfect、Beat 3、Missed…）。
    @Published private(set) var feedback: String?
    @Published private(set) var feedbackCount = 0
    @Published private(set) var marks: [Mark] = []
    /// 這首之前的最佳正確率（0…1）。
    @Published private(set) var best: Double?
    @Published private(set) var isNewBest = false
    /// 示範的第 1 拍敲了幾下（觸發手機輕震）。
    @Published private(set) var demoBeatCount = 0
    /// 最近一次示範第 1 拍被聽到的真實時間（判定圈亮一下金光用）。
    private(set) var demoPulseHost: Double?

    /// 沒在播放時跑道停在哪裡。
    private var frozenPosition: Double
    private var loop: Task<Void, Never>?

    init(audio: AudioManager, piece: Piece) {
        self.audio = audio
        self.piece = piece
        let round = Self.newRound(for: piece)
        self.round = round
        frozenPosition = round.barPosition(atSourceTime: 0)
        best = DownbeatBest.accuracy(for: piece.id)
        detector.onBeat = { [weak self] beat in self?.swing(beat) }
    }

    private static func newRound(for piece: Piece) -> DownbeatRound {
        DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece))
    }

    // MARK: - 進出

    func appear() {
        detector.start()
        // 用原本的混音（協奏曲也一樣），原速。
        audio.load(piece)
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
    }

    func leave() {
        loop?.cancel()
        loop = nil
        detector.stop()
        stage = .ready
        // 「Next Challenge」換首時，下一首可能已經載入、開始播了：那就不要去停它。
        guard audio.piece?.id == piece.id else { return }
        audio.resetPosition()
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
    }

    /// 從頭開始一局。
    func start() {
        loop?.cancel()
        round = Self.newRound(for: piece)
        frozenPosition = round.barPosition(atSourceTime: 0)
        feedback = nil
        marks = []
        isNewBest = false
        demoPulseHost = nil
        #if DEBUG
        autoplayStep = 0
        #endif
        best = DownbeatBest.accuracy(for: piece.id)
        if audio.piece?.id != piece.id || audio.isConcerto { audio.load(piece) }
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
        loop = Task { [weak self] in await self?.run() }
    }

    /// 模擬器、或不想揮手機時：點畫面或按空白鍵當作一下。
    func tap() { detector.simulateBeat() }

    // MARK: - 播放

    private func run() async {
        // 從音檔開頭播，讓第一拍前的音樂先出來，聽得到速度。
        audio.play(fromSourceTime: 0)
        stage = .playing
        let demo = round.demoDownbeatTimes
        var nextTick = 0, nextDemo = 0
        var saidYourTurn = demo.isEmpty
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled, stage == .playing else { return }
            guard audio.isPlaying, let time = audibleSourceTime() else { break } // 音檔播完了

            // 示範小節：替玩家敲出第 1 拍。提示音一送出就開始走喇叭延遲，
            // 所以在「錄音被送出到第 1 拍」時就敲，和音樂一起被聽到。
            let rendered = time + audio.outputLatency * Double(audio.playbackRate)
            while nextTick < demo.count, rendered >= demo[nextTick] - 0.008 {
                audio.playTick()
                nextTick += 1
            }
            // 耳朵聽到第 1 拍的那一刻：判定圈亮一下、輕震、跑道留一個金圈。
            while nextDemo < demo.count, time >= demo[nextDemo] {
                demoPulseHost = AudioManager.now()
                demoBeatCount += 1
                marks.append(Mark(position: Double(nextDemo), kind: .demo))
                say("Listen")
                nextDemo += 1
            }
            #if DEBUG
            autoplay(upTo: time)
            #endif
            if !saidYourTurn, nextDemo == demo.count,
               round.barPosition(atSourceTime: time) >= Double(round.warmupBars) - 0.5 {
                say("Your turn")
                saidYourTurn = true
            }
            for event in round.advance(toSourceTime: time) {
                if case .missed(let bar) = event { handle(event, at: Double(bar - 1)) }
            }
            if round.isFinished(atSourceTime: time) { break }
        }
        guard !Task.isCancelled else { return }
        // 音檔比最後一拍先結束時，剩下沒揮的第 1 拍也要算漏掉。
        for event in round.advance(toSourceTime: .greatestFiniteMagnitude) {
            if case .missed(let bar) = event { handle(event, at: Double(bar - 1)) }
        }
        finish()
    }

    private func finish() {
        frozenPosition = position()
        loop = nil
        audio.pause(fade: 0.8)
        if let accuracy = round.accuracy, round.scoredBars > 0 {
            if accuracy > (best ?? -1) {
                isNewBest = best != nil || accuracy > 0
                DownbeatBest.set(accuracy, for: piece.id)
            }
        }
        stage = .finished
    }

    #if DEBUG
    /// 截圖用：`-downbeatAutoplay YES` 時遊戲照一組固定的偏差自己揮，偶爾漏拍、偶爾揮到別拍。
    private var autoplayStep = 0
    private static let autoplayOffsets: [Double?] = [0.02, -0.05, 0.14, -0.03, nil, 0.06, -0.18, 0.01, 0.09, -0.07]

    private func autoplay(upTo time: Double) {
        guard UserDefaults.standard.bool(forKey: "downbeatAutoplay") else { return }
        while true {
            let bar = round.warmupBars + autoplayStep / 2
            guard bar < round.barCount else { return }
            let isStray = autoplayStep % 2 == 1
            let offset = Self.autoplayOffsets[(autoplayStep / 2) % Self.autoplayOffsets.count]
            // 每五小節在小節中間多揮一下。
            if isStray, (autoplayStep / 2) % 5 != 3 { autoplayStep += 1; continue }
            guard let offset else { autoplayStep += 1; continue }
            let target = isStray ? (round.downbeatTime(bar) + round.downbeatTime(min(bar + 1, round.barCount - 1))) / 2
                                 : round.downbeatTime(bar) + offset
            guard time >= target else { return }
            handle(round.swing(atSourceTime: target), at: round.barPosition(atSourceTime: target))
            autoplayStep += 1
        }
    }
    #endif

    // MARK: - 判定

    private func audibleSourceTime() -> Double? {
        guard let beat = audio.currentBeat else { return nil }
        return piece.beatMap.time(atBeat: beat)
    }

    /// 跑道目前在第幾小節（有小數）。
    func position() -> Double {
        guard stage == .playing, let time = audibleSourceTime() else { return frozenPosition }
        let value = round.barPosition(atSourceTime: time)
        frozenPosition = value
        return value
    }

    private func swing(_ beat: ConductorBeat) {
        guard stage == .playing, let heard = audio.audibleBeat(atHost: beat.time) else { return }
        let time = piece.beatMap.time(atBeat: heard)
        let event = round.swing(atSourceTime: time)
        handle(event, at: round.barPosition(atSourceTime: time))
    }

    private func handle(_ event: DownbeatRound.Event, at position: Double) {
        switch event {
        case .ignored:
            return
        case .hit(_, _, _, true), .stray(_, true):
            // 示範小節裡揮的不算，也不打斷「Listen」。
            return
        case .hit(_, _, let perfect, _):
            marks.append(Mark(position: position, kind: perfect ? .perfect : .good))
            say(perfect ? "Perfect" : "Good")
        case .stray(let stray, _):
            marks.append(Mark(position: position, kind: .stray))
            say(stray.word)
        case .missed:
            marks.append(Mark(position: position, kind: .missed))
            say("Missed")
        }
        if marks.count > 24 { marks.removeFirst(marks.count - 24) }
    }

    private func say(_ text: String) {
        feedback = text
        feedbackCount += 1
    }
}

extension DownbeatRound.Stray {
    /// 揮完那一下的短評。
    var word: String {
        switch self {
        case .wrongBeat(_, let beat): return "Beat \(beat)"
        case .early: return "Too early"
        case .late: return "Too late"
        }
    }
}

extension DownbeatRound {
    /// 結算卡上的一句話，順便說平均偏早還是偏晚，例如「Solid downbeats, a touch late.」
    var verdict: String {
        guard let accuracy else { return "Swing on beat one to score." }
        let base: String
        switch accuracy {
        case 0.95...: base = "Rock steady"
        case 0.85..<0.95: base = "Solid downbeats"
        case 0.7..<0.85: base = "Getting there"
        case 0.5..<0.7: base = "The music pulled you around"
        default: base = "Lost the pulse"
        }
        guard let offset = averageOffset else { return base + "." }
        let lean = abs(offset) <= 0.03 ? "right on time" : (offset < 0 ? "a touch early" : "a touch late")
        return "\(base), \(lean)."
    }
}

extension DownbeatRound {
    /// 結算頁的大字評等，用音樂會的語彙。
    var grade: String {
        guard let accuracy else { return "From the Top" }
        switch accuracy {
        case 0.95...: return "Bravo"
        case 0.85..<0.95: return "Encore"
        case 0.7..<0.85: return "Steady Hand"
        case 0.5..<0.7: return "Back to Rehearsal"
        default: return "From the Top"
        }
    }
}

/// 每首片段的最佳正確率，存在 UserDefaults。
enum DownbeatBest {
    private static func key(_ pieceID: String) -> String { "downbeatBest.\(pieceID)" }

    static func accuracy(for pieceID: String) -> Double? {
        UserDefaults.standard.object(forKey: key(pieceID)) as? Double
    }

    static func set(_ accuracy: Double, for pieceID: String) {
        UserDefaults.standard.set(accuracy, forKey: key(pieceID))
    }
}
