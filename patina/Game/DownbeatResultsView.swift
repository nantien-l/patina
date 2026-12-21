import SwiftUI

/// 「抓第一拍」整頁結算：像節目單最後一頁。
/// 上面是曲目，中間一圈漆金圍著正確率、一個評等、一句評語，
/// 下面一條小節圖把整首的第 1 拍照順序排開，最後是下一首、再一次、回選曲。
struct DownbeatResultsView: View {
    @ObservedObject var game: DownbeatGame
    let program: Repertoire.Program?
    var onNext: (() -> Void)?
    var onAgain: () -> Void
    var onHome: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 → 1：正確率往上數、圈和小節圖從左到右畫出來。
    @State private var progress: Double = 0

    private var round: DownbeatRound { game.round }
    private var accuracy: Double { round.accuracy ?? 0 }
    private var accent: Color { game.isNewBest ? Palette.goldLight : Palette.gold }

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 16)
            dial
            VStack(spacing: 8) {
                Text(round.grade)
                    .font(.serif(.title2).italic())
                    .foregroundStyle(accent)
                Text(round.verdict)
                    .font(.serif(.body))
                    .foregroundStyle(Palette.oldIvory)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 22)
            Spacer(minLength: 16)
            if !round.barResults.isEmpty {
                DownbeatBarStrip(results: round.barResults, strays: round.strayPositions, progress: progress)
                    .frame(height: 34)
                    .accessibilityLabel("\(round.perfects) perfect, \(round.goods) good, \(round.missed) missed, \(round.strays) stray")
                Text("\(round.perfects) perfect · \(round.goods) good · \(round.missed) missed · \(round.strays) stray")
                    .font(.serif(.footnote))
                    .monospacedDigit()
                    .foregroundStyle(Palette.faint)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 20)
            actions
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(EbonyBackground())
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(.easeOut(duration: 1.1).delay(0.15)) { progress = 1 }
            }
        }
    }

    // MARK: - 曲目

    private var header: some View {
        VStack(spacing: 10) {
            if let work = program?.work {
                WindingStrip(winding: work.winding)
                    .frame(width: 56, height: 4)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
            }
            Text(program?.work.title ?? game.piece.title).sectionTitle(size: 24)
            if let program {
                Text("\(program.movement.numeral) \(program.segment.label ?? program.movement.name)")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 8)
    }

    // MARK: - 正確率

    private var dial: some View {
        ZStack {
            Circle()
                .stroke(Palette.horsehair.opacity(0.08), lineWidth: 6)
            Circle()
                .trim(from: 0, to: accuracy * progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(game.isNewBest ? 0.45 : 0), radius: 10)
            CountingPercent(value: (round.accuracy == nil ? 0 : accuracy) * progress)
                .font(.serif(size: 72, weight: .light))
                .monospacedDigit()
                .foregroundStyle(game.isNewBest ? Palette.goldLight : Palette.horsehair)
        }
        .frame(width: 220, height: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(game.isNewBest ? "New best" : "Accuracy")
        .accessibilityValue(round.accuracy.map { DownbeatFormat.percent($0) } ?? "none")
    }

    // MARK: - 按鈕

    private var actions: some View {
        VStack(spacing: 12) {
            if let onNext {
                Button(action: onNext) {
                    Text("Next Challenge").frame(maxWidth: .infinity)
                }
                .buttonStyle(ViolinVarnishStyle())
            }
            HStack(spacing: 12) {
                Button(action: onAgain) {
                    Text("Again").frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleStyle())
                Button(action: onHome) {
                    Text("Home").frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleStyle())
            }
        }
        .frame(maxWidth: 420)
    }
}

/// 大數字從 0% 數上去。
private struct CountingPercent: View, Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int((value * 100).rounded()))%")
    }
}

/// 小節圖：整首每個算分的第 1 拍一格，從左到右。
/// 完美 = 漆金長條、不錯 = 淡金短條、漏掉 = 暗的空心點；多揮的一下是小節之間一道琴漆橘的細線。
struct DownbeatBarStrip: View {
    let results: [DownbeatRound.BarResult]
    let strays: [Double]
    /// 0 → 1：從左到右畫出來。
    var progress: Double

    var body: some View {
        Canvas { context, size in
            let n = results.count
            guard n > 0 else { return }
            let step = size.width / CGFloat(n)
            let midY = size.height / 2
            let barWidth = max(1.5, min(5, step * 0.55))
            let shown = progress * Double(n)
            func x(_ position: Double) -> CGFloat { (CGFloat(position) + 0.5) * step }

            for (i, result) in results.enumerated() {
                let reveal = min(max(shown - Double(i), 0), 1)
                guard reveal > 0 else { break }
                let px = x(Double(i))
                switch result {
                case .perfect:
                    let h = size.height * 0.8
                    context.fill(Path(roundedRect: CGRect(x: px - barWidth / 2, y: midY - h / 2, width: barWidth, height: h),
                                      cornerRadius: barWidth / 2),
                                 with: .color(Palette.goldLight.opacity(reveal)))
                case .good:
                    let h = size.height * 0.5
                    context.fill(Path(roundedRect: CGRect(x: px - barWidth / 2, y: midY - h / 2, width: barWidth, height: h),
                                      cornerRadius: barWidth / 2),
                                 with: .color(Palette.gold.opacity(0.55 * reveal)))
                case .missed:
                    let d = max(3, min(7, step * 0.6))
                    context.stroke(Path(ellipseIn: CGRect(x: px - d / 2, y: midY - d / 2, width: d, height: d)),
                                   with: .color(Palette.oldIvory.opacity(0.35 * reveal)), lineWidth: 1)
                }
            }
            for position in strays where position + 0.5 <= shown {
                let px = x(position)
                var tick = Path()
                tick.move(to: CGPoint(x: px, y: size.height * 0.1))
                tick.addLine(to: CGPoint(x: px, y: size.height * 0.28))
                context.stroke(tick, with: .color(Palette.varnishOrange), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
    }
}
