import SwiftUI

/// 曲終：光點擴散成一圈銀環，慢慢浮出 Bravo。下面像節目單的細線表格。
struct FinaleView: View {
    let record: PerformanceRecord
    let workTitle: String
    let movementTitle: String
    let performer: String?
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
                    .frame(width: 190, height: 190)
                    .scaleEffect(ringsOpen ? 1 : 0.2)
                    .opacity(ringsOpen ? 1 : 0)
                Circle()
                    .strokeBorder(Palette.nickel.opacity(0.18), lineWidth: 1)
                    .frame(width: 230, height: 230)
                    .scaleEffect(ringsOpen ? 1 : 0.15)
                    .opacity(ringsOpen ? 1 : 0)
                Text("Bravo")
                    .font(.serif(size: 64, weight: .light).italic())
                    .foregroundStyle(Palette.horsehair)
                    .opacity(showsBravo ? 1 : 0)
                    .offset(y: showsBravo ? 0 : 8)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(height: 230)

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

    private var durationText: String {
        let seconds = Int(record.duration.rounded())
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}
