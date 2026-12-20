import SwiftUI
import SwiftData

/// 檔案館：所有演出過的紀錄，依作品分組，每首曲子標出個人最佳。
struct ArchiveView: View {
    @Query(sort: \PerformanceEntry.date, order: .reverse) private var entries: [PerformanceEntry]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heading
                    if entries.isEmpty {
                        emptyNote
                    } else {
                        summary
                        ForEach(groups, id: \.pieceID) { group in
                            section(group)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(EbonyBackground())
            .navigationDestination(for: PerformanceEntry.self) { entry in
                PerformanceDetailView(entry: entry)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 上方

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Archive").smallCapsLabel(size: 11, color: Palette.gold)
            Text("Past Performances")
                .font(.pingFang(size: 30, weight: .light, relativeTo: .largeTitle))
                .tracking(1.6)
                .foregroundStyle(Palette.horsehair)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var emptyNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No performances yet")
                .font(.serif(.title3))
                .foregroundStyle(Palette.horsehair)
            Text("Turn on REC at the top right of the podium, conduct to the end, and the performance is kept here with its video.")
                .font(.footnote)
                .foregroundStyle(Palette.oldIvory)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.frog, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var summary: some View {
        HStack(spacing: 0) {
            summaryCell("Performances", "\(entries.count)")
            Hairline(color: Palette.hairline).frame(width: 1, height: 44)
            summaryCell("On the Podium", ArchiveFormat.duration(entries.map(\.duration).reduce(0, +)))
            Hairline(color: Palette.hairline).frame(width: 1, height: 44)
            summaryCell("Best", entries.compactMap(\.score).max().map(String.init) ?? "—")
        }
        .padding(.vertical, 16)
        .background(Palette.frog, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func summaryCell(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.serif(.title2))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
            Text(title).smallCapsLabel(size: 9)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 依曲目分組

    private struct Group {
        let pieceID: String
        let entries: [PerformanceEntry]
        var bestID: UUID? {
            entries.filter { $0.score != nil }.max { ($0.score ?? 0) < ($1.score ?? 0) }?.id
        }
    }

    private var groups: [Group] {
        var order: [String] = []
        var byPiece: [String: [PerformanceEntry]] = [:]
        for entry in entries {
            if byPiece[entry.pieceID] == nil { order.append(entry.pieceID) }
            byPiece[entry.pieceID, default: []].append(entry)
        }
        return order.map { Group(pieceID: $0, entries: byPiece[$0] ?? []) }
    }

    private func section(_ group: Group) -> some View {
        let program = Repertoire.locate(group.pieceID)
        return VStack(alignment: .leading, spacing: 0) {
            if let program {
                WindingStrip(winding: program.work.winding).frame(height: 6)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(program?.work.composer ?? "").smallCapsLabel(size: 10)
                Text(program.map { "\($0.work.title) · \($0.movementTitle)" } ?? group.pieceID)
                    .font(.pingFang(size: 20, weight: .light, relativeTo: .title3))
                    .tracking(1.2)
                    .foregroundStyle(Palette.horsehair)
                if group.entries.count >= 2 {
                    ScoreSparkline(entries: Array(group.entries.reversed()))
                        .frame(height: 36)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 8)

            ForEach(group.entries) { entry in
                Hairline(color: Palette.hairline)
                NavigationLink(value: entry) {
                    row(entry, isBest: entry.id == group.bestID && group.entries.count > 1)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Archive.delete(entry, in: context)
                    }
                }
            }
        }
        .background(Palette.frog, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func row(_ entry: PerformanceEntry, isBest: Bool) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(Palette.horsehair)
                    if entry.videoFileName != nil {
                        Image(systemName: "play.rectangle.fill")
                            .font(.caption2)
                            .foregroundStyle(Palette.horsehair)
                            .accessibilityLabel("Has video")
                    }
                    if isBest {
                        Image(systemName: "crown.fill")
                            .font(.caption2)
                            .foregroundStyle(Palette.gold)
                            .accessibilityLabel("Personal best")
                    }
                }
                Text(rowDetail(entry))
                    .font(.caption)
                    .foregroundStyle(Palette.oldIvory)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.score.map(String.init) ?? "—")
                    .font(.serif(size: 26, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(isBest ? Palette.goldLight : Palette.horsehair)
                Text(ArchiveFormat.grade(entry.score)).font(.serif(.caption).italic())
                    .foregroundStyle(Palette.oldIvory)
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Palette.faint)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func rowDetail(_ entry: PerformanceEntry) -> String {
        var parts: [String] = []
        if let bpm = entry.averageBPM { parts.append("♩ = \(Int(bpm.rounded()))") }
        if let offset = entry.averageOffset { parts.append("±\(Int((offset * 1000).rounded())) ms") }
        parts.append(ArchiveFormat.duration(entry.duration))
        return parts.joined(separator: "  ·  ")
    }
}

/// 同一首曲子歷次分數的小折線，看得出有沒有進步。
private struct ScoreSparkline: View {
    let entries: [PerformanceEntry]

    var body: some View {
        Canvas { context, size in
            let scores = entries.map { Double($0.score ?? 0) }
            guard scores.count >= 2 else { return }
            let lo = max(0, (scores.min() ?? 0) - 5), hi = min(100, (scores.max() ?? 100) + 5)
            let span = max(hi - lo, 1)
            let points = scores.enumerated().map { index, score in
                CGPoint(x: size.width * CGFloat(index) / CGFloat(scores.count - 1),
                        y: size.height * (1 - CGFloat((score - lo) / span)))
            }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(Palette.gold.opacity(0.8)), lineWidth: 1.2)
            if let last = points.last {
                context.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)),
                             with: .color(Palette.goldLight))
            }
        }
        .accessibilityLabel("Score history")
    }
}

nonisolated enum ArchiveFormat {
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total >= 3600 { return "\(total / 3600)h \(total % 3600 / 60)m" }
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    static func grade(_ score: Int?) -> String {
        switch score ?? -1 {
        case 90...: return "Magnifico"
        case 75..<90: return "Bravo"
        case 55..<75: return "Bene"
        case 0..<55: return "Ancora"
        default: return "—"
        }
    }
}
