import SwiftUI

/// 「抓第一拍」小遊戲：音樂照常播，你只能揮在每小節的第 1 拍。
/// 揮到第 2、3、4 拍、偏太多、或漏掉第 1 拍，音樂就停，這一局結束。
/// 真機揮手機；模擬器點畫面或按空白鍵。
struct DownbeatGameView: View {
    @StateObject private var game: DownbeatGame
    @EnvironmentObject private var app: AppModel
    /// 跑道上要不要畫出拍格（關掉就是「盲打」，只看得到自己揮的點）。
    @AppStorage("downbeatShowsGuide") private var showsGuide = true
    @State private var isTouching = false
    @FocusState private var focused: Bool

    init(audio: AudioManager, pieces: [Piece]) {
        _game = StateObject(wrappedValue: DownbeatGame(audio: audio, pieces: pieces))
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Spacer(minLength: 12)
                scoreBlock
                Spacer(minLength: 12)
                DownbeatLane(game: game, showsGuide: showsGuide)
                    .frame(height: 150)
                footer
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .contentShape(Rectangle())
            .gesture(swing)

            if game.stage == .ready {
                readyCard.transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if game.stage == .over {
                overCard.transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.snappy(duration: 0.35), value: game.stage)
        .background(EbonyBackground())
        .bareNavigationBar()
        .sensoryFeedback(.impact(weight: .light), trigger: game.detector.beatCount)
        .sensoryFeedback(.error, trigger: game.death)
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

    // MARK: - 上方

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Downbeat").eyebrow()
            Spacer()
            Text("Best \(game.best)")
                .font(.serif(.subheadline))
                .monospacedDigit()
                .foregroundStyle(Palette.oldIvory)
        }
        .padding(.top, 4)
    }

    // MARK: - 分數

    private var scoreBlock: some View {
        VStack(spacing: 10) {
            Text("\(game.score)")
                .font(.serif(size: 112, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
                .contentTransition(.numericText(value: Double(game.score)))
                .animation(.snappy, value: game.score)
            ZStack {
                if game.stage == .intro {
                    VStack(spacing: 6) {
                        Text("Level \(game.level)").sectionTitle()
                        Text(String(format: "%.2f×", game.rate))
                            .font(.serif(.subheadline))
                            .foregroundStyle(Palette.gold)
                    }
                    .transition(.opacity)
                } else if let feedback = game.feedback, game.stage == .playing {
                    Text(feedback)
                        .smallCapsLabel(size: 12, color: Palette.goldLight)
                        .id(game.feedbackCount)
                        .transition(.asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity),
                                                removal: .opacity))
                } else if game.stage == .playing {
                    Text("Beat one only").smallCapsLabel(size: 12)
                }
            }
            .frame(height: 56)
            .animation(.snappy(duration: 0.25), value: game.feedbackCount)
            .animation(.easeInOut(duration: 0.3), value: game.stage)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 下方：曲目

    private var footer: some View {
        VStack(spacing: 4) {
            if let piece = game.piece, let program = Repertoire.locate(piece.id) {
                Text(program.work.title).sectionTitle(size: 18)
                Text("\(program.movement.numeral) \(program.movement.tempo)\(program.segment.label.map { " · \($0)" } ?? "")")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
                Text(String(format: "Level %d · %.2f×", game.level, game.rate))
                    .smallCapsLabel(size: 10, color: Palette.faint)
                    .padding(.top, 2)
            } else {
                Text(" ").font(.serif(.footnote))
            }
        }
        .frame(minHeight: 70)
        .padding(.top, 14)
    }

    // MARK: - 開始

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mini Game").eyebrow()
                Text("Downbeat").pageTitle()
            }
            Text("The orchestra plays on its own. Swing only on beat one of every bar. Land on beat two, three or four, or let a downbeat slip by, and the music stops.")
                .font(.serif(.body))
                .foregroundStyle(Palette.horsehair.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Hairline()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guide").font(.subheadline).foregroundStyle(Palette.horsehair)
                    Text(showsGuide ? "Bar lines on the track" : "Blind · ears only")
                        .font(.caption)
                        .foregroundStyle(Palette.oldIvory)
                }
                Spacer()
                Toggle("Guide", isOn: $showsGuide)
                    .labelsHidden()
                    .tint(Palette.gold)
            }
            Button {
                game.start()
            } label: {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
            .disabled(!game.hasPieces)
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

    // MARK: - 出局

    private var overCard: some View {
        VStack(spacing: 16) {
            Text("Game Over").eyebrow()
            VStack(spacing: 6) {
                Text(game.death?.headline ?? "")
                    .font(.pingFang(size: 28, weight: .light, relativeTo: .title))
                    .tracking(1)
                    .foregroundStyle(Palette.horsehair)
                    .multilineTextAlignment(.center)
                Text(game.death?.detail ?? "")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
                    .multilineTextAlignment(.center)
            }
            Hairline()
            HStack(spacing: 0) {
                stat("\(game.score)", "Downbeats")
                stat("\(game.level)", "Level")
                stat("\(game.best)", game.isNewBest ? "New Best" : "Best", highlighted: game.isNewBest)
            }
            Button {
                game.start()
            } label: {
                Text("Again").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
            .padding(.top, 4)
            Button("Home") {
                app.path.removeAll()
            }
            .buttonStyle(GlassCapsuleStyle())
        }
        .padding(24)
        .frame(maxWidth: 440)
        .lacquerCard(cornerRadius: 26)
        .padding(20)
    }

    private func stat(_ value: String, _ label: String, highlighted: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.serif(size: 30, weight: .light))
                .monospacedDigit()
                .foregroundStyle(highlighted ? Palette.goldLight : Palette.horsehair)
            Text(label).smallCapsLabel(size: 9, color: highlighted ? Palette.gold : Palette.oldIvory)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 跑道：小節從右邊滑過來，經過左邊的判定線。
/// 金色長條是第 1 拍，暗紅小點是不能碰的其他拍；你揮的每一下留成一顆點。
private struct DownbeatLane: View {
    @ObservedObject var game: DownbeatGame
    var showsGuide: Bool

    var body: some View {
        TimelineView(.animation(paused: game.stage == .ready)) { _ in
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

        // 拍格
        if showsGuide, let round = game.round {
            let meter = round.meter
            let first = max(Int((position - 1).rounded(.down)), 0)
            let last = min(Int((position + 2.5).rounded(.up)), round.barCount - 1)
            if first <= last {
                for bar in first...last {
                    for beat in 0..<meter {
                        let px = x(Double(bar) + Double(beat) / Double(meter))
                        guard px > -20, px < size.width + 20 else { continue }
                        if beat == 0 {
                            let pillar = CGRect(x: px - 3, y: midY - 30, width: 6, height: 60)
                            context.fill(Path(roundedRect: pillar, cornerRadius: 3), with: .linearGradient(
                                Gradient(colors: [Palette.goldLight, Palette.goldDeep]),
                                startPoint: CGPoint(x: px, y: pillar.minY), endPoint: CGPoint(x: px, y: pillar.maxY)))
                        } else if bar < round.barCount - 1 {
                            let dot = CGRect(x: px - 3.5, y: midY - 3.5, width: 7, height: 7)
                            context.fill(Path(ellipseIn: dot), with: .color(Palette.varnishDeep.opacity(0.9)))
                        }
                    }
                }
            }
        }

        // 判定線
        let lineRect = CGRect(x: hitX - 1, y: midY - 56, width: 2, height: 112)
        context.fill(Path(roundedRect: lineRect, cornerRadius: 1), with: .linearGradient(
            Gradient(colors: [Palette.pearl.opacity(0), Palette.pearl.opacity(0.85), Palette.pearl.opacity(0)]),
            startPoint: CGPoint(x: hitX, y: lineRect.minY), endPoint: CGPoint(x: hitX, y: lineRect.maxY)))
        context.stroke(Path(ellipseIn: CGRect(x: hitX - 18, y: midY - 18, width: 36, height: 36)),
                       with: .color(Palette.nickel.opacity(0.45)), lineWidth: 1.5)

        // 你揮的每一下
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
            case .slip, .fatal:
                let color = mark.kind == .fatal ? Palette.varnishOrange : Palette.oldIvory.opacity(0.6)
                var cross = Path()
                cross.move(to: CGPoint(x: px - 8, y: midY - 8)); cross.addLine(to: CGPoint(x: px + 8, y: midY + 8))
                cross.move(to: CGPoint(x: px + 8, y: midY - 8)); cross.addLine(to: CGPoint(x: px - 8, y: midY + 8))
                context.stroke(cross, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }
}
