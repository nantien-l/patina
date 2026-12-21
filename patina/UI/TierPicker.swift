import SwiftUI

/// 曲目分兩級：交響曲、序曲是 Basic；協奏曲是 Advanced（要跟上不等你的獨奏家）。
enum Tier: String, CaseIterable, Identifiable {
    case basic, advanced

    var id: String { rawValue }
    var name: String { self == .basic ? "Basic" : "Advanced" }
    var subtitle: String { self == .basic ? "Symphonies & Overtures" : "Concertos" }
    var accent: Color { self == .basic ? Palette.saffron : Palette.azure }

    func contains(_ work: Work) -> Bool { work.isConcerto == (self == .advanced) }

    /// 首頁和 Downbeat 共用同一個選擇，切到哪區兩邊都記得。
    static let storageKey = "repertoireTier"
}

/// Basic／Advanced 切換：兩格並排，選中的那格上一層漆，底下一條該區的顏色。
struct TierPicker: View {
    @Binding var selection: Tier
    @Namespace private var slider

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Tier.allCases) { tier in
                let isSelected = selection == tier
                Button {
                    withAnimation(.snappy) { selection = tier }
                } label: {
                    VStack(spacing: 2) {
                        Text(tier.name)
                            .font(.smallCaps(size: 12))
                            .tracking(12 * 0.28)
                            .textCase(.uppercase)
                            .foregroundStyle(isSelected ? tier.accent : Palette.oldIvory)
                        Text(tier.subtitle)
                            .font(.caption2)
                            .foregroundStyle(isSelected ? Palette.horsehair : Palette.faint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Palette.frog)
                                .overlay(alignment: .bottom) {
                                    Capsule().fill(tier.accent).frame(width: 22, height: 2).padding(.bottom, 4)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Palette.lacquerEdge, lineWidth: 1)
                                )
                                .matchedGeometryEffect(id: "selected", in: slider)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(tier.name), \(tier.subtitle)")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.ebony.opacity(0.6))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1))
        )
    }
}
