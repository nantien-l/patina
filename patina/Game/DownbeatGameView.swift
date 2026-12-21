import SwiftUI

/// 「抓第一拍」分頁：自己的導覽堆疊，先選曲，再進一首的遊戲畫面。
struct DownbeatTab: View {
    @EnvironmentObject private var app: AppModel
    @State private var path: [String] = []
    /// 從結算頁按「Next Challenge」換過來的那一首，進畫面就直接開始。
    @State private var autoStartID: String?

    /// 挑戰順序：和選曲一樣，先 Basic 再 Advanced，各區照節目單。
    private var order: [String] {
        let pieces = app.gamePieces
        return Tier.allCases.flatMap { tier in
            pieces.filter { piece in
                Repertoire.locate(piece.id).map { tier.contains($0.work) } ?? false
            }.map(\.id)
        }
    }

    private func next(after pieceID: String) -> String? {
        let order = order
        guard let i = order.firstIndex(of: pieceID), i + 1 < order.count else { return nil }
        return order[i + 1]
    }

    var body: some View {
        NavigationStack(path: $path) {
            DownbeatPickerView()
                .navigationDestination(for: String.self) { pieceID in
                    if let piece = app.pieces[pieceID] {
                        let nextID = next(after: pieceID)
                        DownbeatGameView(
                            audio: app.audio, piece: piece,
                            autoStart: autoStartID == pieceID,
                            onNext: nextID.map { id in
                                {
                                    // 換掉堆疊最上面那一首：舊畫面消失時會停掉音樂和揮拍偵測。
                                    autoStartID = id
                                    if path.isEmpty { path = [id] } else { path[path.count - 1] = id }
                                }
                            },
                            onHome: { path.removeAll() })
                            // 換首時一定建新的一局，不沿用上一首的狀態。
                            .id(pieceID)
                    }
                }
        }
    }
}

// MARK: - 選曲

/// 選曲：一張卡一段音樂，只寫曲名和哪一段；玩過的在右邊留一個最佳正確率。
/// 和首頁一樣用 Basic／Advanced 切換：交響曲放 Basic，協奏曲（要從鋼琴底下聽出樂團的第一拍）放 Advanced。
struct DownbeatPickerView: View {
    @EnvironmentObject private var app: AppModel
    /// 從遊戲回來時重讀最佳成績。
    @State private var refresh = 0
    /// 和首頁同一個 Basic／Advanced 選擇。
    @AppStorage(Tier.storageKey) private var tier: Tier = .basic

    private struct Entry: Identifiable {
        let program: Repertoire.Program
        let piece: Piece
        var id: String { piece.id }
    }

    /// 能玩的片段，照節目單順序。
    private var entries: [Entry] {
        app.gamePieces.compactMap { piece in
            Repertoire.locate(piece.id).map { Entry(program: $0, piece: piece) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Downbeat").pageTitle()
                    Text("Swing on beat one of every bar, by ear.")
                        .font(.serif(.body))
                        .foregroundStyle(Palette.oldIvory)
                }
                let all = entries
                if all.isEmpty {
                    Text("No pieces yet.")
                        .font(.serif(.body))
                        .foregroundStyle(Palette.oldIvory)
                } else {
                    TierPicker(selection: $tier)
                    let shown = all.filter { tier.contains($0.program.work) }
                    if shown.isEmpty {
                        Text("No pieces here yet.")
                            .font(.serif(.body))
                            .foregroundStyle(Palette.oldIvory)
                            .padding(.leading, 4)
                    }
                    VStack(spacing: 10) {
                        ForEach(shown) { entry in
                            NavigationLink(value: entry.piece.id) {
                                row(entry.program, entry.piece)
                            }
                            .buttonStyle(.plain)
                        }
                    }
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

    private func row(_ program: Repertoire.Program, _ piece: Piece) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(program.work.title).sectionTitle(size: 21)
                Text("\(program.movement.numeral) \(program.segment.label ?? program.movement.name)")
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let best = DownbeatBest.accuracy(for: piece.id) {
                Text(DownbeatFormat.percent(best))
                    .font(.serif(size: 20, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Palette.oldIvory)
                    .accessibilityLabel("Best \(DownbeatFormat.percent(best))")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lacquerCard(cornerRadius: 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

nonisolated enum DownbeatFormat {
    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

// MARK: - 一局

/// 一首的遊戲畫面：音樂照常播，你只能揮在每小節的第 1 拍。揮錯不停，播完給正確率。
/// 畫面只留一個大數字（揮中幾個）、一閃而過的短評，和跑道。
/// 真機揮手機；模擬器點畫面或按空白鍵。
struct DownbeatGameView: View {
    @StateObject private var game: DownbeatGame
    /// 從上一首的結算頁接過來時，直接開始。
    var autoStart = false
    /// 下一首挑戰；沒有下一首時是 nil。
    var onNext: (() -> Void)?
    /// 回到選曲。
    var onHome: () -> Void = {}
    @State private var isTouching = false
    /// 短評只亮一下就淡掉。
    @State private var showsFeedback = false
    @FocusState private var focused: Bool

    init(audio: AudioManager, piece: Piece, autoStart: Bool = false,
         onNext: (() -> Void)? = nil, onHome: @escaping () -> Void = {}) {
        _game = StateObject(wrappedValue: DownbeatGame(audio: audio, piece: piece))
        self.autoStart = autoStart
        self.onNext = onNext
        self.onHome = onHome
    }

    private var program: Repertoire.Program? { Repertoire.locate(game.piece.id) }

    /// 例如「New World · Introduction」。
    private var pieceTitle: String {
        guard let program else { return game.piece.title }
        return [program.work.title, program.segment.label ?? program.movement.name].joined(separator: " · ")
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Text(pieceTitle)
                    .font(.serif(.footnote))
                    .foregroundStyle(Palette.oldIvory)
                    .padding(.top, 8)
                Spacer()
                VStack(spacing: 6) {
                    Text("\(game.round.hits)")
                        .font(.serif(size: 120, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(Palette.horsehair)
                        .contentTransition(.numericText(value: Double(game.round.hits)))
                        .animation(.snappy, value: game.round.hits)
                    Text(game.feedback ?? " ")
                        .font(.serif(.body))
                        .foregroundStyle(feedbackColor)
                        .opacity(showsFeedback ? 1 : 0)
                        .animation(.easeOut(duration: showsFeedback ? 0.08 : 0.5), value: showsFeedback)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                DownbeatLane(game: game)
                    .frame(height: 150)
                Spacer()
            }
            .padding(.horizontal, 20)
            .opacity(game.stage == .playing ? 1 : 0)
            .contentShape(Rectangle())
            .gesture(swing)

            if game.stage == .ready {
                readyCard.transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if game.stage == .finished {
                DownbeatResultsView(game: game, program: program, onNext: onNext,
                                    onAgain: { game.start() }, onHome: onHome)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.35), value: game.stage)
        .background(EbonyBackground())
        .bareNavigationBar()
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .sensoryFeedback(.impact(weight: .light), trigger: game.detector.beatCount)
        .sensoryFeedback(.impact(weight: .light), trigger: game.demoBeatCount)
        .focusable()
        .focused($focused)
        .onKeyPress(.space, phases: .down) { _ in
            game.tap()
            return .handled
        }
        .task(id: game.feedbackCount) {
            guard game.feedback != nil else { return }
            showsFeedback = true
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { showsFeedback = false }
        }
        .onAppear {
            game.appear()
            focused = true
            if autoStart, game.stage == .ready { game.start() }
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

    private var feedbackColor: Color {
        guard let text = game.feedback else { return Palette.horsehair }
        if text.contains("Perfect") || text.contains("Good") { return Palette.goldLight }
        if text == "Listen" || text == "Your turn" { return Palette.gold }
        return Palette.oldIvory
    }

    // MARK: - 開始

    private var readyCard: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Text(program?.segment.label ?? game.piece.title).pageTitle()
                Text(program?.work.title ?? game.piece.composer)
                    .font(.serif(.body))
                    .foregroundStyle(Palette.oldIvory)
            }
            .multilineTextAlignment(.center)
            Text("Swing on beat one of every bar.\nThe music won\u{2019}t stop for mistakes.")
                .font(.serif(.body))
                .foregroundStyle(Palette.horsehair.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                game.start()
            } label: {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
        }
        .padding(28)
        .frame(maxWidth: 420)
        .lacquerCard(cornerRadius: 26)
        .padding(20)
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

        // 示範的第 1 拍：判定圈亮一下金光再淡掉。
        if let pulse = game.demoPulseHost {
            let glow = max(0, 1 - (AudioManager.now() - pulse) / 0.45)
            if glow > 0 {
                let r = 18 + (1 - glow) * 16
                context.stroke(Path(ellipseIn: CGRect(x: hitX - r, y: midY - r, width: r * 2, height: r * 2)),
                               with: .color(Palette.goldLight.opacity(glow)), lineWidth: 2.5)
                context.fill(Path(ellipseIn: CGRect(x: hitX - 18, y: midY - 18, width: 36, height: 36)),
                             with: .color(Palette.gold.opacity(glow * 0.25)))
            }
        }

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
            case .demo:
                context.stroke(Path(ellipseIn: CGRect(x: px - 9, y: midY - 9, width: 18, height: 18)),
                               with: .color(Palette.gold), lineWidth: 2)
            case .missed:
                context.stroke(Path(ellipseIn: CGRect(x: px - 7, y: midY - 7, width: 14, height: 14)),
                               with: .color(Palette.oldIvory.opacity(0.55)), lineWidth: 1.5)
            }
        }
    }
}
