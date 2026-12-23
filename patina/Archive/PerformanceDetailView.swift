import SwiftUI
import SwiftData
import Charts
import AVKit
import Photos

/// 一次演出：最上面是 REC 錄下的影片（可存到照片、分享），接著幾行白話的成績。
/// 速度曲線、每一拍的誤差、手的動作這些圖收在「Details」裡，三張共用同一條時間軸。
struct PerformanceDetailView: View {
    let entry: PerformanceEntry

    @State private var log: PerformanceLog?
    @State private var selectedTime: Double?
    @State private var player: AVPlayer?
    @State private var showsDetails = false
    @State private var photosMessage: String?
    @Query private var history: [PerformanceEntry]

    init(entry: PerformanceEntry) {
        self.entry = entry
        let pieceID = entry.pieceID
        _history = Query(filter: #Predicate<PerformanceEntry> { $0.pieceID == pieceID },
                         sort: \PerformanceEntry.date)
    }

    private var program: Repertoire.Program? { entry.program }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                videoSection
                if let log {
                    plainSummary(log)
                    details(log)
                } else {
                    Text("This performance could not be read.")
                        .font(.footnote)
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(EbonyBackground())
        .navigationTitle("")
        .task {
            log = entry.log
            if player == nil, let url = entry.videoURL { player = AVPlayer(url: url) }
        }
        .onDisappear { player?.pause() }
    }

    // MARK: - 上方

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let program {
                WindingStrip(winding: program.work.winding).frame(height: 4).frame(maxWidth: 120)
                Text("\(program.work.composer) · \(program.movement.numeral) \(program.movement.tempo)")
                    .smallCapsLabel(size: 10)
            } else if !entry.displayComposer.isEmpty {
                Text(entry.displayComposer).smallCapsLabel(size: 10)
            }
            Text(entry.displayTitle)
                .sectionTitle(size: 26)
            HStack(alignment: .firstTextBaseline) {
                Text(entry.date, format: .dateTime.year().month(.wide).day().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(Palette.oldIvory)
                if let venue = Venue(rawValue: entry.venue) {
                    Text("· \(venue.name)").font(.footnote).foregroundStyle(Palette.oldIvory)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(entry.score.map(String.init) ?? "—")
                        .font(.serif(size: 54, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(Palette.goldLight)
                    Text(ArchiveFormat.grade(entry.score))
                        .font(.serif(.title3).italic())
                        .foregroundStyle(Palette.horsehair)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: - 影片

    @ViewBuilder
    private var videoSection: some View {
        if let player, let url = entry.videoURL {
            VStack(spacing: 12) {
                FullScreenCapablePlayer(player: player)
                    .aspectRatio(9 / 19.5, contentMode: .fit)
                    .frame(maxHeight: 560)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .frame(maxWidth: .infinity)
                HStack(spacing: 12) {
                    Button { saveToPhotos(url) } label: {
                        Label("Save to Photos", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ViolinVarnishStyle())
                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                    }
                    .buttonStyle(GlassIconStyle())
                    .glassSurface(Circle())
                }
                if let photosMessage {
                    Text(photosMessage)
                        .font(.footnote)
                        .foregroundStyle(Palette.oldIvory)
                        .transition(.opacity)
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "video.slash")
                    .foregroundStyle(Palette.oldIvory)
                Text(entry.videoFileName == nil
                     ? "No video for this one. Turn on REC at the top right of the podium before you conduct, and the whole performance is filmed with sound."
                     : "The video is still being saved. Come back in a moment.")
                    .font(.footnote)
                    .foregroundStyle(Palette.oldIvory)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lacquerCard()
        }
    }

    private func saveToPhotos(_ url: URL) {
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                photosMessage = "Patina isn't allowed to add to Photos. You can turn it on in Settings."
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                withAnimation { photosMessage = "Saved to Photos." }
            } catch {
                withAnimation { photosMessage = "Couldn't save: \(error.localizedDescription)" }
            }
        }
    }

    // MARK: - 白話成績

    private func plainSummary(_ log: PerformanceLog) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            summaryLine("metronome", "Your tempo",
                        log.averageBPM.map { "\(TempoName.name(forBPM: $0)), about \(Int($0.rounded())) beats a minute" }
                            ?? "Not measured")
            Hairline(color: Palette.hairline)
            summaryLine("scope", "With the orchestra",
                        log.onBeatRatio.map { "\(Int(($0 * 100).rounded()))% of your beats landed right with them" }
                            ?? "Not measured")
            Hairline(color: Palette.hairline)
            summaryLine("arrow.left.arrow.right", "Your habit", habitText(log.bias))
            Hairline(color: Palette.hairline)
            summaryLine("waveform.path", "Steadiness", steadinessText(log.steadiness))
            Hairline(color: Palette.hairline)
            summaryLine("clock", "Length", "\(ArchiveFormat.duration(log.duration)), \(log.beats.count) beats")
        }
        .lacquerCard()
    }

    private func summaryLine(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.callout)
                .foregroundStyle(Palette.gold)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).smallCapsLabel(size: 9)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(Palette.horsehair)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func habitText(_ bias: Double?) -> String {
        guard let bias else { return "Not measured" }
        let ms = Int(abs(bias * 1000).rounded())
        if abs(bias) < 0.015 { return "Right in the middle, neither rushing nor dragging" }
        return bias > 0 ? "A little behind the orchestra (about \(ms) ms)" : "A little ahead of the orchestra (about \(ms) ms)"
    }

    private func steadinessText(_ steadiness: Double?) -> String {
        switch steadiness ?? -1 {
        case 0.85...: return "Very steady"
        case 0.6..<0.85: return "Mostly steady"
        case 0..<0.6: return "Your beat wandered quite a bit"
        default: return "Not measured"
        }
    }

    // MARK: - 詳細數據（收起來）

    private func details(_ log: PerformanceLog) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { showsDetails.toggle() }
            } label: {
                HStack {
                    Text("Details").smallCapsLabel(size: 10, color: Palette.gold)
                    Text("charts for the curious")
                        .font(.caption)
                        .foregroundStyle(Palette.faint)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(showsDetails ? 180 : 0))
                        .foregroundStyle(Palette.oldIvory)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsDetails {
                VStack(alignment: .leading, spacing: 28) {
                    stats(log)
                    scrubReadout(log)
                    tempoChart(log)
                    offsetChart(log)
                    if !log.motion.isEmpty { motionChart(log) }
                    if history.count >= 2 { historyChart }
                }
                .transition(.opacity)
            }
        }
    }

    private func stats(_ log: PerformanceLog) -> some View {
        let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 0) {
            stat("Tempo", log.averageBPM.map { "♩ \(Int($0.rounded()))" } ?? "—",
                 log.averageBPM.map { TempoName.name(forBPM: $0) })
            stat("Avg Offset", log.averageOffset.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "—", nil)
            stat("On the Beat", log.onBeatRatio.map { "\(Int(($0 * 100).rounded()))%" } ?? "—", "within ±60 ms")
            stat("Steadiness", log.steadiness.map { "\(Int(($0 * 100).rounded()))%" } ?? "—", nil)
            stat("Tendency", biasText(log.bias), log.bias.map { "\(Int(abs($0 * 1000).rounded())) ms" })
            stat("Duration", ArchiveFormat.duration(log.duration), "\(log.beats.count) beats")
        }
        .padding(.vertical, 6)
        .lacquerCard()
    }

    private func biasText(_ bias: Double?) -> String {
        guard let bias else { return "—" }
        if abs(bias) < 0.015 { return "Centered" }
        return bias > 0 ? "Behind" : "Ahead"
    }

    private func stat(_ title: String, _ value: String, _ note: String?) -> some View {
        VStack(spacing: 4) {
            Text(title).smallCapsLabel(size: 9)
            Text(value)
                .font(.serif(.title3))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(note ?? " ")
                .font(.caption2)
                .foregroundStyle(Palette.faint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 拖動時的讀數

    private func scrubReadout(_ log: PerformanceLog) -> some View {
        let t = selectedTime
        let sample = t.flatMap { time in log.tempo.min { abs($0.t - time) < abs($1.t - time) } }
        let beat = t.flatMap { time in log.beats.min { abs($0.t - time) < abs($1.t - time) } }
        return HStack(spacing: 18) {
            readout("Time", t.map { ArchiveFormat.duration(max($0, 0)) } ?? "Drag a chart")
            readout("You", sample?.conductedBPM.map { "♩ \(Int($0.rounded()))" } ?? "—")
            readout("Orchestra", sample?.orchestraBPM.map { "♩ \(Int($0.rounded()))" } ?? "—")
            readout("Offset", beat?.offset.map { String(format: "%+d ms", Int(($0 * 1000).rounded())) } ?? "—")
        }
        .frame(maxWidth: .infinity)
        .opacity(t == nil ? 0.6 : 1)
        .animation(.easeOut(duration: 0.15), value: t == nil)
    }

    private func readout(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).smallCapsLabel(size: 8)
            Text(value).font(.callout).monospacedDigit().foregroundStyle(Palette.horsehair)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 圖

    private func chartCard<C: View>(_ title: String, _ caption: String, @ViewBuilder chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).smallCapsLabel(size: 10, color: Palette.gold)
            chart()
            Text(caption)
                .font(.caption2)
                .foregroundStyle(Palette.faint)
        }
        .padding(16)
        .lacquerCard()
    }

    private var xDomain: ClosedRange<Double> {
        let end = max(log?.events.last?.t ?? log?.tempo.last?.t ?? 1, 1)
        return 0...end
    }

    /// 選取的那一刻：一條淡金色的直線。
    @ChartContentBuilder
    private var selectionRule: some ChartContent {
        if let selectedTime {
            RuleMark(x: .value("Time", selectedTime))
                .foregroundStyle(Palette.gold.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }

    private func tempoChart(_ log: PerformanceLog) -> some View {
        chartCard("Tempo", "Your beat against the orchestra. Where the lines part, the orchestra was still catching up.") {
            Chart {
                ForEach(Array(log.tempo.enumerated()), id: \.offset) { _, sample in
                    if let bpm = sample.orchestraBPM {
                        LineMark(x: .value("Time", sample.t), y: .value("BPM", bpm),
                                 series: .value("Who", "Orchestra"))
                            .foregroundStyle(by: .value("Who", "Orchestra"))
                            .interpolationMethod(.monotone)
                    }
                }
                ForEach(Array(log.beats.enumerated()), id: \.offset) { _, beat in
                    if let bpm = beat.bpm {
                        LineMark(x: .value("Time", beat.t), y: .value("BPM", bpm),
                                 series: .value("Who", "You"))
                            .foregroundStyle(by: .value("Who", "You"))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Time", beat.t), y: .value("BPM", bpm))
                            .foregroundStyle(by: .value("Who", "You"))
                            .symbolSize(10)
                    }
                }
                ForEach(Array(log.events.enumerated()), id: \.offset) { _, event in
                    if event.kind == .cutOff {
                        RuleMark(x: .value("Time", event.t))
                            .foregroundStyle(Palette.oxblood)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                selectionRule
            }
            .chartForegroundStyleScale(["You": Palette.goldLight, "Orchestra": Palette.nickel.opacity(0.6)])
            .chartXScale(domain: xDomain)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXSelection(value: $selectedTime)
            .timeAxis()
            .frame(height: 200)
        }
    }

    private func offsetChart(_ log: PerformanceLog) -> some View {
        chartCard("Offset", "Each swing against the nearest orchestra beat. Above the line you were behind, below it ahead. The band is ±60 ms.") {
            Chart {
                RectangleMark(xStart: .value("Start", xDomain.lowerBound), xEnd: .value("End", xDomain.upperBound),
                              yStart: .value("Low", -60), yEnd: .value("High", 60))
                    .foregroundStyle(Palette.horsehair.opacity(0.05))
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Palette.horsehair.opacity(0.25))
                ForEach(Array(log.beats.enumerated()), id: \.offset) { _, beat in
                    if let offset = beat.offset {
                        let ms = offset * 1000
                        BarMark(x: .value("Time", beat.t), yStart: .value("Zero", 0), yEnd: .value("Offset", ms), width: .fixed(3))
                            .foregroundStyle(abs(ms) <= 60 ? Palette.goldLight : (ms > 0 ? Palette.oxblood : Palette.forest))
                            .cornerRadius(1.5)
                    }
                }
                selectionRule
            }
            .chartXScale(domain: xDomain)
            .chartXSelection(value: $selectedTime)
            .timeAxis()
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Palette.hairline)
                    AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v)) ms") } }
                        .foregroundStyle(Palette.faint)
                }
            }
            .frame(height: 160)
        }
    }

    private func motionChart(_ log: PerformanceLog) -> some View {
        // 太密的話每 2 筆取 1 筆，圖已經看不出差別。
        let stride = max(1, log.motion.count / 3000)
        let motion = Swift.stride(from: 0, to: log.motion.count, by: stride).map { log.motion[$0] }
        return chartCard("Baton", "Vertical force of your hand. Every peak is a beat landing.") {
            Chart {
                ForEach(Array(motion.enumerated()), id: \.offset) { _, sample in
                    LineMark(x: .value("Time", sample.t), y: .value("g", sample.value))
                        .foregroundStyle(Palette.pearl.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 0.8))
                }
                ForEach(Array(log.beats.enumerated()), id: \.offset) { _, beat in
                    PointMark(x: .value("Time", beat.t), y: .value("g", beat.strength))
                        .foregroundStyle(Palette.goldLight)
                        .symbolSize(14)
                }
                selectionRule
            }
            .chartXScale(domain: xDomain)
            .chartXSelection(value: $selectedTime)
            .timeAxis()
            .chartYAxis(.hidden)
            .frame(height: 120)
        }
    }

    private var historyChart: some View {
        chartCard("Progress", "Every time you conducted this piece.") {
            Chart {
                ForEach(history) { item in
                    if let score = item.score {
                        LineMark(x: .value("Date", item.date), y: .value("Score", score))
                            .foregroundStyle(Palette.gold.opacity(0.8))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", item.date), y: .value("Score", score))
                            .foregroundStyle(item.id == entry.id ? Palette.goldLight : Palette.oldIvory)
                            .symbolSize(item.id == entry.id ? 60 : 20)
                    }
                }
            }
            .chartYScale(domain: 0...100)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Palette.faint)
                }
            }
            .chartYAxis {
                AxisMarks(values: [0, 50, 100]) { _ in
                    AxisGridLine().foregroundStyle(Palette.hairline)
                    AxisValueLabel().foregroundStyle(Palette.faint)
                }
            }
            .frame(height: 140)
        }
    }
}

private extension View {
    /// 時間軸：以「分:秒」標示。
    func timeAxis() -> some View {
        chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine().foregroundStyle(Palette.hairline)
                AxisValueLabel {
                    if let t = value.as(Double.self) { Text(ArchiveFormat.duration(max(t, 0))) }
                }
                .foregroundStyle(Palette.faint)
            }
        }
        .chartLegend(position: .top, alignment: .leading)
    }
}

/// 系統的播放器畫面（AVPlayerViewController）：有全螢幕按鈕，也能雙指放大到全螢幕。
/// SwiftUI 的 `VideoPlayer` 沒有全螢幕，所以這裡包一層。
#if canImport(UIKit)
private struct FullScreenCapablePlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.videoGravity = .resizeAspect
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}
#else
private struct FullScreenCapablePlayer: View {
    let player: AVPlayer
    var body: some View { VideoPlayer(player: player) }
}
#endif
