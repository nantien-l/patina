import SwiftUI

/// 錄製中的全螢幕：中央一圈銀環，整個上半部都能點拍，底下是進度條。
/// 沒有捲動區，所以連點時不會被當成滑動。
struct StudioRecordingView: View {
    /// 某一刻要畫的狀態，每一幀重算。
    struct Snapshot {
        /// 還有幾秒開始記拍；已經開始是 nil。
        var secondsLeft: Double?
        var elapsed: Double
        var now: Double
    }

    let title: String
    let duration: Double
    let speed: String
    /// 從第幾拍重錄；整首錄製時是 nil。
    let retakeBeat: Int?
    let beatCount: Int
    let beatsPerBar: Int
    /// 最後一拍是小節裡的第幾拍（0 起算）；還沒有拍時是 nil。
    let beatInBar: Int?
    let position: String
    let lastTap: Double
    let canUndo: Bool
    let isPaused: Bool
    /// 繼續播放失敗時的說明。
    let resumeError: String?
    let snapshot: () -> Snapshot
    let onTap: () -> Void
    let onUndo: () -> Void
    /// 暫停或繼續。
    let onPause: () -> Void
    let onFinish: () -> Void
    /// 進度條和選取拍點的操作，由編輯器提供。
    let timeline: AnyView

    @State private var isTouching = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            stage
            timeline
                .padding(.horizontal, 20)
            // 不用 GlassGroup：群組裡的玻璃不吃 opacity，停用時看不出來。
            HStack(spacing: 12) {
                Button(action: onUndo) {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(GlassCircleStyle(diameter: 56))
                .disabled(!canUndo)
                .opacity(canUndo ? 1 : 0.45)
                .accessibilityLabel("Undo last beat")

                Button(action: onPause) {
                    Label(isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleStyle(minHeight: 56))
                .accessibilityLabel(isPaused ? "Resume recording" : "Pause recording")

                Button(action: onFinish) {
                    Text("Finish").frame(maxWidth: .infinity)
                }
                .buttonStyle(ViolinVarnishStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space, phases: .down) { _ in
            onTap()
            return .handled
        }
        .onAppear { focused = true }
        .sensoryFeedback(trigger: beatCount) { old, new in
            new > old ? .impact(weight: .medium) : nil
        }
    }

    // MARK: - 點拍區

    private var stage: some View {
        GeometryReader { geo in
            let ring = max(150, min(geo.size.width - 90, geo.size.height - 210, 300))
            TimelineView(.animation(paused: isPaused)) { _ in
                let state = snapshot()
                VStack(spacing: 0) {
                    header(state)
                    Spacer(minLength: 12)
                    dial(state, ring: ring)
                        .frame(width: ring, height: ring)
                    Spacer(minLength: 12)
                    Text(hint(state))
                        .font(.footnote)
                        .tracking(0.8)
                        .foregroundStyle(Palette.horsehair)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 18)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isTouching else { return }
                    isTouching = true
                    onTap()
                }
                .onEnded { _ in isTouching = false }
        )
        .accessibilityElement()
        .accessibilityLabel("Tap pad")
        .accessibilityValue("\(beatCount) \(beatCount == 1 ? "beat" : "beats")")
        .accessibilityHint("Tap on every beat.")
        .accessibilityAddTraits([.isButton, .allowsDirectInteraction])
        .accessibilityAction { onTap() }
    }

    private func header(_ state: Snapshot) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                let live = !isPaused && state.secondsLeft == nil
                Circle()
                    .fill(live ? Palette.saffron : Palette.nickel.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(isPaused ? "Paused" : live ? "Recording" : "Get ready")
                    .smallCapsLabel(size: 10, color: live ? Palette.saffron : Palette.oldIvory)
            }
            Text(title)
                .font(.pingFang(size: 20, weight: .light, relativeTo: .headline))
                .tracking(1.2)
                .foregroundStyle(Palette.horsehair)
                .lineLimit(1)
            Text("\(ClipInfo.clock(state.elapsed)) / \(ClipInfo.clock(duration)) · \(speed)")
                .font(.serif(.subheadline))
                .monospacedDigit()
                .foregroundStyle(Palette.oldIvory)
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
    }

    private func hint(_ state: Snapshot) -> String {
        if isPaused {
            return resumeError ?? (beatCount == 0 ? "Resume when you are ready" : "Resume to go on after beat \(beatCount)")
        }
        if state.secondsLeft != nil, beatCount > 0, beatCount >= (retakeBeat ?? 1) {
            return "Start tapping after beat \(beatCount)"
        }
        if let retakeBeat, state.secondsLeft != nil { return "Start tapping at beat \(retakeBeat)" }
        if state.secondsLeft != nil { return "The music starts after the count" }
        return beatsPerBar == 1 ? "Tap anywhere on the first beat of each bar" : "Tap anywhere on every beat"
    }

    // MARK: - 銀環

    private func dial(_ state: Snapshot, ring: CGFloat) -> some View {
        let age = state.now - lastTap
        let pulse = age >= 0 && age < 0.6 ? 1 - age / 0.6 : 0

        return ZStack {
            // 按下的那一刻：從中心亮起，一圈漣漪往外擴。
            Circle()
                .fill(RadialGradient(colors: [Palette.saffron.opacity(0.10 + 0.32 * pulse), Palette.saffron.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: ring * 0.5))
            if !reduceMotion {
                Circle()
                    .strokeBorder(Palette.goldLight.opacity(0.7 * pulse), lineWidth: 1.5)
                    .scaleEffect(1 + 0.16 * (1 - pulse))
            }
            Circle().strokeBorder(Palette.nickel.opacity(0.55), lineWidth: 1)
            Circle().strokeBorder(Palette.nickel.opacity(0.18), lineWidth: 1).padding(14)

            if let left = state.secondsLeft {
                Circle()
                    .trim(from: 0, to: max(0, min(1, 1 - left / 3)))
                    .stroke(Palette.goldLight, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1)
            } else if beatsPerBar > 1 {
                beatDots(ring: ring, pulse: pulse)
            }

            VStack(spacing: 4) {
                if let left = state.secondsLeft {
                    Text("\(max(1, Int(left.rounded(.up))))")
                        .font(.serif(size: ring * 0.38, weight: .light).italic())
                        .foregroundStyle(Palette.horsehair)
                } else if beatCount == 0 {
                    Text(isPaused ? "Paused" : "Tap")
                        .font(.serif(size: ring * 0.26, weight: .light).italic())
                        .foregroundStyle(Palette.horsehair)
                } else {
                    Text("\(beatCount)")
                        .font(.serif(size: ring * 0.34, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(Palette.horsehair)
                    Text(position)
                        .font(.serif(.subheadline).italic())
                        .monospacedDigit()
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .padding(.horizontal, ring * 0.16)
            .opacity(isPaused ? 0.5 : 1)
        }
    }

    /// 一小節的拍子排成一圈，正上方是第一拍。
    private func beatDots(ring: CGFloat, pulse: Double) -> some View {
        ForEach(0..<beatsPerBar, id: \.self) { index in
            let lit = beatInBar == index
            let size: CGFloat = (index == 0 ? 11 : 8) + (lit && !reduceMotion ? 5 * pulse : 0)
            Circle()
                .fill(lit ? Palette.saffron : index == 0 ? Palette.goldDeep : Palette.ebony)
                .overlay(Circle().strokeBorder(lit ? Palette.goldLight : Palette.nickel.opacity(0.6), lineWidth: 1))
                .frame(width: size, height: size)
                .offset(y: -ring / 2 + 0.5)
                .rotationEffect(.degrees(360 * Double(index) / Double(beatsPerBar)))
        }
    }
}
