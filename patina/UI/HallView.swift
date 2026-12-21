import SwiftUI

/// 上台前的一頁：先預覽這一段（原速聽一遍、看多長），再挑場地，然後上台。
struct HallView: View {
    @EnvironmentObject private var app: AppModel
    let pieceID: String

    private var program: Repertoire.Program? { Repertoire.locate(pieceID) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if let piece = app.pieces[pieceID] {
                        ClipPreviewCard(audio: app.audio, piece: piece, program: program)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Venue").sectionTitle()
                        venues
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            controls
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .top) {
                EbonyBackground()
                WindingStrip(winding: program?.work.winding ?? .newWorld)
                    .frame(height: 6)
            }
            .ignoresSafeArea()
        }
        .bareNavigationBar()
        .onAppear { app.prepare(pieceID: pieceID) }
        .onDisappear { stopPreview() }
    }

    private func stopPreview() {
        if app.audio.isPlaying, app.audio.piece?.id == pieceID { app.audio.resetPosition() }
    }

    // MARK: - 上方：曲目

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let program {
                Text("\(program.work.composer) · \(program.work.title)")
                    .eyebrow()
                Text(program.work.catalogue)
                    .font(.serif(.callout))
                    .foregroundStyle(Palette.oldIvory)
            } else {
                Text(app.pieces[pieceID]?.title ?? "")
                    .font(.serif(.callout))
                    .foregroundStyle(Palette.horsehair)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 場地：全部攤開，兩兩一排，點一下就選

    private var venues: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2),
                  spacing: 12) {
            ForEach(Venue.allCases) { venue in
                Button {
                    withAnimation(.snappy) { app.venue = venue }
                } label: {
                    VenueCard(venue: venue, isSelected: app.venue == venue)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 下方：起奏設定與上台

    private var controls: some View {
        VStack(spacing: 12) {
            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        app.countInBeats = app.countInBeats == 0 ? 2 : app.countInBeats - 1
                    } label: {
                        Text(countInLabel).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleStyle())

                    Button {
                        app.followsTempo.toggle()
                    } label: {
                        Text("Tempo Follow · \(app.followsTempo ? "On" : "Off")").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleStyle())
                }
            }
            Button {
                stopPreview()
                app.path.append(.podium(pieceID: pieceID))
            } label: {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(ViolinVarnishStyle())
        }
    }

    private var countInLabel: String {
        switch app.countInBeats {
        case 0: return "No count-in"
        case 1: return "Count-in · 1"
        default: return "Count-in · \(app.countInBeats)"
        }
    }
}

// MARK: - 預覽卡

/// 這一段是哪裡、多長，按一下用原速、完整混音聽一遍。
private struct ClipPreviewCard: View {
    @ObservedObject var audio: AudioManager
    let piece: Piece
    let program: Repertoire.Program?

    private var isPlaying: Bool { audio.isPlaying && audio.piece?.id == piece.id }
    private var duration: Double { ClipInfo.duration(of: piece) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Preview").smallCapsLabel(color: Palette.azure)
                Text(title)
                    .font(.pingFang(size: 26, weight: .light, relativeTo: .title))
                    .tracking(0.2)
                    .foregroundStyle(Palette.horsehair)
                if let program {
                    Text("\(program.movement.numeral) \(program.movement.tempo)")
                        .font(.serif(.subheadline).italic())
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            HStack(spacing: 8) {
                fact(ClipInfo.clock(duration), "clock")
                if let bars = ClipInfo.bars(of: piece) { fact("\(bars) bars", "music.note") }
                if let soloist = piece.concerto?.soloist { fact("\(soloist) solo", "pianokeys") }
            }
            HStack(spacing: 14) {
                Button(action: toggle) {
                    // 玻璃圓鈕加漆金細圈，和卡片的絨布色搭在一起
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Palette.goldLight)
                        .offset(x: isPlaying ? 0 : 1.5)
                        .frame(width: 42, height: 42)
                        .contentShape(Circle())
                        .glassSurface(Circle(), tint: Palette.ebony.opacity(0.25), interactive: true)
                        .overlay(Circle().strokeBorder(Palette.goldLight.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Stop preview" : "Play preview")
                TimelineView(.animation(paused: !isPlaying)) { _ in
                    let elapsed = isPlaying ? min(audio.audibleSourceTime ?? 0, duration) : 0
                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Palette.horsehair.opacity(0.14))
                                Capsule().fill(Palette.goldLight)
                                    .frame(width: duration > 0 ? geo.size.width * elapsed / duration : 0)
                            }
                        }
                        .frame(height: 4)
                        HStack {
                            Text(ClipInfo.clock(elapsed))
                            Spacer()
                            Text(ClipInfo.clock(duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.oldIvory)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lacquerCard(cornerRadius: 24, fill: program?.work.cloth ?? Palette.frog)
    }

    private var title: String {
        guard let program else { return piece.title }
        return program.segment.label ?? program.movement.name
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(Palette.horsehair.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Palette.ebony.opacity(0.35)))
    }

    /// 原速、原本的混音、不加節拍器，從頭播到尾。
    private func toggle() {
        if isPlaying {
            audio.resetPosition()
            return
        }
        audio.clicksEnabled = false
        audio.playbackRate = 1
        audio.fadeMusic(to: 1, over: 0)
        audio.play(fromSourceTime: 0)
    }
}

// MARK: - 場地卡

private struct VenueCard: View {
    let venue: Venue
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            VenueSketch(venue: venue, ink: isSelected ? Palette.horsehair : Palette.horsehair.opacity(0.6))
                .aspectRatio(266 / 230, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 62)
            Text(venue.name)
                .font(.pingFang(size: 18, weight: .light, relativeTo: .headline))
                .tracking(0.8)
                .foregroundStyle(Palette.horsehair)
            Text(venue.blurb)
                .font(.caption)
                .foregroundStyle(isSelected ? Palette.azure : Palette.oldIvory)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background {
            // 選中的場地：一層藍寶石漆；其他的是一般的上漆面板
            LinearGradient(colors: [Palette.sapphireLight, Palette.sapphireDeep],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(isSelected ? 1 : 0)
        }
        .lacquerCard(cornerRadius: 22)
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(Palette.saffron)
                    .padding(10)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Palette.saffron.opacity(isSelected ? 0.6 : 0), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(venue.name), \(venue.blurb)"))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// 場地的建築線稿，用 Path 畫，不用照片。座標以 266×230 為準，等比縮放。
private struct VenueSketch: View {
    let venue: Venue
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 266
            context.scaleBy(x: scale, y: scale)
            let width = 1 / scale // 不管放多大，線都是 1 pt
            for line in lines {
                context.stroke(line.path, with: .color(ink.opacity(line.opacity)),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            if venue == .concertHall || venue == .openAir {
                // 指揮台上的一顆珍珠：就是你
                context.fill(Path(ellipseIn: CGRect(x: 130, y: 89, width: 6, height: 6)),
                             with: .color(Palette.pearl))
            }
        }
        .accessibilityHidden(true)
    }

    private struct Line {
        var path: Path
        var opacity: Double
    }

    private var lines: [Line] {
        switch venue {
        case .concertHall: return hall
        case .cathedral: return cathedral
        case .openAir: return openAir
        case .cistern: return cistern
        }
    }

    private var hall: [Line] {
        var result: [Line] = []
        // 鏡框舞台（外、內）
        var outer = Path()
        outer.move(to: CGPoint(x: 33, y: 128))
        outer.addLine(to: CGPoint(x: 33, y: 60))
        outer.addQuadCurve(to: CGPoint(x: 233, y: 60), control: CGPoint(x: 133, y: 8))
        outer.addLine(to: CGPoint(x: 233, y: 128))
        result.append(Line(path: outer, opacity: 0.9))
        var inner = Path()
        inner.move(to: CGPoint(x: 45, y: 128))
        inner.addLine(to: CGPoint(x: 45, y: 66))
        inner.addQuadCurve(to: CGPoint(x: 221, y: 66), control: CGPoint(x: 133, y: 22))
        inner.addLine(to: CGPoint(x: 221, y: 128))
        result.append(Line(path: inner, opacity: 0.5))
        // 舞台地板
        var stage = Path()
        stage.move(to: CGPoint(x: 60, y: 128))
        stage.addLine(to: CGPoint(x: 206, y: 128))
        stage.move(to: CGPoint(x: 60, y: 128))
        stage.addLine(to: CGPoint(x: 74, y: 104))
        stage.addLine(to: CGPoint(x: 192, y: 104))
        stage.addLine(to: CGPoint(x: 206, y: 128))
        result.append(Line(path: stage, opacity: 0.8))
        // 指揮台的光圈
        result.append(Line(path: Path(ellipseIn: CGRect(x: 119, y: 78, width: 28, height: 28)), opacity: 0.35))
        // 譜架
        var stands = Path()
        for (x, y) in [(98.0, 112.0), (114, 112), (144, 112), (160, 112), (106, 118), (152, 118)] {
            stands.move(to: CGPoint(x: x, y: y))
            stands.addLine(to: CGPoint(x: x + 8, y: y))
        }
        result.append(Line(path: stands, opacity: 0.6))
        // 一排排座位
        let rows: [(x: CGFloat, y: CGFloat, control: CGFloat, opacity: Double)] = [
            (14, 150, 136, 0.7), (8, 168, 152, 0.55), (4, 186, 168, 0.42), (2, 204, 184, 0.3), (1, 222, 200, 0.2),
        ]
        for row in rows {
            var seats = Path()
            seats.move(to: CGPoint(x: row.x, y: row.y))
            seats.addQuadCurve(to: CGPoint(x: 266 - row.x, y: row.y), control: CGPoint(x: 133, y: row.control))
            result.append(Line(path: seats, opacity: row.opacity))
        }
        return result
    }

    private var cathedral: [Line] {
        var result: [Line] = []
        // 尖拱（外、內）
        var outer = Path()
        outer.move(to: CGPoint(x: 60, y: 226))
        outer.addLine(to: CGPoint(x: 60, y: 110))
        outer.addQuadCurve(to: CGPoint(x: 133, y: 6), control: CGPoint(x: 60, y: 30))
        outer.addQuadCurve(to: CGPoint(x: 206, y: 110), control: CGPoint(x: 206, y: 30))
        outer.addLine(to: CGPoint(x: 206, y: 226))
        result.append(Line(path: outer, opacity: 0.7))
        var inner = Path()
        inner.move(to: CGPoint(x: 84, y: 226))
        inner.addLine(to: CGPoint(x: 84, y: 120))
        inner.addQuadCurve(to: CGPoint(x: 133, y: 40), control: CGPoint(x: 84, y: 60))
        inner.addQuadCurve(to: CGPoint(x: 182, y: 120), control: CGPoint(x: 182, y: 60))
        inner.addLine(to: CGPoint(x: 182, y: 226))
        result.append(Line(path: inner, opacity: 0.45))
        // 玫瑰窗
        let center = CGPoint(x: 133, y: 96)
        result.append(Line(path: Path(ellipseIn: CGRect(x: 107, y: 70, width: 52, height: 52)), opacity: 0.6))
        result.append(Line(path: Path(ellipseIn: CGRect(x: 124, y: 87, width: 18, height: 18)), opacity: 0.5))
        var spokes = Path()
        for i in 0..<12 {
            let angle = Double(i) * .pi / 6
            spokes.move(to: CGPoint(x: center.x + 9 * cos(angle), y: center.y + 9 * sin(angle)))
            spokes.addLine(to: CGPoint(x: center.x + 26 * cos(angle), y: center.y + 26 * sin(angle)))
        }
        result.append(Line(path: spokes, opacity: 0.28))
        // 地面
        var floor = Path()
        floor.move(to: CGPoint(x: 30, y: 226))
        floor.addLine(to: CGPoint(x: 236, y: 226))
        result.append(Line(path: floor, opacity: 0.3))
        return result
    }

    private var openAir: [Line] {
        var result: [Line] = []
        // 露天音樂台的貝殼頂：一圈圈往內縮的半圓拱
        for (i, inset) in [0.0, 14, 28, 42].enumerated() {
            var shell = Path()
            shell.move(to: CGPoint(x: 40 + inset, y: 128))
            shell.addQuadCurve(to: CGPoint(x: 226 - inset, y: 128),
                               control: CGPoint(x: 133, y: 10 + inset * 1.6))
            result.append(Line(path: shell, opacity: 0.85 - Double(i) * 0.17))
        }
        // 舞台地板
        var stage = Path()
        stage.move(to: CGPoint(x: 32, y: 128))
        stage.addLine(to: CGPoint(x: 234, y: 128))
        result.append(Line(path: stage, opacity: 0.8))
        // 指揮台的光圈
        result.append(Line(path: Path(ellipseIn: CGRect(x: 119, y: 78, width: 28, height: 28)), opacity: 0.35))
        // 月亮（細細的弦月）
        // 外圈從左上繞過右邊到左下，內圈往右鼓一點再接回去
        var moon = Path()
        let outer = stride(from: 60.0, through: 300, by: 10).map {
            CGPoint(x: 226 - 12 * cos($0 * .pi / 180), y: 28 - 12 * sin($0 * .pi / 180))
        }
        moon.addLines(outer)
        moon.addQuadCurve(to: outer[0], control: CGPoint(x: 231, y: 28))
        result.append(Line(path: moon, opacity: 0.7))
        // 星星
        var stars = Path()
        for (x, y) in [(28.0, 22.0), (62, 40), (20, 70), (190, 14), (246, 64), (160, 6), (96, 12)] {
            stars.move(to: CGPoint(x: x - 2.5, y: y))
            stars.addLine(to: CGPoint(x: x + 2.5, y: y))
            stars.move(to: CGPoint(x: x, y: y - 2.5))
            stars.addLine(to: CGPoint(x: x, y: y + 2.5))
        }
        result.append(Line(path: stars, opacity: 0.5))
        // 草地上的觀眾：越遠越淡的弧線
        let rows: [(y: CGFloat, control: CGFloat, opacity: Double)] = [
            (152, 142, 0.5), (172, 160, 0.38), (194, 180, 0.28), (218, 202, 0.18),
        ]
        for row in rows {
            var lawn = Path()
            lawn.move(to: CGPoint(x: 0, y: row.y))
            lawn.addQuadCurve(to: CGPoint(x: 266, y: row.y), control: CGPoint(x: 133, y: row.control))
            result.append(Line(path: lawn, opacity: row.opacity))
        }
        return result
    }

    private var cistern: [Line] {
        var result: [Line] = []
        // 後排的柱廊（小、淡）
        let back: [CGFloat] = [53, 106, 160, 213]
        var backColumns = Path()
        for x in back {
            backColumns.move(to: CGPoint(x: x, y: 84))
            backColumns.addLine(to: CGPoint(x: x, y: 150))
        }
        for (a, b) in zip(back, back.dropFirst()) {
            backColumns.move(to: CGPoint(x: a, y: 84))
            backColumns.addQuadCurve(to: CGPoint(x: b, y: 84), control: CGPoint(x: (a + b) / 2, y: 56))
        }
        result.append(Line(path: backColumns, opacity: 0.3))
        // 前排的柱廊
        let front: [CGFloat] = [20, 77, 133, 189, 246]
        var frontColumns = Path()
        for x in front {
            frontColumns.move(to: CGPoint(x: x, y: 64))
            frontColumns.addLine(to: CGPoint(x: x, y: 168))
            // 柱頭
            frontColumns.move(to: CGPoint(x: x - 6, y: 64))
            frontColumns.addLine(to: CGPoint(x: x + 6, y: 64))
        }
        for (a, b) in zip(front, front.dropFirst()) {
            frontColumns.move(to: CGPoint(x: a, y: 64))
            frontColumns.addQuadCurve(to: CGPoint(x: b, y: 64), control: CGPoint(x: (a + b) / 2, y: 20))
        }
        result.append(Line(path: frontColumns, opacity: 0.8))
        // 水面
        var water = Path()
        water.move(to: CGPoint(x: 0, y: 168))
        water.addLine(to: CGPoint(x: 266, y: 168))
        result.append(Line(path: water, opacity: 0.6))
        // 倒影：柱子在水裡斷斷續續
        var reflections = Path()
        for x in front {
            for y in stride(from: 176.0, to: 224, by: 10) {
                reflections.move(to: CGPoint(x: x, y: y))
                reflections.addLine(to: CGPoint(x: x, y: y + 5))
            }
        }
        result.append(Line(path: reflections, opacity: 0.22))
        // 漣漪
        var ripples = Path()
        for (x, y, w) in [(40.0, 186.0, 22.0), (150, 198, 30), (90, 212, 18), (210, 206, 24)] {
            ripples.move(to: CGPoint(x: x, y: y))
            ripples.addLine(to: CGPoint(x: x + w, y: y))
        }
        result.append(Line(path: ripples, opacity: 0.25))
        return result
    }
}

#if DEBUG
#Preview("場地卡") {
    LazyVGrid(columns: [GridItem(), GridItem()]) {
        ForEach(Venue.allCases) { venue in
            VenueCard(venue: venue, isSelected: venue == .concertHall)
        }
    }
    .padding()
    .background(EbonyBackground())
}
#endif
