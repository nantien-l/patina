import SwiftUI

enum UpcomingLayout {
    static func columnCount(isRegular: Bool, dynamicTypeSize: DynamicTypeSize) -> Int {
        if dynamicTypeSize.isAccessibilitySize {
            return 1
        }
        if dynamicTypeSize >= .xLarge {
            return isRegular ? 2 : 1
        }
        return isRegular ? 4 : 2
    }
}

/// 首頁／選曲：像音樂會的節目單。
struct HomeView: View {

    @EnvironmentObject private var app: AppModel
    let zoom: Namespace.ID

    @State private var showsSettings = false
    @State private var showsArchive = false
    /// 展開中的樂章（有好幾段的樂章點一下會展開）。
    @State private var expandedMovement: String?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var featured: [Work] { Repertoire.works.filter { app.isAvailable($0) } }

    private var upcoming: [Work] { Repertoire.works.filter { !app.isAvailable($0) } }
    private var isRegular: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                topBar
                heading
                if featured.isEmpty {
                    emptyNote
                } else {
                    let basic = featured.filter { !$0.isConcerto }
                    let advanced = featured.filter(\.isConcerto)
                    if !basic.isEmpty {
                        section(.basic, works: basic)
                    }
                    if !advanced.isEmpty {
                        section(.advanced, works: advanced)
                    }
                }
                if !upcoming.isEmpty {
                    LazyVGrid(columns: columns(UpcomingLayout.columnCount(isRegular: isRegular, dynamicTypeSize: dynamicTypeSize)), alignment: .leading, spacing: 12) {
                        ForEach(upcoming) { work in
                            upcomingCard(work)
                        }
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(EbonyBackground())
        .hiddenNavigationBar()
        .sheet(isPresented: $showsSettings) {
            SettingsView(showsDeveloper: true)
        }
        .sheet(isPresented: $showsArchive) {
            ArchiveView()
        }
        #if DEBUG
        .onAppear { if DebugScreen.current == .settings { showsSettings = true } }
        #endif
    }

    private func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
    }

    // MARK: - 上方

    private var topBar: some View {
        HStack {
            HStack(spacing: 10) {
                PearlEye(diameter: 14)
                Text("Upbeat").eyebrow()
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button {
                app.path.append(.downbeatGame)
            } label: {
                Image(systemName: "metronome")
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Downbeat mini game")
            Button {
                showsArchive = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Archive")
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Settings")
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Repertoire").pageTitle()
            Text(featured.first?.performer ?? Repertoire.ntuso)
                .font(.footnote)
                .foregroundStyle(Palette.oldIvory)
        }
    }

    private var emptyNote: some View {
        Text("No Works")
            .font(.footnote)
            .foregroundStyle(Palette.oldIvory)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lacquerCard()
    }

    // MARK: - 兩區：Basic（交響曲、序曲）和 Advanced（協奏曲）

    private enum Tier {
        case basic, advanced

        var eyebrow: String { self == .basic ? "Basic" : "Advanced" }
        var title: String { self == .basic ? "Symphonies & Overtures" : "Concertos" }
        var note: String {
            self == .basic
                ? "The whole orchestra follows your baton."
                : "The soloist keeps their own tempo. Lead the orchestra and stay with them."
        }
        var accent: Color { self == .basic ? Palette.saffron : Palette.azure }
    }

    private func section(_ tier: Tier, works: [Work]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Capsule().fill(tier.accent).frame(width: 18, height: 3)
                    Text(tier.eyebrow).smallCapsLabel(color: tier.accent)
                }
                Text(tier.title).sectionTitle(size: 24)
                Text(tier.note)
                    .font(.footnote)
                    .foregroundStyle(Palette.oldIvory)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns(isRegular ? 2 : 1), alignment: .leading, spacing: 16) {
                ForEach(works) { work in
                    workCard(work)
                }
            }
        }
        .padding(.top, tier == .advanced ? 14 : 0)
    }

    private func clipLength(_ pieceID: String) -> String? {
        app.pieces[pieceID].flatMap(ClipInfo.duration(of:)).map(ClipInfo.clock)
    }

    // MARK: - 作品卡

    private func workCard(_ work: Work) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WindingStrip(winding: work.winding)
                .frame(height: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(work.composer).smallCapsLabel()
                Text(work.title)
                    .font(.pingFang(size: 44, weight: .light, relativeTo: .largeTitle))
                    .tracking(1.8)
                    .foregroundStyle(Palette.horsehair)
                Text(work.catalogue)
                    .font(.serif(.subheadline))
                    .foregroundStyle(Palette.oldIvory)
                VStack(spacing: 0) {
                    let movements = work.movements.filter { !app.availableSegments(of: $0).isEmpty }
                    ForEach(Array(movements.enumerated()), id: \.element.id) { index, movement in
                        Hairline(color: index == 0 ? Palette.hairline : Palette.horsehair.opacity(0.1))
                        movementRow(movement, in: work)
                    }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 6)
        }
        .lacquerCard(cornerRadius: 26, fill: work.cloth)
        .zoomSource(id: work.id, in: zoom)
    }

    @ViewBuilder
    private func movementRow(_ movement: Movement, in work: Work) -> some View {
        let segments = app.availableSegments(of: movement)
        let key = "\(work.id)-\(movement.id)"
        let isExpanded = expandedMovement == key

        Button {
            if segments.count == 1, let only = segments.first {
                app.path.append(.hall(pieceID: only.pieceID))
            } else {
                withAnimation(.snappy) { expandedMovement = isExpanded ? nil : key }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(movement.numeral)
                    .font(.serif(.body).italic())
                    .foregroundStyle(Palette.gold)
                    .frame(width: 30, alignment: .leading)
                Text(movement.tempo)
                    .font(.serif(.body))
                    .foregroundStyle(Palette.horsehair)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if segments.count > 1 {
                    Text("\(segments.count) segments")
                        .font(.caption)
                        .foregroundStyle(Palette.oldIvory)
                } else if let only = segments.first, let length = clipLength(only.pieceID) {
                    Text(length)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.oldIvory)
                }
                Image(systemName: segments.count > 1 && isExpanded ? "chevron.up" : "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.oldIvory.opacity(0.7))
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(movement.name), \(movement.tempo)")
        
        if isExpanded && segments.count > 1 {
            VStack(spacing: 0) {
                ForEach(segments) { segment in
                    Button {
                        app.path.append(.hall(pieceID: segment.pieceID))
                    } label: {
                        HStack {
                            Text(segment.label ?? movement.name)
                                .font(.pingFang(size: 15, relativeTo: .subheadline))
                                .foregroundStyle(Palette.horsehair)
                            Spacer()
                            if let length = clipLength(segment.pieceID) {
                                Text(length)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Palette.oldIvory)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.oldIvory.opacity(0.7))
                        }
                        .padding(.vertical, 10)
                        .padding(.leading, 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(movement.name), \(segment.label ?? "")")
                }
            }
            .padding(.bottom, 6)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    // MARK: - 尚未收錄（調暗、不能點）

    private func upcomingCard(_ work: Work) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WindingStrip(winding: work.winding)
                .frame(height: 8)
            VStack(alignment: .leading, spacing: 14) {
                Text(work.composer).smallCapsLabel(size: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(work.title)
                        .font(.pingFang(size: 28, weight: .light, relativeTo: .title))
                        .tracking(0.5)
                        .foregroundStyle(Palette.horsehair)
                        .lineLimit(1)
                        .allowsTightening(true)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(work.shortCatalogue)
                        .font(.serif(.footnote))
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)

        }
        .lacquerCard(fill: work.cloth)
        .opacity(0.5)
        .accessibilityElement(children: .combine)
    }
}
