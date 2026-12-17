import SwiftUI

/// 曲終：光點擴散成一圈銀環，慢慢浮出 Bravo。下面像節目單的細線表格。
struct FinaleView: View {
    let record: PerformanceRecord
    let workTitle: String
    let movementTitle: String
    let performer: String?
    var onAgain: () -> Void
    var onChangePiece: () -> Void

    @State private var ringsOpen = false
    @State private var showsBravo = false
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
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack {
                Circle()
                    .strokeBorder(Palette.nickel.opacity(0.55), lineWidth: 1)
                    .frame(width: 220, height: 220)
                    .scaleEffect(ringsOpen ? 1 : 0.2)
                    .opacity(ringsOpen ? 1 : 0)
                Circle()
                    .strokeBorder(Palette.nickel.opacity(0.18), lineWidth: 1)
                    .frame(width: 280, height: 280)
                    .scaleEffect(ringsOpen ? 1 : 0.15)
                    .opacity(ringsOpen ? 1 : 0)
                Text("Bravo")
                    .font(.serif(size: 72, weight: .light).italic())
                    .foregroundStyle(Palette.horsehair)
                    .opacity(showsBravo ? 1 : 0)
                    .offset(y: showsBravo ? 0 : 8)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(height: 280)

            VStack(spacing: 6) {
                Text(movementTitle.isEmpty ? workTitle : "\(workTitle) · \(movementTitle)")
                    .font(.pingFang(size: 24, weight: .light, relativeTo: .title2))
                    .tracking(1.4)
                    .foregroundStyle(Palette.horsehair)
                if let performer {
                    Text(performer)
                        .font(.caption)
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.top, 28)
            .opacity(showsBravo ? 1 : 0)

            VStack(spacing: 0) {
                Hairline(color: Palette.horsehair.opacity(0.14))
                statRow("Tempo") {
                    if let bpm = record.averageBPM {
                        Text(TempoName.name(forBPM: bpm)).italic()
                            + Text("  ♩ = \(Int(bpm.rounded()))").font(.serif(.subheadline)).foregroundColor(Palette.oldIvory)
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
            }
            .padding(.top, 32)
            .opacity(showsBravo ? 1 : 0)

            Spacer(minLength: 24)

            VStack(spacing: 12) {
                Button(action: onAgain) {
                    Text("Restart").frame(maxWidth: .infinity)
                }
                .buttonStyle(BrushedGoldStyle())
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

    private func statRow<Value: View>(_ title: String, @ViewBuilder value: () -> Value) -> some View {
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
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
            Hairline(color: Palette.horsehair.opacity(0.14))
        }
        .accessibilityElement(children: .combine)
    }

    private var durationText: String {
        let seconds = Int(record.duration.rounded())
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}
