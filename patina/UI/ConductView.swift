import SwiftUI

/// 指揮台：打空拍起奏、看樂團進來、收拍、續奏。
/// 目前是功能版，之後再依故事主軸做正式的視覺設計。
struct ConductView: View {
    @ObservedObject var audio: AudioManager
    @StateObject private var conductor: Conductor
    @State private var isTouching = false
    @FocusState private var focused: Bool

    private let gold = Color(red: 0.93, green: 0.79, blue: 0.48)

    init(audio: AudioManager) {
        self.audio = audio
        _conductor = StateObject(wrappedValue: Conductor(audio: audio))
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.03), Color(red: 0.07, green: 0.06, blue: 0.10)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isTouching else { return }
                            isTouching = true
                            conductor.tap()
                        }
                        .onEnded { _ in isTouching = false }
                )

            VStack(spacing: 28) {
                header
                Spacer()
                TimelineView(.animation) { _ in
                    stage(now: AudioManager.now())
                }
                .allowsHitTesting(false)
                Spacer()
                controls
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
        .navigationTitle("")
        .toolbar { settingsMenu }
        .focusable()
        .focused($focused)
        .onKeyPress(.space, phases: .down) { _ in
            conductor.tap()
            return .handled
        }
        .onAppear {
            conductor.start()
            focused = true
        }
        .onDisappear { conductor.stop() }
        // 開發版沒有曲終畫面：播完直接回到可以重新起奏的狀態
        .onChange(of: conductor.finale) { _, record in
            if record != nil { conductor.reset() }
        }
    }

    // MARK: - 上方：曲目

    private var header: some View {
        VStack(spacing: 6) {
            Text(audio.piece?.title ?? "尚未選曲")
                .font(.system(.title3, design: .serif))
                .multilineTextAlignment(.center)
            Text([audio.piece?.composer, audio.piece?.performer].compactMap { $0 }.joined(separator: "・"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    // MARK: - 中間：狀態與脈動

    @ViewBuilder
    private func stage(now: Double) -> some View {
        let entry: Double? = { if case .scheduled(let e) = conductor.phase { return e } else { return nil } }()
        let sinceEntry = entry.map { now - $0 }
        // 每一拍亮一下：取目前拍數的小數部分，拍點上最亮
        let beat = (sinceEntry ?? -1) >= 0 ? audio.currentBeat : nil
        let pulse = beat.map { 1 - ($0 - $0.rounded(.down)) } ?? 0
        let flash = sinceEntry.map { $0 >= 0 && $0 < 0.35 ? 1 - $0 / 0.35 : 0 } ?? 0

        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .stroke(gold.opacity(0.25), lineWidth: 1)
                    .frame(width: 220, height: 220)
                Circle()
                    .fill(gold.opacity(0.08 + 0.35 * pulse * pulse + 0.5 * flash))
                    .frame(width: 160 + 40 * pulse, height: 160 + 40 * pulse)
                    .blur(radius: 18)
                Circle()
                    .fill(gold.opacity(0.85))
                    .frame(width: 14 + 10 * pulse, height: 14 + 10 * pulse)
            }
            .frame(width: 240, height: 240)
            .sensoryFeedback(.impact(weight: .light), trigger: conductor.detector.beatCount)

            countInDots(entryScheduled: entry != nil)

            Text(message(sinceEntry: sinceEntry, beat: beat))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)

            if sinceEntry ?? -1 >= 0, let bpm = conductor.conductedBPM {
                Text("你的速度 \(Int(bpm.rounded())) BPM・樂團 \(audio.playbackRate, specifier: "%.2f")x")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let offset = conductor.lastOffset, sinceEntry ?? -1 >= 0 {
                Text(offsetText(offset))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(abs(offset) < 0.06 ? gold : .secondary)
            }
        }
    }

    private func countInDots(entryScheduled: Bool) -> some View {
        let total = conductor.countInBeats
        let done: Int = {
            switch conductor.phase {
            case .countingIn(let c): return c
            case .scheduled: return total
            default: return 0
            }
        }()
        return HStack(spacing: 14) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < done ? gold : Color.white.opacity(0.15))
                    .frame(width: 10, height: 10)
            }
            Circle()
                .stroke(gold.opacity(entryScheduled ? 1 : 0.4), lineWidth: 1.5)
                .frame(width: 14, height: 14)
        }
        .opacity(entryScheduled && conductor.lastOffset != nil ? 0 : 1)
    }

    private func message(sinceEntry: Double?, beat: Double?) -> String {
        let n = conductor.countInBeats
        switch conductor.phase {
        case .ready:
            switch n {
            case 0: return "揮下去，樂團就進來"
            case 1: return "先揮一下預備，下一下樂團準時進來"
            default: return "先揮 \(n) 下預備，第 \(n + 1) 下樂團準時進來"
            }
        case .countingIn(let c):
            return "\(c)…"
        case .paused:
            return "已收拍。再給預備拍，就從停下的地方接下去"
        case .soloIntro:
            return "獨奏前奏中，樂團進來前揮兩下預備"
        case .scheduled:
            guard let since = sinceEntry, since >= 0 else { return "下拍！" }
            guard let beat, let map = audio.beatMap else { return "" }
            let (bar, _) = map.barAndBeat(ofBeat: Int(beat.rounded(.down)))
            return bar > 0 ? "第 \(bar) 小節" : ""
        }
    }

    private func offsetText(_ offset: Double) -> String {
        let ms = Int((abs(offset) * 1000).rounded())
        if ms < 20 { return "和樂團同時" }
        return offset > 0 ? "你比樂團晚 \(ms) ms" : "你比樂團早 \(ms) ms"
    }

    // MARK: - 下方：保險按鈕

    private var controls: some View {
        HStack(spacing: 16) {
            Button {
                conductor.cutOff()
            } label: {
                Label("收拍", systemImage: "hand.raised")
                    .frame(maxWidth: .infinity)
            }
            .disabled({ if case .scheduled = conductor.phase { return false } else { return true } }())

            Button {
                conductor.reset()
            } label: {
                Label("從頭", systemImage: "backward.end")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .tint(gold)
        .controlSize(.large)
    }

    private var settingsMenu: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Toggle("跟著我變速", isOn: $conductor.followsTempo)
                Toggle("揮大聲大、揮小聲小", isOn: $conductor.followsDynamics)
                Picker("起奏", selection: $conductor.countInBeats) {
                    Text("揮下去就進來").tag(0)
                    Text("1 下預備（用錄音原速）").tag(1)
                    Text("2 下預備（用你的速度）").tag(2)
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
        }
    }
}
