import SwiftUI

/// 開發用測試台：選曲、從任一拍開始播、預約準時進來、收拍／續奏、變速、聽拍點提示音。
/// 之後的手勢偵測完成後，這些按鈕會換成真正的指揮動作。
struct PlayerTestView: View {
    @StateObject private var audio = AudioManager()
    @State private var pieces: [Piece] = []
    @State private var selectedID = ""
    @State private var startBeat = 0
    /// 「預約進來」的真實時刻，用來在畫面上閃一下，對照音樂有沒有同時進來。
    @State private var scheduledEntry: Double?

    var body: some View {
        Form {
            if pieces.isEmpty {
                Section {
                    Text("App 裡還沒有曲目。把音檔和對應的 `<id>.beats.json` 放進 patina 資料夾；或先放一個 test_clip.wav（會用 120 BPM 假拍點）。格式說明見 docs/BEATMAP.md。")
                }
            } else {
                pieceSection
                Section("現在位置") {
                    BeatDisplay(audio: audio, scheduledEntry: scheduledEntry)
                }
                playbackSection
                checkSection
                Section("工具") {
                    NavigationLink("指揮台（起奏）") { ConductView(audio: audio) }
                    NavigationLink("拍點標記工具") { BeatTapperView(audio: audio) }
                    NavigationLink("揮拍測試") { GestureTestView(audio: audio) }
                }
            }
        }
        .navigationTitle("PATINA 測試台")
        .patinaToolSurface()
        .onAppear(perform: loadPiecesIfNeeded)
        .onChange(of: selectedID) { _, id in
            guard let p = pieces.first(where: { $0.id == id }), p.id != audio.piece?.id else { return }
            audio.load(p)
            startBeat = 0
            scheduledEntry = nil
        }
    }

    private var lastBeatIndex: Int { max((audio.beatMap?.count ?? 1) - 1, 0) }

    private var pieceSection: some View {
        Section("曲目") {
            Picker("曲目", selection: $selectedID) {
                ForEach(pieces) { Text($0.title).tag($0.id) }
            }
            if let p = audio.piece {
                Text([p.composer, p.performer, p.performanceDate].compactMap { $0 }.joined(separator: "・"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("\(p.beatMap.count) 個拍點，一小節 \(p.beatMap.beatsPerBar) 拍")
                    .font(.footnote)
                    .foregroundStyle(p.isPlaceholder ? .orange : .secondary)
            }
            if let error = audio.lastError {
                Text(error).foregroundStyle(.red)
            }
        }
    }

    private var playbackSection: some View {
        Section("播放") {
            Stepper(value: $startBeat, in: 0...lastBeatIndex) {
                Text("從第 \(startBeat) 拍開始（\(barLabel(startBeat))）")
            }
            Button("立刻從這一拍播放") {
                scheduledEntry = nil
                audio.play(fromBeat: Double(startBeat))
            }
            Button("預約 2 秒後準時進來") {
                let target = AudioManager.now() + 2
                scheduledEntry = target
                audio.play(fromBeat: Double(startBeat), soundingAt: target)
            }
            HStack {
                Button("收拍（暫停）") { audio.pause() }
                    .disabled(!audio.isPlaying)
                Spacer()
                Button("續奏") { audio.resume() }
                    .disabled(audio.pausedAtBeat == nil)
                Spacer()
                Button("停止", role: .destructive) { audio.stop() }
            }
            .buttonStyle(.borderless)
        }
    }

    private var checkSection: some View {
        Section("速度與檢查") {
            VStack(alignment: .leading) {
                Text("播放速度 \(audio.playbackRate, specifier: "%.2f")x")
                Slider(value: $audio.playbackRate, in: 0.5...1.5)
            }
            Toggle("拍點提示音（嗶聲應該和樂團同時）", isOn: $audio.clicksEnabled)
            VStack(alignment: .leading) {
                Text("延遲補償 \(Int(audio.latencyAdjustment * 1000)) ms")
                Slider(value: $audio.latencyAdjustment, in: -0.15...0.30)
                Text("用藍牙耳機時延遲很大，往右調到畫面閃光和聲音同時。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func barLabel(_ index: Int) -> String {
        guard let map = audio.beatMap else { return "" }
        let (bar, beat) = map.barAndBeat(ofBeat: index)
        return bar == 0 ? "弱起第 \(beat) 拍" : "第 \(bar) 小節第 \(beat) 拍"
    }

    private func loadPiecesIfNeeded() {
        guard pieces.isEmpty else {
            // 從拍點標記工具回來：那邊可能換過片段。
            if let id = audio.piece?.id { selectedID = id }
            return
        }
        pieces = PieceLibrary.loadAll()
        if let first = pieces.first {
            selectedID = first.id
            audio.load(first)
        }
    }
}

/// 大字顯示現在播到第幾小節第幾拍，並讓每一拍閃一下。
struct BeatDisplay: View {
    @ObservedObject var audio: AudioManager
    var scheduledEntry: Double?

    var body: some View {
        TimelineView(.animation) { _ in
            let now = AudioManager.now()
            VStack(spacing: 10) {
                if let entry = scheduledEntry, now < entry {
                    Text("\(entry - now, specifier: "%.1f") 秒後進來")
                        .font(.title.monospacedDigit())
                } else if let map = audio.beatMap, let beat = audio.currentBeat {
                    let index = Int(beat.rounded(.down))
                    let (bar, beatInBar) = map.barAndBeat(ofBeat: index)
                    let pulse = 1 - (beat - beat.rounded(.down)) // 拍點上最亮，之後漸暗
                    Text(bar == 0 ? "弱起　第 \(beatInBar) 拍" : "第 \(bar) 小節　第 \(beatInBar) 拍")
                        .font(.title.monospacedDigit())
                    HStack(spacing: 12) {
                        ForEach(1...max(map.beatsPerBar, 1), id: \.self) { n in
                            Circle()
                                .fill(n == beatInBar ? Color.accentColor : Color.secondary.opacity(0.25))
                                .opacity(n == beatInBar ? 0.35 + 0.65 * pulse : 1)
                                .frame(width: n == 1 ? 26 : 18, height: n == 1 ? 26 : 18)
                        }
                    }
                    if let recorded = audio.recordedBPM {
                        Text("錄音原速 \(Int(recorded)) BPM・現在 \(Int(recorded * Double(audio.playbackRate))) BPM")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let paused = audio.pausedAtBeat {
                    Text("收拍：停在第 \(paused, specifier: "%.1f") 拍").font(.title3)
                } else {
                    Text("未播放").font(.title3).foregroundStyle(.secondary)
                }

                // 預約的時刻到了就閃一下：閃光和樂團第一個音應該同時出現。
                if let entry = scheduledEntry, now >= entry, now - entry < 0.15 {
                    Circle().fill(Color.orange).frame(width: 60, height: 60)
                } else {
                    Color.clear.frame(width: 60, height: 60)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }
}
