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
    /// 漆金：強調色（小標、樂章編號、最佳紀錄）。比舊的拉絲金暖一點，和琥珀琴漆同一家族。
    static let gold = Color(hex: 0xC2914F)
    static let goldLight = Color(hex: 0xDCAA67)
    static let goldDeep = Color(hex: 0x8F5E2E)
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
    /// 深夜藍（琴盒絨布）。
    static let midnight = Color(hex: 0x18243A)
    /// 藍寶石：協奏曲區與選中的場地。比深夜藍亮、帶一點紫，像琴盒內襯的天鵝絨。
    static let sapphire = Color(hex: 0x1D3157)
    static let sapphireLight = Color(hex: 0x2C4A80)
    static let sapphireDeep = Color(hex: 0x131F38)
    /// 普魯士藍（琴盒絨布），偏青的深藍。
    static let prussian = Color(hex: 0x15303F)
    /// 淡天藍：藍底上的小標、進階區的強調字。
    static let azure = Color(hex: 0x8DB0E0)
    /// 赭黃（琴盒絨布），深的橘黃。
    static let ochre = Color(hex: 0x4A3212)
    static let ochreLight = Color(hex: 0x6B4A1A)
    /// 番紅花黃：比漆金亮的橘黃，用在進度、選中標記。
    static let saffron = Color(hex: 0xE8AE45)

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
    /// 上漆面板的邊：上緣受光，下緣幾乎看不見。
    static let lacquerEdge = LinearGradient(colors: [horsehair.opacity(0.22), horsehair.opacity(0.06), horsehair.opacity(0.03)],
                                            startPoint: .top, endPoint: .bottom)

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
    /// 一頁的大標題（Repertoire、Venue、Past Performances），全 App 同一個字級。
    func pageTitle() -> some View {
        self.font(.pingFang(size: 34, weight: .light, relativeTo: .largeTitle))
            .tracking(1.8)
            .foregroundStyle(Palette.horsehair)
            .accessibilityAddTraits(.isHeader)
    }

    /// 卡片或區塊的標題（曲名、檔案館分組）。
    func sectionTitle(size: CGFloat = 22) -> some View {
        self.font(.pingFang(size: size, weight: .light, relativeTo: .title2))
            .tracking(1.2)
            .foregroundStyle(Palette.horsehair)
    }

    /// 頁首的漆金小標（UPBEAT、ARCHIVE…），每一頁最上面都是它。
    func eyebrow(size: CGFloat = 11) -> some View {
        smallCapsLabel(size: size, color: Palette.gold)
    }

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
