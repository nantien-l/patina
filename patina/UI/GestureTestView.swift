import SwiftUI

/// 揮拍測試：看手機偵測到的加速度波形和拍點，調整靈敏度。
/// 真機上直接揮手機；模擬器沒有感測器，點畫面或按空白鍵當作一拍。
struct GestureTestView: View {
    @ObservedObject var audio: AudioManager
    @StateObject private var detector = BeatDetector()
    @State private var tickOnBeat = true
    @State private var isTouching = false
    @FocusState private var padFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            MotionWaveform(detector: detector)
                .frame(height: 150)

            if detector.isMotionAvailable {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    Text(sampleStatus)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            beatCounter

            Text(detector.isMotionAvailable
                 ? "像指揮一樣往下揮，打到底的瞬間就是一拍"
                 : "模擬器沒有動作感測器：點下面的區塊或按空白鍵當作一拍")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            tapPad

            settings
        }
        .padding()
        .navigationTitle("揮拍測試")
        .patinaToolSurface()
        .sensoryFeedback(.impact(weight: .medium), trigger: detector.beatCount)
        .onAppear {
            detector.onBeat = { _ in
                if tickOnBeat { audio.playTick() }
            }
            detector.start()
            padFocused = true
        }
        .onDisappear { detector.stop() }
    }

    // 取樣間隔看感測器時間戳，資料年齡另含主執行緒等待時間。
    private var sampleStatus: String {
        let samples = detector.recentSignal
        guard let first = samples.first, let last = samples.last, last.time > first.time else {
            return "等待動作資料…"
        }
        let hz = Double(samples.count - 1) / (last.time - first.time)
        let gap = zip(samples.dropFirst(), samples).map { $0.time - $1.time }.max() ?? 0
        let age = max(0, AudioManager.now() - last.time)
        return String(format: "%.0f Hz · 最大間隔 %.0f ms · 最新資料距今 %.0f ms",
                      hz, gap * 1000, age * 1000)
    }

    private var beatCounter: some View {
        TimelineView(.animation) { _ in
            let since = detector.lastBeat.map { AudioManager.now() - $0.time } ?? 10
            let pulse = max(0, 1 - since / 0.3)
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                VStack {
                    Text("\(detector.beatCount)")
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                        .scaleEffect(1 + 0.12 * pulse)
                    Text("拍").font(.caption).foregroundStyle(.secondary)
                }
                VStack {
                    Text(detector.recentBPM.map { "\(Int($0.rounded()))" } ?? "—")
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                    Text("BPM").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var tapPad: some View {
        RoundedRectangle(cornerRadius: 24)
            .fill(Color.accentColor.opacity(0.1))
            .overlay {
                Image(systemName: "hand.tap")
                    .font(.largeTitle)
                    .foregroundStyle(Color.accentColor.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isTouching else { return }
                        isTouching = true
                        detector.simulateBeat()
                    }
                    .onEnded { _ in isTouching = false }
            )
            .focusable()
            .focused($padFocused)
            .onKeyPress(.space, phases: .down) { _ in
                detector.simulateBeat()
                return .handled
            }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("偵測到時「嗒」一聲", isOn: $tickOnBeat)
            HStack {
                Text("靈敏度門檻 \(detector.threshold, specifier: "%.2f") g")
                    .frame(width: 150, alignment: .leading)
                Slider(value: $detector.threshold, in: 0.08...0.6)
            }
            HStack {
                Text("最短拍距 \(Int(detector.minimumInterval * 1000)) ms")
                    .frame(width: 150, alignment: .leading)
                Slider(value: $detector.minimumInterval, in: 0.2...0.6)
            }
        }
        .font(.footnote)
    }
}

/// 最近 2 秒的垂直加速度波形：往上為正，虛線是門檻，直線是偵測到的拍點。
struct MotionWaveform: View {
    @ObservedObject var detector: BeatDetector

    var body: some View {
        TimelineView(.animation) { _ in
            Canvas { context, size in
                let now = AudioManager.now()
                let window = 2.0
                let range = 1.5 // 上下各 1.5 g
                func x(_ t: Double) -> CGFloat { CGFloat(1 - (now - t) / window) * size.width }
                func y(_ v: Double) -> CGFloat { size.height / 2 - CGFloat(v / range) * size.height / 2 }

                // 中線與門檻
                var mid = Path()
                mid.move(to: CGPoint(x: 0, y: y(0)))
                mid.addLine(to: CGPoint(x: size.width, y: y(0)))
                context.stroke(mid, with: .color(.secondary.opacity(0.25)), lineWidth: 1)
                var limit = Path()
                limit.move(to: CGPoint(x: 0, y: y(detector.threshold)))
                limit.addLine(to: CGPoint(x: size.width, y: y(detector.threshold)))
                context.stroke(limit, with: .color(.orange.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // 拍點
                for t in detector.beatTimes where now - t < window {
                    var line = Path()
                    line.move(to: CGPoint(x: x(t), y: 0))
                    line.addLine(to: CGPoint(x: x(t), y: size.height))
                    context.stroke(line, with: .color(.accentColor.opacity(0.8)), lineWidth: 2)
                }

                // 波形
                var wave = Path()
                for (i, sample) in detector.recentSignal.enumerated() where now - sample.time < window {
                    let point = CGPoint(x: x(sample.time), y: y(max(-range, min(range, sample.value))))
                    if i == 0 || wave.isEmpty { wave.move(to: point) } else { wave.addLine(to: point) }
                }
                context.stroke(wave, with: .color(.primary.opacity(0.8)), lineWidth: 1.5)
            }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
