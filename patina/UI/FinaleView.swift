import SwiftUI

/// 曲終：光點擴散成一圈銀環，慢慢浮出 Bravo。下面像節目單的細線表格。
struct FinaleView: View {
    let record: PerformanceRecord
    let workTitle: String
    let movementTitle: String
    let performer: String?
    /// 協奏曲的獨奏樂器（例如 "Piano"）；有它和 `record.ensemble` 才顯示「跟獨奏黏得多緊」。
    var soloist: String? = nil
    /// 0…1：這次上了多深的漆。
    var varnish: Double = 0
    /// 上了幾層漆（打得準的拍數）。
    var coats: Int = 0
    var onAgain: () -> Void
    var onChangePiece: () -> Void

    @State private var ringsOpen = false
    @State private var showsBravo = false
    @State private var showsHint = false
    /// 分享用的海報；算好之前是 nil。
    @State private var poster: Image?
    /// 0 → 1：協奏曲圖表從左到右畫出來。
    @State private var chartProgress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollIndicators(.hidden)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.3) : .easeOut(duration: 1.6)) { ringsOpen = true }
            withAnimation(reduceMotion ? .easeIn(duration: 0.3) : .easeOut(duration: 1.2).delay(0.7)) { showsBravo = true }
            withAnimation(.easeIn(duration: 0.8).delay(2.5)) { showsHint = true }
            withAnimation(reduceMotion ? .easeIn(duration: 0.3) : .easeOut(duration: 1.4).delay(1.0)) { chartProgress = 1 }
        }
        .task {
            // 等最後一道光掃完再算，免得那一瞬間卡頓
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, poster == nil else { return }
            poster = MaplePoster(record: record, workTitle: workTitle, movementTitle: movementTitle,
                                 performer: performer, varnish: varnish, coats: coats)
                .rendered()
                .map { Image(decorative: $0, scale: 3) }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack {
                Circle()
                    .strokeBorder(Palette.nickel.opacity(0.55), lineWidth: 1)
                    .frame(width: ringSize, height: ringSize)
                    .scaleEffect(ringsOpen ? 1 : 0.2)
                    .opacity(ringsOpen ? 1 : 0)
                Circle()
                    .strokeBorder(Palette.nickel.opacity(0.18), lineWidth: 1)
                    .frame(width: ringSize + 40, height: ringSize + 40)
                    .scaleEffect(ringsOpen ? 1 : 0.15)
                    .opacity(ringsOpen ? 1 : 0)
                Text("Bravo")
                    .font(.serif(size: ensemble == nil ? 64 : 52, weight: .light).italic())
                    .foregroundStyle(Palette.horsehair)
                    .opacity(showsBravo ? 1 : 0)
                    .offset(y: showsBravo ? 0 : 8)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(height: ringSize + 40)

            VStack(spacing: 6) {
                Text(movementTitle.isEmpty ? workTitle : "\(workTitle) · \(movementTitle)")
                    .font(.pingFang(size: 24, weight: .light, relativeTo: .title2))
                    .tracking(1.4)
                    .foregroundStyle(Palette.horsehair)
                if let performer {
                    Text(performer)
                        .font(.caption)
                        .foregroundStyle(Palette.horsehair.opacity(0.85))
                }
            }
            .multilineTextAlignment(.center)
            .padding(.top, 16)
            .opacity(showsBravo ? 1 : 0)
            .shadow(color: .black.opacity(0.6), radius: 6)

            Text("Tilt to see the flame")
                .smallCapsLabel(size: 10, color: Palette.horsehair)
                .shadow(color: .black.opacity(0.8), radius: 6)
                .padding(.top, 12)
                .opacity(showsHint ? 1 : 0)

            if let ensemble, let soloist {
                EnsembleSummary(report: ensemble, soloist: soloist, progress: chartProgress)
                    .padding(.top, 18)
                    .opacity(showsBravo ? 1 : 0)
            }

            VStack(spacing: 0) {
                statRow("Tempo") {
                    if let bpm = record.averageBPM {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(TempoName.name(forBPM: bpm)).italic()
                            Text("  ♩ = \(Int(bpm.rounded()))").font(.serif(.subheadline)).foregroundColor(Palette.oldIvory)
                        }
                    } else {
                        Text("—")
                    }
                }
                statRow("Avg Offset") {
                    Text(record.averageOffset.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "—")
                }
                statRow("Duration") {
                    Text(durationText).monospacedDigit()
                }
                statRow("Varnish", isLast: true) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(VarnishName.name(for: varnish))
                        Text("  · \(VarnishName.coats(coats))").font(.serif(.subheadline)).foregroundColor(Palette.oldIvory)
                    }
                }
            }
            .padding(.horizontal, 12)
            // 木頭亮起來以後，表格墊一層很淡的黑，字才讀得清楚
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 20)
            .opacity(showsBravo ? 1 : 0)

            Spacer(minLength: 16)

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button(action: onAgain) {
                        Text("Restart").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ViolinVarnishStyle())
                    shareButton
                }
                Button(action: onChangePiece) {
                    Text("Repertoire").font(.callout).tracking(1).frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleStyle(minHeight: 52))
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var shareButton: some View {
        let icon = Label("Share", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
        Group {
            if let poster {
                ShareLink(item: poster, preview: SharePreview("Bravo · \(workTitle)", image: poster)) { icon }
            } else {
                Button {} label: { icon.opacity(0.4) }.disabled(true)
            }
        }
        .buttonStyle(GlassIconStyle())
        .glassSurface(Circle())
    }

    private func statRow<Value: View>(_ title: String, isLast: Bool = false, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.oldIvory)
                Spacer()
                value()
                    .font(.serif(.title3))
                    .foregroundStyle(Palette.horsehair)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            if !isLast { Hairline(color: Palette.horsehair.opacity(0.14)) }
        }
        .accessibilityElement(children: .combine)
    }

    private var ensemble: EnsembleReport? {
        guard soloist != nil, let report = record.ensemble, !report.isEmpty else { return nil }
        return report
    }

    /// 協奏曲多一塊圖表，銀環縮小一點讓整頁放得下。
    private var ringSize: CGFloat { ensemble == nil ? 190 : 130 }

    private var durationText: String {
        let seconds = Int(record.duration.rounded())
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}

// MARK: - 協奏曲：跟獨奏黏得多緊

/// 協奏曲曲終的一塊：黏住獨奏的比例和評等、一張整首的差距曲線、三個好玩的數字。
private struct EnsembleSummary: View {
    let report: EnsembleReport
    let soloist: String
    var progress: Double

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("With the \(soloist)")
                    .smallCapsLabel(size: 10, color: Palette.oldIvory)
                Spacer()
                Text("\(Int((report.togetherShare * 100).rounded()))%")
                    .font(.serif(size: 30, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Palette.goldLight)
            }
            Text(report.grade)
                .font(.serif(.subheadline).italic())
                .foregroundStyle(Palette.horsehair)
                .frame(maxWidth: .infinity, alignment: .leading)

            EnsembleChart(report: report, soloist: soloist, progress: progress)
                .frame(height: 92)
                .accessibilityLabel("\(Int((report.togetherShare * 100).rounded())) percent together with the \(soloist.lowercased())")

            HStack(spacing: 0) {
                fact(title: "Longest Streak", value: "\(report.longestTogetherStreak) bars")
                fact(title: "Biggest Drift", value: driftText, detail: report.biggestDrift.map { "bar \($0.bar)" })
                fact(title: "Habit", value: report.tendencyName)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var driftText: String {
        guard let drift = report.biggestDrift else { return "—" }
        let ms = Int((abs(drift.lead) * 1000).rounded())
        return drift.lead > 0 ? "+\(ms) ms" : "−\(ms) ms"
    }

    private func fact(title: String, value: String, detail: String? = nil) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2)
                .tracking(0.6)
                .foregroundStyle(Palette.oldIvory)
            Text(value)
                .font(.serif(.callout))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
            Text(detail ?? " ")
                .font(.caption2)
                .foregroundStyle(Palette.faint)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 整首的差距曲線：中間那條線是獨奏家，金色帶子是「跟上」的範圍（±80 ms）。
/// 線在帶子裡是漆金，往上跑出去（樂團搶先）是琴漆橘，往下跑出去（樂團落後）是鋼藍。
/// 底下一排小節格：跟上是金、搶先是橘、落後是藍。
private struct EnsembleChart: View {
    let report: EnsembleReport
    let soloist: String
    var progress: Double

    /// 落後的小節：帶灰的鋼藍，和搶先的琴漆橘一冷一暖。
    static let behindBlue = Color(hex: 0x7C98BE)

    /// 縱軸最多畫到差 0.4 秒，再多就貼邊。
    private let range = 0.4

    var body: some View {
        Canvas { context, size in
            let samples = report.samples
            guard samples.count >= 2 else { return }
            let stripHeight: CGFloat = 6
            let plot = CGRect(x: 0, y: 0, width: size.width, height: size.height - stripHeight - 8)
            let midY = plot.midY
            func y(_ lead: Double) -> CGFloat {
                midY - CGFloat(min(max(lead / range, -1), 1)) * plot.height / 2
            }
            let band = CGRect(x: 0, y: y(EnsembleReport.togetherWindow), width: plot.width,
                              height: y(-EnsembleReport.togetherWindow) - y(EnsembleReport.togetherWindow))
            context.fill(Path(band), with: .color(Palette.gold.opacity(0.12)))
            var center = Path()
            center.move(to: CGPoint(x: 0, y: midY))
            center.addLine(to: CGPoint(x: plot.width, y: midY))
            context.stroke(center, with: .color(Palette.horsehair.opacity(0.35)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))

            let shown = Int(Double(samples.count - 1) * progress)
            let step = plot.width / CGFloat(samples.count - 1)
            if shown >= 1 {
                for i in 1...shown {
                    var seg = Path()
                    seg.move(to: CGPoint(x: CGFloat(i - 1) * step, y: y(samples[i - 1].lead)))
                    seg.addLine(to: CGPoint(x: CGFloat(i) * step, y: y(samples[i].lead)))
                    let lead = samples[i].lead
                    let color = abs(lead) <= EnsembleReport.togetherWindow ? Palette.goldLight
                        : lead > 0 ? Palette.varnishOrange : Self.behindBlue
                    context.stroke(seg, with: .color(color),
                                   style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }

            // 小節格
            let bars = report.barResults
            let cell = size.width / CGFloat(max(bars.count, 1))
            let barsShown = Int((Double(bars.count) * progress).rounded(.up))
            for (i, entry) in bars.prefix(barsShown).enumerated() {
                let color: Color
                switch entry.result {
                case .together: color = Palette.goldLight
                case .ahead: color = Palette.varnishOrange
                case .behind: color = Self.behindBlue
                }
                let rect = CGRect(x: CGFloat(i) * cell + 0.5, y: size.height - stripHeight,
                                  width: max(cell - 1, 1), height: stripHeight)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color.opacity(0.85)))
            }

            context.draw(Text("Ahead").font(.caption2).foregroundColor(Palette.faint),
                         at: CGPoint(x: 2, y: plot.minY + 2), anchor: .topLeading)
            context.draw(Text("Behind").font(.caption2).foregroundColor(Palette.faint),
                         at: CGPoint(x: 2, y: plot.maxY - 2), anchor: .bottomLeading)
            context.draw(Text(soloist).font(.caption2).foregroundColor(Palette.oldIvory),
                         at: CGPoint(x: plot.width - 2, y: midY - 2), anchor: .bottomTrailing)
        }
    }
}
