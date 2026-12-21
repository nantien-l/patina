import SwiftUI

/// 「抓第一拍」分頁：自己的導覽堆疊，先選曲，再進一首的遊戲畫面。
struct DownbeatTab: View {
    @EnvironmentObject private var app: AppModel
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            DownbeatPickerView()
                .navigationDestination(for: String.self) { pieceID in
                    if let piece = app.pieces[pieceID] {
                        DownbeatGameView(audio: app.audio, piece: piece)
                    }
                }
        }
    }
}

// MARK: - 選曲

/// 選曲：一張卡一段音樂，標出多長、幾小節、你的最佳正確率。
/// 和首頁一樣用 Basic／Advanced 切換：交響曲放 Basic，協奏曲（要從鋼琴底下聽出樂團的第一拍）放 Advanced。
struct DownbeatPickerView: View {
    @EnvironmentObject private var app: AppModel
    /// 從遊戲回來時重讀最佳成績。
    @State private var refresh = 0
    /// 和首頁同一個 Basic／Advanced 選擇。
    @AppStorage(Tier.storageKey) private var tier: Tier = .basic

    private struct WorkGroup: Identifiable {
        let work: Work
        let entries: [(program: Repertoire.Program, piece: Piece)]
        var id: String { work.id }
    }

    private var groups: [WorkGroup] {
        let playable = Set(app.gamePieces.map(\.id))
        return Repertoire.works.compactMap { work in
            let entries = work.movements.flatMap(\.segments)
                .filter { playable.contains($0.pieceID) }
                .compactMap { segment -> (program: Repertoire.Program, piece: Piece)? in
                    guard let program = Repertoire.locate(segment.pieceID),
                          let piece = app.pieces[segment.pieceID] else { return nil }
                    return (program, piece)
                }
            return entries.isEmpty ? nil : WorkGroup(work: work, entries: entries)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mini Game").eyebrow()
                    Text("Downbeat").pageTitle()
                    Text("Swing on beat one of every bar, by ear. No grid. Pick a piece to begin.")
                        .font(.serif(.body))
                        .foregroundStyle(Palette.oldIvory)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let all = groups
                if all.isEmpty {
                    Text("No pieces with hand-tapped downbeats yet.")
                        .font(.footnote)
                        .foregroundStyle(Palette.oldIvory)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lacquerCard()
                }
                if !all.isEmpty {
                    TierPicker(selection: $tier)
                    section(note: tier == .basic ? "Beat one of every bar"
                                                 : "Find the orchestra under the piano",
                            all.filter { tier.contains($0.work) })
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .id(refresh)
        }
        .scrollIndicators(.hidden)
        .background(EbonyBackground())
        .hiddenNavigationBar()
        .onAppear { refresh += 1 }
    }

    @ViewBuilder
    private func section(note: String, _ groups: [WorkGroup]) -> some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(note).smallCapsLabel(size: 10, color: Palette.faint)
                    .padding(.leading, 4)
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(group.work.composer) · \(group.work.title)").smallCapsLabel()
                            .padding(.leading, 4)
                        ForEach(group.entries, id: \.piece.id) { entry in
                            NavigationLink(value: entry.piece.id) {
                                row(entry.program, entry.piece)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } else {
            Text("No pieces here yet.")
                .font(.footnote)
                .foregroundStyle(Palette.oldIvory)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lacquerCard()
        }
    }

    private func row(_ program: Repertoire.Program, _ piece: Piece) -> some View {
        let round = DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece))
        let best = DownbeatBest.accuracy(for: piece.id)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(program.segment.label ?? program.movement.name).sectionTitle(size: 19)
                Text("\(program.movement.numeral) \(program.movement.tempo)")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
                    .lineLimit(1)
                Text("\(DownbeatFormat.duration(piece.beatMap.beats.last ?? 0)) · \(round.barCount) bars")
                    .smallCapsLabel(size: 10, color: Palette.faint)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let best {
                    Text(DownbeatFormat.percent(best))
                        .font(.serif(size: 24, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(Palette.goldLight)
                    Text("Best").smallCapsLabel(size: 9, color: Palette.gold)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.gold)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().strokeBorder(Palette.gold.opacity(0.5), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lacquerCard(cornerRadius: 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

nonisolated enum DownbeatFormat {
    static func duration(_ seconds: Double) -> String {
        let s = max(Int(seconds.rounded()), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// 平均早晚，例如「12 ms late」。
    static func offset(_ seconds: Double) -> String {
        let ms = Int((abs(seconds) * 1000).rounded())
        if ms < 5 { return "Dead on" }
        return "\(ms) ms \(seconds < 0 ? "early" : "late")"
    }
}

// MARK: - 一局

/// 一首的遊戲畫面：音樂照常播，你只能揮在每小節的第 1 拍。揮錯不停，播完給正確率。
/// 真機揮手機；模擬器點畫面或按空白鍵。
struct DownbeatGameView: View {
    @StateObject private var game: DownbeatGame
    @Environment(\.dismiss) private var dismiss
    @State private var isTouching = false
    @FocusState private var focused: Bool

    init(audio: AudioManager, piece: Piece) {
        _game = StateObject(wrappedValue: DownbeatGame(audio: audio, piece: piece))
    }

    private var program: Repertoire.Program? { Repertoire.locate(game.piece.id) }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Spacer(minLength: 12)
                scoreBlock
                    .opacity(game.stage == .playing ? 1 : 0)
                Spacer(minLength: 12)
                DownbeatLane(game: game)
                    .frame(height: 150)
                    .opacity(game.stage == .playing ? 1 : 0)
                Text(game.detector.isMotionAvailable ? "Swing the phone on beat one" : "Tap or press Space on beat one")
                    .smallCapsLabel(size: 10, color: Palette.faint)
                    .padding(.top, 18)
                    .opacity(game.stage == .playing ? 1 : 0)
                Spacer(minLength: 24)
            }
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
            .gesture(swing)

            if game.stage == .ready {
                readyCard.transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if game.stage == .finished {
                resultCard.transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.snappy(duration: 0.35), value: game.stage)
        .background(EbonyBackground())
        .bareNavigationBar()
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .sensoryFeedback(.impact(weight: .light), trigger: game.detector.beatCount)
        .focusable()
        .focused($focused)
        .onKeyPress(.space, phases: .down) { _ in
            game.tap()
            return .handled
        }
        .onAppear {
            game.appear()
            focused = true
        }
        .onDisappear { game.leave() }
    }

    private var swing: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !isTouching else { return }
                isTouching = true
                game.tap()
            }
            .onEnded { _ in isTouching = false }
    }

    // MARK: - 上方：曲目

    private var header: some View {
        VStack(spacing: 4) {
            Text("Downbeat").eyebrow()
            if let program {
                Text(program.work.title).sectionTitle(size: 20)
                Text("\(program.movement.numeral) \(program.movement.tempo)\(program.segment.label.map { " · \($0)" } ?? "")")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }

    // MARK: - 演奏中：揮中幾個、即時正確率、短評

    private var scoreBlock: some View {
        VStack(spacing: 8) {
            Text("\(game.round.hits)")
                .font(.serif(size: 104, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
                .contentTransition(.numericText(value: Double(game.round.hits)))
                .animation(.snappy, value: game.round.hits)
            Text(game.round.accuracy.map { "\(DownbeatFormat.percent($0)) accuracy" } ?? "Warm-up")
                .smallCapsLabel(size: 11, color: Palette.gold)
                .monospacedDigit()
            ZStack {
                if let feedback = game.feedback {
                    Text(feedback)
                        .smallCapsLabel(size: 12, color: feedbackColor(feedback))
                        .id(game.feedbackCount)
                        .transition(.asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity),
                                                removal: .opacity))
                } else {
                    Text("Beat one only").smallCapsLabel(size: 12)
                }
            }
            .frame(height: 40)
            .animation(.snappy(duration: 0.25), value: game.feedbackCount)
        }
        .accessibilityElement(children: .combine)
    }

    private func feedbackColor(_ text: String) -> Color {
        if text.contains("Perfect") || text.contains("Good") { return Palette.goldLight }
        if text.hasPrefix("Warm-up") { return Palette.oldIvory }
        return Palette.varnishOrange
    }

    // MARK: - 開始

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(DownbeatFormat.duration(game.piece.beatMap.beats.last ?? 0) + " · \(game.round.barCount) bars")
                    .eyebrow()
                    .monospacedDigit()
                Text(program?.segment.label ?? program?.work.title ?? game.piece.title).pageTitle()
            }
            Text("The orchestra plays on its own, at its own speed. Swing only on beat one of every bar. Mistakes don't stop the music: play to the end and see your accuracy. The first bar or two are a warm-up.")
                .font(.serif(.body))
                .foregroundStyle(Palette.horsehair.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            if let best = game.best {
                Text("Best \(DownbeatFormat.percent(best))")
                    .smallCapsLabel(size: 11, color: Palette.gold)
            }
            Button {
                game.start()
            } label: {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
            .padding(.top, 4)
            Text(game.detector.isMotionAvailable ? "Swing the phone like a baton, or tap the screen."
                                                 : "Tap the screen or press Space on beat one.")
                .font(.caption)
                .foregroundStyle(Palette.faint)
                .frame(maxWidth: .infinity)
        }
        .padding(24)
        .frame(maxWidth: 440)
        .lacquerCard(cornerRadius: 26)
        .padding(20)
    }

    // MARK: - 結算

    private var resultCard: some View {
        let round = game.round
        return VStack(spacing: 16) {
            Text(game.isNewBest ? "New Best" : "Accuracy").eyebrow()
            Text(round.accuracy.map { DownbeatFormat.percent($0) } ?? "–")
                .font(.serif(size: 84, weight: .light))
                .monospacedDigit()
                .foregroundStyle(game.isNewBest ? Palette.goldLight : Palette.horsehair)
            Text(round.verdict)
                .font(.serif(.footnote))
                .foregroundStyle(Palette.oldIvory)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Hairline()
            HStack(spacing: 0) {
                stat("\(round.perfects)", "Perfect")
                stat("\(round.goods)", "Good")
                stat("\(round.missed)", "Missed")
                stat("\(round.strays)", "Stray")
            }
            if let offset = round.averageOffset {
                Text("Average \(DownbeatFormat.offset(offset))")
                    .smallCapsLabel(size: 10, color: Palette.faint)
            }
            if let best = game.best, !game.isNewBest {
                Text("Best \(DownbeatFormat.percent(best))")
                    .smallCapsLabel(size: 10, color: Palette.gold)
            }
            Button {
                game.start()
            } label: {
                Text("Again").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
            .padding(.top, 4)
            Button("Choose another") { dismiss() }
                .buttonStyle(GlassCapsuleStyle())
        }
        .padding(24)
        .frame(maxWidth: 440)
        .lacquerCard(cornerRadius: 26)
        .padding(20)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.serif(size: 28, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
            Text(label).smallCapsLabel(size: 9)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 跑道：故意不畫拍格，也不提示下一拍在哪裡，只能靠耳朵。
/// 你揮的每一下在左邊的判定線上留成一顆點，再隨音樂往左滑走。
private struct DownbeatLane: View {
    @ObservedObject var game: DownbeatGame

    var body: some View {
        TimelineView(.animation(paused: game.stage != .playing)) { _ in
            let position = game.position()
            Canvas { context, size in
                draw(in: &context, size: size, position: position)
            }
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.86),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        )
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, position: Double) {
        let midY = size.height / 2
        let hitX = size.width * 0.22
        let perBar = size.width * 0.42
        func x(_ bar: Double) -> CGFloat { hitX + CGFloat(bar - position) * perBar }

        // 跑道底線
        context.fill(Path(CGRect(x: 0, y: midY - 0.5, width: size.width, height: 1)),
                     with: .color(Palette.horsehair.opacity(0.14)))

        // 判定線
        let lineRect = CGRect(x: hitX - 1, y: midY - 56, width: 2, height: 112)
        context.fill(Path(roundedRect: lineRect, cornerRadius: 1), with: .linearGradient(
            Gradient(colors: [Palette.pearl.opacity(0), Palette.pearl.opacity(0.85), Palette.pearl.opacity(0)]),
            startPoint: CGPoint(x: hitX, y: lineRect.minY), endPoint: CGPoint(x: hitX, y: lineRect.maxY)))
        context.stroke(Path(ellipseIn: CGRect(x: hitX - 18, y: midY - 18, width: 36, height: 36)),
                       with: .color(Palette.nickel.opacity(0.45)), lineWidth: 1.5)

        // 你揮的每一下（漏掉的第 1 拍畫成空心圈）
        for mark in game.marks {
            let px = x(mark.position)
            guard px > -20, px < size.width + 20 else { continue }
            let since = position - mark.position
            switch mark.kind {
            case .perfect, .good:
                let color = mark.kind == .perfect ? Palette.goldLight : Palette.gold
                // 剛揮中時一圈光暈往外擴
                let glow = max(0, 1 - since * 2.5)
                if glow > 0 {
                    let r = 12 + (1 - glow) * 22
                    context.stroke(Path(ellipseIn: CGRect(x: px - r, y: midY - r, width: r * 2, height: r * 2)),
                                   with: .color(color.opacity(glow * 0.8)), lineWidth: 2)
                }
                context.fill(Path(ellipseIn: CGRect(x: px - 8, y: midY - 8, width: 16, height: 16)), with: .color(color))
            case .stray:
                var cross = Path()
                cross.move(to: CGPoint(x: px - 7, y: midY - 7)); cross.addLine(to: CGPoint(x: px + 7, y: midY + 7))
                cross.move(to: CGPoint(x: px + 7, y: midY - 7)); cross.addLine(to: CGPoint(x: px - 7, y: midY + 7))
                context.stroke(cross, with: .color(Palette.varnishOrange), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            case .missed:
                context.stroke(Path(ellipseIn: CGRect(x: px - 7, y: midY - 7, width: 14, height: 14)),
                               with: .color(Palette.oldIvory.opacity(0.55)), lineWidth: 1.5)
            }
        }
    }
}
