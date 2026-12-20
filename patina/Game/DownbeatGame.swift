import Foundation
import Combine

/// 「抓第一拍」小遊戲的進行：輪流播 App 裡的片段，每揮一下交給 `DownbeatRound` 判定。
///
/// 像小恐龍一樣沒有終點：一首片段撐過去，就換下一首、速度快一點（每首 +6%，最多 1.36 倍）。
/// 只用播放器和揮拍偵測，不經過 `Conductor`：音樂照錄音的速度走，不會跟著你變速，
/// 這樣才練得到「不被音樂帶走、自己穩穩打在第一拍」。
final class DownbeatGame: ObservableObject {
    enum Stage: Equatable {
        case ready
        /// 換曲之間的過場（顯示「Level 2 · 1.06×」）。
        case intro
        case playing
        case over
    }

    /// 畫在跑道上的一下揮拍。
    struct Mark: Identifiable, Equatable {
        enum Kind { case perfect, good, slip, fatal }
        let id = UUID()
        /// 在這首片段的第幾小節（有小數）。
        let position: Double
        let kind: Kind
    }

    @Published private(set) var stage: Stage = .ready
    @Published private(set) var piece: Piece?
    /// 這一輪的第幾首（從 1 算）。
    @Published private(set) var level = 1
    @Published private(set) var rate = 1.0
    @Published private(set) var score = 0
    /// 連續幾下「完美」。
    @Published private(set) var perfectStreak = 0
    /// 剛剛那一下的評語（Perfect、Good…）。
    @Published private(set) var feedback: String?
    @Published private(set) var feedbackCount = 0
    @Published private(set) var marks: [Mark] = []
    @Published private(set) var death: DownbeatRound.Death?
    @Published private(set) var best: Int
    @Published private(set) var isNewBest = false

    private(set) var round: DownbeatRound?
    /// 沒在播放時跑道停在哪裡。
    private var frozenPosition: Double = -0.6

    let audio: AudioManager
    let detector = BeatDetector()
    private let pieces: [Piece]
    private var queue: [Piece] = []
    private var loop: Task<Void, Never>?

    private static let bestKey = "downbeatBest"

    init(audio: AudioManager, pieces: [Piece]) {
        self.audio = audio
        self.pieces = pieces
        best = UserDefaults.standard.integer(forKey: Self.bestKey)
        detector.onBeat = { [weak self] beat in self?.swing(beat) }
    }

    var hasPieces: Bool { !pieces.isEmpty }

    // MARK: - 進出

    func appear() { detector.start() }

    func leave() {
        loop?.cancel()
        loop = nil
        detector.stop()
        audio.resetPosition()
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
        stage = .ready
    }

    /// 開始新的一輪：片段洗牌，從原速開始。
    func start() {
        guard hasPieces else { return }
        loop?.cancel()
        score = 0
        perfectStreak = 0
        death = nil
        isNewBest = false
        feedback = nil
        marks = []
        queue = pieces.shuffled()
        loop = Task { [weak self] in await self?.run() }
    }

    /// 模擬器、或不想揮手機時：點畫面或按空白鍵當作一下。
    func tap() { detector.simulateBeat() }

    // MARK: - 一首接一首

    private func run() async {
        var index = 0
        while !Task.isCancelled {
            let piece = queue[index % queue.count]
            let rate = min(1 + 0.06 * Double(index), 1.36)
            let next = DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece), rate: rate)
            self.piece = piece
            self.rate = rate
            level = index + 1
            round = next
            marks = []
            frozenPosition = next.barPosition(atSourceTime: 0)
            stage = .intro

            audio.load(piece)
            audio.playbackRate = Float(rate)
            audio.fadeMusic(to: 1, over: 0)
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }

            // 從音檔開頭播，讓第一拍前的音樂先出來，聽得到速度。
            audio.play(fromSourceTime: 0)
            stage = .playing

            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard stage == .playing, var current = round else { return }
                guard audio.isPlaying, let time = audibleSourceTime() else { break } // 片段播完了
                if let event = current.advance(toSourceTime: time) {
                    round = current
                    handle(event, at: current.barPosition(atSourceTime: time))
                    return
                }
                round = current
                if current.isFinished(atSourceTime: time) { break }
            }
            guard !Task.isCancelled else { return }

            // 撐過這一首：音樂收住，換下一首。
            frozenPosition = position()
            audio.pause(fade: 0.5)
            stage = .intro
            try? await Task.sleep(for: .seconds(0.6))
            index += 1
        }
    }

    // MARK: - 判定

    private func audibleSourceTime() -> Double? {
        guard let beat = audio.currentBeat, let map = piece?.beatMap else { return nil }
        return map.time(atBeat: beat)
    }

    /// 跑道目前在第幾小節（有小數）。
    func position() -> Double {
        guard stage == .playing, let round, let time = audibleSourceTime() else { return frozenPosition }
        let value = round.barPosition(atSourceTime: time)
        frozenPosition = value
        return value
    }

    private func swing(_ beat: ConductorBeat) {
        guard stage == .playing, var current = round, let map = piece?.beatMap,
              let heard = audio.audibleBeat(atHost: beat.time) else { return }
        let time = map.time(atBeat: heard)
        let event = current.swing(atSourceTime: time)
        round = current
        handle(event, at: current.barPosition(atSourceTime: time))
    }

    private func handle(_ event: DownbeatRound.Event, at position: Double) {
        switch event {
        case .ignored:
            return
        case .hit(_, let offset, let perfect):
            score += 1
            perfectStreak = perfect ? perfectStreak + 1 : 0
            marks.append(Mark(position: position, kind: perfect ? .perfect : .good))
            if perfect {
                say(perfectStreak > 1 ? "Perfect ×\(perfectStreak)" : "Perfect")
            } else {
                say(offset < 0 ? "Good · a touch early" : "Good · a touch late")
            }
        case .warmupSlip:
            marks.append(Mark(position: position, kind: .slip))
            say("Warm-up · beat one only")
        case .died(let reason):
            marks.append(Mark(position: position, kind: .fatal))
            die(reason)
        }
        if marks.count > 24 { marks.removeFirst(marks.count - 24) }
    }

    private func say(_ text: String) {
        feedback = text
        feedbackCount += 1
    }

    private func die(_ reason: DownbeatRound.Death) {
        loop?.cancel()
        loop = nil
        frozenPosition = position()
        death = reason
        stage = .over
        audio.pause(fade: 0.35)
        if score > best {
            best = score
            isNewBest = true
            UserDefaults.standard.set(best, forKey: Self.bestKey)
        }
    }
}

extension DownbeatRound.Death {
    /// 出局畫面的大標。
    var headline: String {
        switch self {
        case .wrongBeat(_, let beat): return "That was beat \(beat)"
        case .early: return "Too early"
        case .late: return "Too late"
        case .missed: return "Missed the downbeat"
        }
    }

    /// 出局畫面的小字。
    var detail: String {
        switch self {
        case .wrongBeat(let bar, _): return "Bar \(bar) · only beat one counts"
        case .early(let bar, let seconds): return String(format: "Bar %d · %.2f s before beat one", bar, seconds)
        case .late(let bar, let seconds): return String(format: "Bar %d · %.2f s after beat one", bar, seconds)
        case .missed(let bar): return "Bar \(bar) · the music kept going without you"
        }
    }
}
