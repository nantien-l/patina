import Foundation
import AVFoundation
import Combine

/// 播放器：負責播音檔、變速不變調，並且知道「現在播到第幾拍」。
///
/// 訊號流向：
///   樂團音檔 player ─┐
///                    ├─ bus（混音）─ timePitch（變速不變調）─ reverb（場地殘響）─ 喇叭
///   拍點提示音 click ─┘                                              ↑
///   協奏曲的獨奏 solo ──────────（不變速，−6 dB）──────────── stage ─┘
///   （協奏曲時樂團在 timePitch 之後 +4 dB，stage 之後有限幅器）
///
/// 提示音和音樂一起經過變速器，所以不管打快打慢，提示音都會剛好落在錄音的拍點上，
/// 拿來檢查拍點地圖標得準不準。
///
/// 「時間」有兩種，別搞混：
/// - 錄音時間（source time）：音檔裡的第幾秒，拍點地圖用的就是這個。
/// - 真實時間（host time）：手機時鐘的第幾秒，手勢、排程用的是這個。
/// 速度 1.0 時兩者一樣快；速度 1.2 時，真實時間每過 1 秒，錄音前進 1.2 秒。
final class AudioManager: ObservableObject {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let clickPlayer = AVAudioPlayerNode()
    /// 立即發聲的「嗒」，測試揮拍用；不經過變速器，按下就響。
    private let tickPlayer = AVAudioPlayerNode()
    /// 協奏曲的獨奏：不經過變速器，永遠照錄音原速。
    private let soloPlayer = AVAudioPlayerNode()
    private let bus = AVAudioMixerNode()
    /// 樂團（變速後）和獨奏在這裡會合，再一起進殘響。
    private let stage = AVAudioMixerNode()
    /// 協奏曲時把樂團推大一點：分出來的樂團軌常常被鋼琴蓋住，聽不出自己有沒有跟上。
    private let orchestraGain = AVAudioUnitEQ(numberOfBands: 0)
    /// 推大樂團後，最大聲的地方用限幅器接住，不會破音。
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))

    /// 協奏曲的音量比例（dB）：獨奏調小、樂團調大，指揮時聽得清楚樂團在哪裡。
    static let concertoSoloGain: Float = -6
    static let concertoOrchestraGain: Float = 4
    private let timePitch = AVAudioUnitTimePitch()
    /// 場地殘響（音樂廳、教堂）。
    private let reverb = AVAudioUnitReverb()

    @Published private(set) var piece: Piece?
    /// 目前載入的是協奏曲的兩軌（獨奏照原速、樂團跟指揮），而不是原本的混音。
    @Published private(set) var isConcerto = false
    @Published private(set) var isPlaying = false
    /// 暫停（收拍）時停在第幾拍；續奏會從下一個整數拍接回去。
    @Published private(set) var pausedAtBeat: Double?
    @Published private(set) var lastError: String?
    /// 播放被電話、Siri、鬧鐘等打斷時送出；送出的當下還讀得到 `audibleSourceTime`。
    let interruptions = PassthroughSubject<Void, Never>()

    /// 播放速度（0.5–2.0），1.0 = 錄音原速。變速時音高不變。
    @Published var playbackRate: Float = 1.0 {
        didSet {
            // 換速度前先記下「此刻錄音播到哪」，之後的位置從這裡用新速度往後算。
            if isPlaying {
                let now = Self.now()
                anchorSource += (now - anchorHost) * Double(oldValue)
                anchorHost = now
            }
            timePitch.rate = playbackRate
        }
    }

    /// 是否聽得到拍點提示音（滴答聲）。
    @Published var clicksEnabled = false {
        didSet { clickPlayer.volume = clicksEnabled ? 1 : 0 }
    }

    /// 演出場地，決定殘響。
    @Published var venue: Venue = .concertHall {
        didSet { applyVenue() }
    }

    /// 樂團的音量（0–1），揮拍幅度控制的強弱。只影響音樂，不影響提示音和收拍淡出。
    private(set) var musicVolume: Float = 1

    /// 手動延遲補償（秒）。藍牙耳機延遲很大，可以用這個微調。
    @Published var latencyAdjustment: Double = 0

    private var file: AVAudioFile?
    /// 協奏曲的獨奏音檔。
    private var soloFile: AVAudioFile?
    private var sampleRate: Double = 44_100
    private var playToken = 0
    /// 正在進行的速度滑動；停下、收拍或重新起奏時取消。
    private var glideTask: Task<Void, Never>?
    /// 正在進行的音量漸變。
    private var volumeTask: Task<Void, Never>?
    private var clickSounds: (downbeat: AVAudioPCMBuffer, beat: AVAudioPCMBuffer)?

    // 播放時鐘：在真實時間 anchorHost 那一刻，錄音正被「送出」到 anchorSource 秒。
    private var anchorHost: Double = 0
    private var anchorSource: Double = 0
    // 獨奏的時鐘：真實時間 soloAnchorHost 那一刻送出錄音的 soloAnchorSource 秒，之後永遠是 1 倍速。
    private var soloAnchorHost: Double = 0
    private var soloAnchorSource: Double = 0

    var beatMap: BeatMap? { piece?.beatMap }
    var duration: Double { file.map { Double($0.length) / sampleRate } ?? 0 }

    init() {
        configureAudioSession()
        engine.attach(player)
        engine.attach(clickPlayer)
        engine.attach(soloPlayer)
        engine.attach(stage)
        engine.attach(orchestraGain)
        engine.attach(limiter)
        engine.attach(tickPlayer)
        engine.attach(bus)
        engine.attach(timePitch)
        engine.attach(reverb)
        applyVenue()
        clickPlayer.volume = 0
        clickSounds = Self.makeClickSounds(sampleRate: sampleRate)
        rebuildGraph(sampleRate: sampleRate, fileFormat: nil)
        observeInterruptions()
    }

    // MARK: - 載入曲目

    /// - concerto: 曲目有獨奏、樂團兩軌時，載入兩軌（協奏曲模式）；找不到兩軌就用原本的混音。
    func load(_ newPiece: Piece, concerto: Bool = false) {
        stop()
        pausedAtBeat = nil
        piece = newPiece
        soloFile = nil
        isConcerto = false
        if concerto, let stems = newPiece.concerto,
           let soloURL = PieceLibrary.findResource(named: stems.soloFile),
           let orchestraURL = PieceLibrary.findResource(named: stems.orchestraFile),
           let solo = try? AVAudioFile(forReading: soloURL),
           let orchestra = try? AVAudioFile(forReading: orchestraURL),
           solo.processingFormat.sampleRate == orchestra.processingFormat.sampleRate {
            file = orchestra
            soloFile = solo
            isConcerto = true
            applyConcertoBalance()
            sampleRate = orchestra.processingFormat.sampleRate
            rebuildGraph(sampleRate: sampleRate, fileFormat: orchestra.processingFormat)
            clickSounds = Self.makeClickSounds(sampleRate: sampleRate)
            lastError = nil
            return
        }
        applyConcertoBalance()
        guard let url = newPiece.audioURL else {
            file = nil
            lastError = "找不到音檔 \(newPiece.audioFile)"
            return
        }
        do {
            let f = try AVAudioFile(forReading: url)
            file = f
            sampleRate = f.processingFormat.sampleRate
            rebuildGraph(sampleRate: sampleRate, fileFormat: f.processingFormat)
            clickSounds = Self.makeClickSounds(sampleRate: sampleRate)
            lastError = nil
        } catch {
            file = nil
            lastError = "讀取音檔失敗：\(error.localizedDescription)"
        }
    }

    /// 協奏曲：獨奏小一點、樂團大一點；原本的混音則兩邊都不動。
    private func applyConcertoBalance() {
        soloPlayer.volume = isConcerto ? pow(10, Self.concertoSoloGain / 20) : 1
        orchestraGain.globalGain = isConcerto ? Self.concertoOrchestraGain : 0
        applyLoudness()
    }

    /// 響度正規化：依這段錄音量到的響度推大或壓小（協奏曲兩軌用原本混音的數字，比例不變）。
    /// 加在限幅器的前級增益上，超過 0 dB 的峰值由限幅器壓住。
    private func applyLoudness() {
        let gain = piece.map { Loudness.gain(forFile: $0.audioFile) } ?? 0
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0,
                              AudioUnitParameterValue(gain), 0)
    }

    /// 換掉目前曲目的拍點地圖（拍點標記工具試聽用），音檔不變。
    func replaceBeatMap(_ map: BeatMap) {
        stop()
        piece?.beatMap = map
    }

    // MARK: - 時間換算

    /// 真實時間（秒）。和 AVAudioTime 的 host time 同一個時鐘，手勢偵測也應該用它。
    nonisolated static func now() -> Double {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }

    /// 聲音從「送出」到「真的從喇叭出來」要多久（秒，真實時間）。
    var outputLatency: Double {
        engine.outputNode.presentationLatency + timePitch.auAudioUnit.latency + orchestraGain.auAudioUnit.latency
            + limiter.auAudioUnit.latency + reverb.auAudioUnit.latency
            + latencyAdjustment
    }

    /// 在真實時間 host 那一刻，錄音被送出到第幾秒。
    private func renderedSourceTime(atHost host: Double) -> Double {
        anchorSource + (host - anchorHost) * Double(playbackRate)
    }

    /// 此刻耳朵聽到的是錄音的第幾秒（沒在播放時為 nil）。
    var audibleSourceTime: Double? {
        guard isPlaying else { return nil }
        return renderedSourceTime(atHost: Self.now() - outputLatency)
    }

    /// 協奏曲：此刻耳朵聽到的獨奏是錄音的第幾秒（沒在播放或不是協奏曲時為 nil）。
    var audibleSoloTime: Double? {
        guard isPlaying, isConcerto else { return nil }
        return soloAnchorSource + (Self.now() - outputLatency - soloAnchorHost)
    }

    /// 協奏曲：樂團比獨奏快了幾秒（錄音時間；正數 = 樂團搶先，負數 = 樂團落後）。
    /// 錄音裡兩邊本來就對齊，所以 0 就是和獨奏家完全黏在一起。
    var orchestraLead: Double? {
        guard let solo = audibleSoloTime, let orchestra = audibleSourceTime else { return nil }
        return orchestra - solo
    }

    /// 此刻耳朵聽到的是第幾拍（有小數，例如 4.5 = 第 4 拍和第 5 拍正中間）。
    var currentBeat: Double? {
        guard let t = audibleSourceTime, let map = beatMap else { return nil }
        return map.beat(atTime: t)
    }

    /// 在真實時間 host 那一刻，耳朵聽到的是第幾拍（用來比對指揮和樂團差多少）。
    func audibleBeat(atHost host: Double) -> Double? {
        guard isPlaying, let map = beatMap else { return nil }
        return map.beat(atTime: renderedSourceTime(atHost: host - outputLatency))
    }

    /// 照目前速度，第 beat 拍會在真實時間哪一刻被聽到。之後「預測下一拍」會用到。
    func hostTime(whenBeatSounds beat: Double) -> Double? {
        guard isPlaying, let map = beatMap else { return nil }
        let source = map.time(atBeat: beat)
        return anchorHost + (source - anchorSource) / Double(playbackRate) + outputLatency
    }

    /// 錄音在目前位置原本的速度（BPM）。
    var recordedBPM: Double? {
        guard let map = beatMap else { return nil }
        return map.recordedBPM(atBeat: currentBeat ?? pausedAtBeat ?? 0)
    }

    /// 把速度設成「目前位置聽起來是 bpm」：速度倍率 = 目標 BPM ÷ 錄音原本的 BPM。
    func setTempo(bpm: Double) {
        guard let recorded = recordedBPM, recorded > 0 else { return }
        playbackRate = Float(min(max(bpm / recorded, 0.5), 2.0))
    }

    // MARK: - 滑到新速度

    /// 正在滑向新速度。
    var isGliding: Bool { glideTask != nil }

    /// 用 seconds 秒把播放倍率柔和地滑到 rate。滑到一半又呼叫，就從當下的速度轉向新目標。
    /// 每一小步都經過 `playbackRate`，所以「現在播到哪」在途中也是準的。
    func glide(to rate: Double, over seconds: Double) {
        cancelGlide()
        guard isPlaying, seconds > 0 else {
            playbackRate = Float(rate)
            return
        }
        let glide = RateGlide(from: Double(playbackRate), to: rate, start: Self.now(), duration: seconds)
        glideTask = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(16))
                // 取消後就不能再動速度，也不能清掉接手的新滑動。
                guard !Task.isCancelled, let self else { return }
                let now = Self.now()
                self.playbackRate = Float(glide.rate(at: now))
                if now >= glide.end {
                    self.glideTask = nil
                    return
                }
            }
        }
    }

    private func cancelGlide() {
        glideTask?.cancel()
        glideTask = nil
    }

    // MARK: - 強弱

    /// 用 seconds 秒把音樂音量柔和地變到 volume（以 dB 線性變化，聽起來均勻）。
    /// 變到一半又呼叫，就從當下的音量轉向新目標。seconds 為 0 時立刻設定。
    func fadeMusic(to volume: Double, over seconds: Double) {
        volumeTask?.cancel()
        volumeTask = nil
        let target = Float(min(max(volume, 0.001), 1))
        guard seconds > 0, abs(target - musicVolume) > 0.001 else {
            setMusicVolume(target)
            return
        }
        let from = log10(Double(max(musicVolume, 0.001)))
        let to = log10(Double(target))
        let start = Self.now()
        volumeTask = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self else { return }
                let progress = min((Self.now() - start) / seconds, 1)
                // 頭尾放慢（smoothstep），轉折不會有稜角。
                let eased = progress * progress * (3 - 2 * progress)
                self.setMusicVolume(Float(pow(10, from + (to - from) * eased)))
                if progress >= 1 {
                    self.volumeTask = nil
                    return
                }
            }
        }
    }

    private func setMusicVolume(_ volume: Float) {
        musicVolume = volume
        player.volume = volume
    }

    // MARK: - 播放

    /// 從第 beat 拍開始播。
    /// - soundingAt: 希望這一拍「被聽到」的真實時間（`AudioManager.now()` 的時鐘）。
    ///   nil 代表盡快開始。起奏時傳入預測的下拍時刻，音樂就會剛好在那一刻進來。
    /// - preRoll: 從拍點前多少秒開始播（錄音秒數），避免切掉樂器起音的瞬間。
    ///   省略時自動決定：從第一拍開始且有弱起音（pickupStart）就先播弱起，其他情況 0.04 秒。
    func play(fromBeat beat: Double, soundingAt target: Double? = nil, preRoll: Double? = nil) {
        guard let map = beatMap else { return }
        let time = map.time(atBeat: beat)
        var lead = preRoll ?? 0.04
        if preRoll == nil, beat < 0.5, let pickup = map.pickupStart {
            lead = max(lead, time - pickup)
        }
        play(fromSourceTime: time, soundingAt: target, preRoll: lead)
    }

    /// 從錄音的第 time 秒開始播（拍點標記工具用，因為那時還沒有拍點）。
    func play(fromSourceTime time: Double, soundingAt target: Double? = nil, preRoll: Double = 0) {
        guard let file else { return }
        stopNodes()
        // 引擎沒在跑時對 player 下 play 會丟 NSException 直接閃退（電話、Siri、換耳機後常見）。
        guard ensureEngineRunning() else { return }

        let rate = Double(playbackRate)
        let earliest = Self.now() + 0.03 // 排程至少要留一點點準備時間
        var startTime = max(0, time - preRoll)
        var renderAt = earliest
        if let target {
            // 目標時刻往回推：扣掉喇叭延遲，再扣掉 preRoll 那一小段要播多久。
            renderAt = target - outputLatency - (time - startTime) / rate
            if renderAt < earliest {
                // 來不及了：寧可從錄音稍後的位置切進去，也要讓拍點準時。
                startTime += (earliest - renderAt) * rate
                renderAt = earliest
            }
        }

        let startFrame = AVAudioFramePosition(startTime * sampleRate)
        guard startFrame < file.length else { return }
        let frameCount = AVAudioFrameCount(file.length - startFrame)

        playToken += 1
        let token = playToken
        player.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil,
                               completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.segmentDidFinish(token: token) }
        }
        let segmentStart = Double(startFrame) / sampleRate
        scheduleClicks(fromSourceTime: segmentStart)

        let when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: renderAt))
        player.play(at: when)
        clickPlayer.play(at: when)

        if let soloFile {
            // 獨奏從同一個位置開始，照原速播。樂團多經過變速器，晚一點才出聲，
            // 所以獨奏也晚這麼多送出，兩邊才會同時被聽到。
            let soloAt = renderAt + timePitch.auAudioUnit.latency + orchestraGain.auAudioUnit.latency
            if startFrame < soloFile.length {
                soloPlayer.scheduleSegment(soloFile, startingFrame: startFrame,
                                           frameCount: AVAudioFrameCount(soloFile.length - startFrame),
                                           at: nil, completionHandler: nil)
                soloPlayer.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: soloAt)))
            }
            soloAnchorHost = renderAt
            soloAnchorSource = segmentStart
        }

        anchorHost = renderAt
        anchorSource = segmentStart
        pausedAtBeat = nil
        isPlaying = true
    }

    /// 收拍：記下停在第幾拍，然後停止。
    /// fade > 0 時先用這麼多秒淡出再停，聽起來像樂團收住，而不是被剪斷。
    func pause(fade: Double = 0) {
        guard isPlaying else { return }
        cancelGlide()
        guard fade > 0 else {
            let beat = currentBeat
            stop()
            pausedAtBeat = beat
            return
        }
        // 先記下淡出結束時會停在第幾拍，淡出途中如果又起奏，就能正確接回去。
        if let t = audibleSourceTime, let map = beatMap {
            pausedAtBeat = map.beat(atTime: t + fade * Double(playbackRate))
        }
        let token = playToken
        let mixer = engine.mainMixerNode
        Task { @MainActor in
            let steps = 12
            for i in 1...steps {
                try? await Task.sleep(for: .seconds(fade / Double(steps)))
                guard token == self.playToken else { mixer.outputVolume = 1; return } // 中途被重新播放
                mixer.outputVolume = Float(1 - Double(i) / Double(steps))
            }
            self.stop()
            mixer.outputVolume = 1
        }
    }

    /// 續奏：從停下位置的下一拍接回去。
    func resume(soundingAt target: Double? = nil) {
        guard let paused = pausedAtBeat else { return }
        play(fromBeat: (paused - 0.05).rounded(.up), soundingAt: target)
    }

    func stop() {
        stopNodes()
        isPlaying = false
    }

    /// 停止並忘掉停在哪裡，下次從頭（或指定的拍）開始。
    func resetPosition() {
        stop()
        pausedAtBeat = nil
    }

    private func stopNodes() {
        cancelGlide()
        playToken += 1 // 讓被中斷的那段的「播完了」通知失效
        player.stop()
        clickPlayer.stop()
        soloPlayer.stop()
    }

    private func segmentDidFinish(token: Int) {
        guard token == playToken else { return }
        // 引擎被系統停掉時也會收到「播完了」，而且可能比中斷通知早到；離結尾還遠就是被打斷。
        if let heard = audibleSourceTime, heard < duration - 1 { interruptions.send() }
        stop()
    }

    // MARK: - 拍點提示音

    /// 馬上發出一聲「嗒」（揮拍測試時確認有偵測到）。
    func playTick() {
        guard let sound = clickSounds?.downbeat else { return }
        guard ensureEngineRunning() else { return }
        tickPlayer.scheduleBuffer(sound, at: nil, options: .interrupts, completionHandler: nil)
        if !tickPlayer.isPlaying { tickPlayer.play() }
    }

    private func scheduleClicks(fromSourceTime start: Double) {
        guard let map = beatMap, let sounds = clickSounds else { return }
        for (index, t) in map.beats.enumerated() where t >= start {
            let frame = AVAudioFramePosition((t - start) * sampleRate)
            let sound = map.isDownbeat(index) ? sounds.downbeat : sounds.beat
            clickPlayer.scheduleBuffer(sound, at: AVAudioTime(sampleTime: frame, atRate: sampleRate),
                                       options: [], completionHandler: nil)
        }
    }

    /// 做兩種短促的「嗶」：小節第一拍高一點。
    private static func makeClickSounds(sampleRate: Double) -> (downbeat: AVAudioPCMBuffer, beat: AVAudioPCMBuffer)? {
        func click(_ frequency: Double) -> AVAudioPCMBuffer? {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
            let length = AVAudioFrameCount(sampleRate * 0.04)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
                  let samples = buffer.floatChannelData?[0] else { return nil }
            buffer.frameLength = length
            for i in 0..<Int(length) {
                let t = Double(i) / sampleRate
                samples[i] = Float(sin(2 * .pi * frequency * t) * exp(-t * 90) * 0.7)
            }
            return buffer
        }
        guard let high = click(1760), let low = click(1175) else { return nil }
        return (downbeat: high, beat: low)
    }

    // MARK: - 音訊引擎

    /// 音訊輸出暫時無效（音訊工作階段被中斷或停用）時，先不接線，等下次播放再接。
    private var pendingGraph: (sampleRate: Double, fileFormat: AVAudioFormat?)?

    /// 輸出端有沒有合法的格式。沒有時 connect 會丟 NSException 閃退。
    private var outputIsValid: Bool {
        let f = engine.outputNode.outputFormat(forBus: 0)
        return f.sampleRate > 0 && f.channelCount > 0
    }

    /// 播放前確保引擎在跑；做不到就回 false，不要碰 player。
    private func ensureEngineRunning() -> Bool {
        if let pending = pendingGraph {
            rebuildGraph(sampleRate: pending.sampleRate, fileFormat: pending.fileFormat)
        }
        if !engine.isRunning {
            configureAudioSession()
            startEngine()
        }
        if !engine.isRunning {
            lastError = lastError ?? "音訊引擎沒有啟動，請再試一次"
            return false
        }
        return true
    }

    private func rebuildGraph(sampleRate: Double, fileFormat: AVAudioFormat?) {
        if engine.isRunning { engine.stop() }
        if !outputIsValid { configureAudioSession() }
        guard outputIsValid else {
            pendingGraph = (sampleRate, fileFormat)
            lastError = "音訊輸出暫時無法使用"
            return
        }
        pendingGraph = nil
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        engine.connect(player, to: bus, fromBus: 0, toBus: 0, format: fileFormat ?? stereo)
        engine.connect(clickPlayer, to: bus, fromBus: 0, toBus: 1, format: mono)
        engine.connect(bus, to: timePitch, format: stereo)
        engine.connect(timePitch, to: orchestraGain, format: stereo)
        engine.connect(orchestraGain, to: stage, fromBus: 0, toBus: 0, format: stereo)
        engine.connect(soloPlayer, to: stage, fromBus: 0, toBus: 1, format: soloFile?.processingFormat ?? stereo)
        // 殘響之後才進限幅器：響度正規化的增益加在限幅器上，殘響尾巴也一起接住。
        engine.connect(stage, to: reverb, format: stereo)
        engine.connect(reverb, to: limiter, format: stereo)
        engine.connect(limiter, to: engine.mainMixerNode, fromBus: 0, toBus: 0, format: stereo)
        engine.connect(tickPlayer, to: engine.mainMixerNode, fromBus: 0, toBus: 1, format: mono)
        timePitch.rate = playbackRate
        startEngine()
    }

    private func applyVenue() {
        reverb.loadFactoryPreset(venue.reverbPreset)
        reverb.wetDryMix = venue.wetDryMix
    }

    private func startEngine() {
        engine.prepare()
        do {
            try engine.start()
        } catch {
            lastError = "音訊引擎啟動失敗：\(error.localizedDescription)"
        }
    }

    private func observeInterruptions() {
        #if os(iOS) || os(tvOS) || os(visionOS)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.interruptions.send()
                // 有人接手暫停了：引擎也停乾淨，續播時才會重新啟用音訊工作階段。
                if !self.isPlaying { self.engine.stop() }
            }
        }
        #endif
    }

    private func configureAudioSession() {
        #if os(iOS) || os(tvOS) || os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        // 緩衝區小一點，延遲就小一點（揮下去到聲音出來的時間差）。
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        #endif
    }
}
