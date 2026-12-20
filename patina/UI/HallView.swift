import SwiftUI

/// 場景選擇：左右滑動挑場地，像在翻建築師的手稿。
struct HallView: View {
    @EnvironmentObject private var app: AppModel
    let pieceID: String

    @State private var selected: Venue?

    private var program: Repertoire.Program? { Repertoire.locate(pieceID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            Text("Venue")
                .font(.pingFang(size: 28, weight: .light, relativeTo: .title))
                .tracking(1.7)
                .foregroundStyle(Palette.horsehair)
                .padding(.horizontal, 20)
                .accessibilityAddTraits(.isHeader)

            venues
            pageDots
                .frame(maxWidth: .infinity)

            Spacer(minLength: 12)
            controls
                .padding(.horizontal, 20)
        }
        .padding(.top, 4)
        .padding(.bottom, 16)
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
        .onAppear {
            selected = app.venue
            app.prepare(pieceID: pieceID)
        }
        .onChange(of: selected) { _, venue in
            if let venue, venue != app.venue { app.venue = venue }
        }
    }

    // MARK: - 上方：曲目

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let program {
                Text("\(program.work.title) · \(program.movement.numeral)\(program.segment.label.map { " \($0)" } ?? "")")
                    .font(.smallCaps(size: 11))
                    .tracking(3)
                    .foregroundStyle(Palette.oldIvory)
                Text(program.movement.tempo)
                    .font(.serif(.callout))
                    .foregroundStyle(Palette.horsehair)
            } else {
                Text(app.pieces[pieceID]?.title ?? "")
                    .font(.serif(.callout))
                    .foregroundStyle(Palette.horsehair)
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 場地卡

    private var venues: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 14) {
                ForEach(Venue.allCases) { venue in
                    Button {
                        withAnimation(.snappy) { selected = venue }
                    } label: {
                        VenueCard(venue: venue, isSelected: selected == venue)
                    }
                    .buttonStyle(.plain)
                    .containerRelativeFrame(.horizontal) { length, _ in min(length - 80, 340) }
                    .id(venue)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selected)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(Venue.allCases) { venue in
                Capsule()
                    .fill(selected == venue ? Palette.nickel : Palette.horsehair.opacity(0.3))
                    .frame(width: selected == venue ? 18 : 6, height: 6)
            }
        }
        .animation(.snappy, value: selected)
        .accessibilityHidden(true)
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

// MARK: - 場地卡

private struct VenueCard: View {
    let venue: Venue
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .center, spacing: 16) {
            VenueSketch(venue: venue, ink: isSelected ? Palette.nickel : Palette.horsehair.opacity(0.85))
                .aspectRatio(266 / 230, contentMode: .fit)
                .frame(maxWidth: .infinity)
            Text(venue.name)
                .font(.pingFang(size: 24, weight: .light, relativeTo: .title2))
                .tracking(1.0)
                .foregroundStyle(Palette.horsehair)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 24)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(isSelected
                      ? AnyShapeStyle(LinearGradient(colors: [Palette.pernambucoLight, Palette.pernambucoDeep],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                      : AnyShapeStyle(Color(hex: 0x1A1612)))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(isSelected ? Palette.nickel.opacity(0.5) : Palette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(venue.name))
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
            if venue == .concertHall {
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
}

#if DEBUG
#Preview("場地卡・標準") {
    ScrollView {
        VStack(spacing: 20) {
            VenueCard(venue: .concertHall, isSelected: true)
                .frame(width: 280)
            VenueCard(venue: .cathedral, isSelected: false)
                .frame(width: 280)
        }
        .padding()
    }
}

#Preview("場地卡・放大") {
    ScrollView {
        VStack(spacing: 20) {
            VenueCard(venue: .concertHall, isSelected: true)
                .frame(width: 280)
            VenueCard(venue: .cathedral, isSelected: false)
                .frame(width: 280)
        }
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility1)
}
#endif
