import SwiftUI

/// 色票：每個顏色都叫得出材料名字，來自一把琴弓和琴盒。
/// 深色固定，不跟系統淺色模式切換。
enum Palette {
    /// 黑檀：背景。
    static let ebony = Color(hex: 0x14110E)
    /// 弓根：卡片，比背景亮一階。
    static let frog = Color(hex: 0x1E1914)
    /// 馬尾：主要文字。
    static let horsehair = Color(hex: 0xE2D8C3)
    /// 舊象牙：次要文字。
    static let oldIvory = Color(hex: 0xA79C88)
    /// 最淡的提示字。
    static let faint = Color(hex: 0x8E8472)
    /// 鎳銀：細線、玻璃。
    static let nickel = Color(hex: 0xB9B6AE)
    /// 拉絲金：主要按鈕。
    static let gold = Color(hex: 0xA3854C)
    static let goldLight = Color(hex: 0xB39558)
    static let goldDeep = Color(hex: 0x86693A)
    /// 金色按鈕上的字。
    static let onGold = Color(hex: 0x1A1408)
    /// 珍珠母：指揮光點與預備拍小點。
    static let pearl = Color(hex: 0xBDB5A4)
    static let pearlDot = Color(hex: 0xA8A08E)
    /// 珍珠母裡偏深的虹彩：墨綠、紫紅、舊金。
    static let pearlIridescence: [Color] = [
        pearl, Color(hex: 0x7F9A93), Color(hex: 0x9A8292), Color(hex: 0xB3A27C), pearl,
    ]
    /// 深蘇木：場地卡片、App 圖示。
    static let pernambuco = Color(hex: 0x45200F)
    static let pernambucoLight = Color(hex: 0x552619)
    static let pernambucoDeep = Color(hex: 0x33140D)
    /// 深墨綠（琴盒絨布）。
    static let forest = Color(hex: 0x1C2E24)
    /// 深酒紅（琴盒絨布）。
    static let oxblood = Color(hex: 0x4A1218)

    /// 上蠟古琴的琥珀橘琴漆。
    static let varnishLight = Color(hex: 0xF0B36A)
    static let varnishAmber = Color(hex: 0xDE8942)
    static let varnishOrange = Color(hex: 0xCE7135)
    static let varnishDeep = Color(hex: 0x91401F)
    static let onVarnish = Color(hex: 0x281307)
    static let violinVarnish = LinearGradient(
        stops: [
            .init(color: varnishLight, location: 0),
            .init(color: varnishAmber, location: 0.28),
            .init(color: varnishOrange, location: 0.68),
            .init(color: varnishDeep, location: 1)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// 卡片與表格的細線。
    static let hairline = horsehair.opacity(0.12)

    static let brushedGold = LinearGradient(colors: [goldLight, goldDeep], startPoint: .top, endPoint: .bottom)
}

extension Color {
    /// 用 0xRRGGBB 建立顏色。
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - 字體：全部用內建字（New York、蘋方、SF Pro）

extension Font {
    /// New York 襯線，跟著動態字級縮放。
    static func serif(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    /// New York 襯線，固定大小（指揮台、曲終的大字）。
    static func serif(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// 蘋方（繁體），中文標題用細體。
    static func pingFang(size: CGFloat, weight: Font.Weight = .regular,
                         relativeTo style: Font.TextStyle = .body) -> Font {
        let name: String
        if weight == .ultraLight || weight == .thin {
            name = "PingFangTC-Thin"
        } else if weight == .light {
            name = "PingFangTC-Light"
        } else if weight == .medium {
            name = "PingFangTC-Medium"
        } else if weight == .semibold || weight == .bold || weight == .heavy || weight == .black {
            name = "PingFangTC-Semibold"
        } else {
            name = "PingFangTC-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }

    /// SF Pro 小標籤（搭配全大寫與寬字距）。
    static func smallCaps(size: CGFloat = 11) -> Font {
        .system(size: size, weight: .semibold)
    }
}

extension Text {
    /// 全大寫寬字距的小標籤，例如「DVOŘÁK · SYMPHONY NO. 9」。
    func smallCapsLabel(size: CGFloat = 11, color: Color = Palette.oldIvory) -> some View {
        self.font(.smallCaps(size: size))
            .tracking(size * 0.32)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

// MARK: - 速度術語

/// 用義大利速度術語代替冷冰冰的 BPM。
enum TempoName {
    static func name(forBPM bpm: Double) -> String {
        switch bpm {
        case ..<60: return "Largo"
        case ..<76: return "Adagio"
        case ..<108: return "Andante"
        case ..<120: return "Moderato"
        case ..<156: return "Allegro"
        case ..<176: return "Vivace"
        default: return "Presto"
        }
    }
}
