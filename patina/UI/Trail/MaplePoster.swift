import SwiftUI

/// 漆色的名字：從金黃一路上到克雷莫納紅。曲終畫面和海報共用。
enum VarnishName {
    static func name(for varnish: Double) -> String {
        switch varnish {
        case ..<0.25: return "Golden"
        case ..<0.5: return "Amber"
        case ..<0.75: return "Amber Red"
        default: return "Cremona Red"
        }
    }

    static func coats(_ count: Int) -> String { "\(count) \(count == 1 ? "coat" : "coats")" }
}

/// 曲終海報：你這次上好漆的背板，加上像節目單的幾行字。固定 9:16，輸出 1080 × 1920。
/// 靜態畫面，不用 TimelineView，給 `ImageRenderer` 算成圖片分享。
struct MaplePoster: View {
    static let size = CGSize(width: 360, height: 640)

    let record: PerformanceRecord
    let workTitle: String
    let movementTitle: String
    let performer: String?
    let varnish: Double
    let coats: Int
    var date = Date.now

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black)
                .colorEffect(ShaderLibrary.mapleFlame(
                    .float2(Self.size),
                    .float(12),                 // 固定的時間，每張海報的光都一樣
                    .float(Float(varnish)),
                    .float(1),                  // reveal
                    .float(0.3),                // breath
                    .float(0),                  // flash
                    .float(0.4),                // tilt
                    .float(1),                  // lit
                    .floatArray([-1, -1, -1, -1, -1])
                ))
            // 上下壓暗，字才讀得清楚
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0),
                                   .init(color: .black.opacity(0), location: 0.25),
                                   .init(color: .black.opacity(0), location: 0.5),
                                   .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            text
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private var text: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("Bravo")
                .font(.serif(size: 84, weight: .light).italic())
                .foregroundStyle(Palette.horsehair)
            Spacer()
            VStack(spacing: 6) {
                Text(workTitle)
                    .font(.pingFang(size: 26, weight: .light, relativeTo: .title2))
                    .tracking(1.4)
                    .foregroundStyle(Palette.horsehair)
                if !movementTitle.isEmpty {
                    Text(movementTitle)
                        .font(.serif(size: 15).italic())
                        .foregroundStyle(Palette.horsehair)
                }
                if let performer {
                    Text(performer)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.horsehair.opacity(0.95))
                        .padding(.top, 2)
                }
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)

            VStack(spacing: 0) {
                Hairline(color: Palette.horsehair.opacity(0.3))
                row("Tempo", record.averageBPM.map { "\(TempoName.name(forBPM: $0))  ♩ = \(Int($0.rounded()))" } ?? "—")
                row("Avg Offset", record.averageOffset.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "—")
                row("Varnish", "\(VarnishName.name(for: varnish)) · \(VarnishName.coats(coats))")
                row("Date", date.formatted(.dateTime.year().month(.abbreviated).day().locale(Locale(identifier: "en_US"))))
            }
            .padding(.top, 24)
        }
        .shadow(color: .black.opacity(0.6), radius: 6)
        .padding(.horizontal, 36)
        .padding(.bottom, 36)
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.horsehair.opacity(0.75))
                Spacer()
                Text(value)
                    .font(.serif(size: 15))
                    .foregroundStyle(Palette.horsehair)
            }
            .padding(.vertical, 8)
            Hairline(color: Palette.horsehair.opacity(0.18))
        }
    }

    /// 算成 1080 × 1920 的圖片。
    @MainActor
    func rendered() -> CGImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.cgImage
    }
}
