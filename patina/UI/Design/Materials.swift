import SwiftUI

// MARK: - 絲線纏繞：每首曲子的身份

/// 一種絲線纏繞的配色：絲（寬）＋線（窄）交錯。
struct Winding: Hashable {
    var silk: Color
    var thread: Color
    var silkWidth: CGFloat
    var threadWidth: CGFloat

    /// 新世界：綠絲配金線。
    static let newWorld = Winding(silk: Palette.forest, thread: Palette.gold, silkWidth: 3, threadWidth: 1)
    /// 英雄：銀線仿鯨骨。
    static let eroica = Winding(silk: Palette.nickel, thread: Color(hex: 0x191715), silkWidth: 2, threadWidth: 2)
    /// 悲愴：酒紅絲配黑線。
    static let pathetique = Winding(silk: Palette.oxblood, thread: Color(hex: 0x0E0C0B), silkWidth: 3, threadWidth: 1)
}

/// 窄窄一條絲線纏繞，加一點高光，看起來像真的絲線繞在圓弓桿上。
struct WindingStrip: View {
    var winding: Winding

    var body: some View {
        Canvas { context, size in
            let full = Path(CGRect(origin: .zero, size: size))
            context.fill(full, with: .color(winding.silk))
            let period = winding.silkWidth + winding.threadWidth
            var x: CGFloat = 0
            while x < size.width {
                // 每股絲的左緣一點反光
                context.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)),
                             with: .color(.white.opacity(0.08)))
                context.fill(Path(CGRect(x: x + winding.silkWidth, y: 0, width: winding.threadWidth, height: size.height)),
                             with: .color(winding.thread))
                x += period
            }
            // 圓桿受光：上緣亮、下緣暗
            let sheen = Gradient(stops: [
                .init(color: .white.opacity(0.16), location: 0),
                .init(color: .white.opacity(0.04), location: 0.35),
                .init(color: .clear, location: 0.55),
                .init(color: .black.opacity(0.3), location: 1),
            ])
            context.fill(full, with: .linearGradient(sheen, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 珍珠母：巴黎眼

/// 弓根上的「巴黎眼」：一圈鎳銀包著一顆珍珠母，裡面帶偏深的虹彩。
struct PearlEye: View {
    var diameter: CGFloat
    /// 虹彩轉到哪個角度（慢慢轉，像光在貝殼上流動）。
    var rotation: Angle = .degrees(30)
    /// 0…1：越高虹彩越亮、越集中。
    var brilliance: Double = 1

    var body: some View {
        let ring = max(1.5, diameter * 0.068)
        Circle()
            .fill(AngularGradient(colors: Palette.pearlIridescence,
                                  center: UnitPoint(x: 0.42, y: 0.42),
                                  angle: rotation))
            .saturation(0.55 + 0.65 * brilliance)
            .brightness(-0.14 * (1 - brilliance))
            .overlay(
                Circle().fill(RadialGradient(colors: [.white.opacity(0.32), .clear],
                                             center: UnitPoint(x: 0.34, y: 0.3),
                                             startRadius: 0, endRadius: diameter * 0.36))
            )
            .overlay(
                Circle().fill(LinearGradient(colors: [.clear, .black.opacity(0.18)],
                                             startPoint: .center, endPoint: .bottom))
            )
            .overlay(Circle().strokeBorder(Palette.nickel, lineWidth: ring))
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
    }
}

/// 預備拍的小點：一顆小巴黎眼。亮起的填珍珠色，還沒到的只有淡淡的銀圈。
struct CountInDot: View {
    var isLit: Bool

    var body: some View {
        Circle()
            .fill(isLit ? Palette.pearlDot : .clear)
            .overlay(Circle().strokeBorder(Palette.nickel.opacity(isLit ? 1 : 0.4), lineWidth: 2))
            .frame(width: 12, height: 12)
            .scaleEffect(isLit ? 1 : 0.86)
            .animation(.spring(duration: 0.3, bounce: 0.4), value: isLit)
            .accessibilityHidden(true)
    }
}

// MARK: - 黑檀底

/// 幾乎是平的暖黑，上面有極淡的木紋。
struct EbonyBackground: View {
    var body: some View {
        Palette.ebony
            .overlay {
                Canvas { context, size in
                    var random = SeededRandom(seed: 0x9E3779B9)
                    for _ in 0..<110 {
                        let y = random.next() * size.height
                        let amplitude = 2 + random.next() * 7
                        var grain = Path()
                        grain.move(to: CGPoint(x: -10, y: y))
                        grain.addCurve(to: CGPoint(x: size.width + 10, y: y + (random.next() - 0.5) * 24),
                                       control1: CGPoint(x: size.width * 0.33, y: y - amplitude),
                                       control2: CGPoint(x: size.width * 0.66, y: y + amplitude))
                        context.stroke(grain,
                                       with: .color(Palette.horsehair.opacity(0.008 + random.next() * 0.018)),
                                       lineWidth: 0.5 + random.next())
                    }
                }
            }
            // 頂上一盞很暖、很遠的燈，底部沉進暗處：黑檀像放在音樂廳裡
            .overlay {
                GeometryReader { geo in
                    RadialGradient(colors: [Palette.varnishAmber.opacity(0.10), Palette.varnishAmber.opacity(0)],
                                   center: UnitPoint(x: 0.5, y: -0.08),
                                   startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.62)
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .center, endPoint: .bottom)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: - 上漆面板：所有卡片共用

extension View {
    /// 卡片底：一塊上了漆的深色面板。上緣一道受光的細邊、表面一點漆光、底下柔和的影子。
    /// 首頁作品卡、場地卡、檔案館、演出細節、空狀態全部用它。
    func lacquerCard(cornerRadius: CGFloat = 22, fill: Color = Palette.frog) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .clipShape(shape)
            .background {
                shape.fill(fill)
                    .overlay(
                        shape.fill(LinearGradient(colors: [Palette.horsehair.opacity(0.06), .clear],
                                                  startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)))
                    )
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
            }
            .overlay(shape.strokeBorder(Palette.lacquerEdge, lineWidth: 1))
    }

    /// 開發者測試頁：系統表單換成黑檀底、漆金強調色，和正式畫面同一個世界。
    func patinaToolSurface() -> some View {
        self.scrollContentBackground(.hidden)
            .background(EbonyBackground())
            .tint(Palette.gold)
            .preferredColorScheme(.dark)
    }
}

/// 固定種子的亂數，讓木紋每次畫出來都一樣。
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    /// 0..<1
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(state >> 33) / CGFloat(UInt64(1) << 31)
    }
}

/// 一條細線（卡片、表格的分隔）。
struct Hairline: View {
    var color: Color = Palette.hairline
    var body: some View {
        Rectangle().fill(color).frame(height: 1).accessibilityHidden(true)
    }
}

// MARK: - 液態玻璃

extension View {
    /// 控制用的玻璃：iOS 26 起是真的 Liquid Glass（帶一點鎳銀色），更早的系統用半透明材質頂著。
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S, tint: Color? = Palette.nickel.opacity(0.12),
                                interactive: Bool = false) -> some View {
        #if os(visionOS)
        self.background(.regularMaterial, in: shape)
        #else
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill((tint ?? .clear))
                }
            }
            .overlay(shape.stroke(Palette.nickel.opacity(0.3), lineWidth: 1))
        }
        #endif
    }
}

/// 把幾塊玻璃放在一起，切換時會像水珠融合（iOS 26 起）。
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    var content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        #if os(visionOS)
        content
        #else
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #endif
    }
}

/// 次要按鈕：玻璃膠囊。
struct GlassCapsuleStyle: ButtonStyle {
    var minHeight: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            .foregroundStyle(Palette.horsehair)
            .padding(.horizontal, 18)
            .frame(minHeight: minHeight)
            .contentShape(Capsule())
            .glassSurface(Capsule(), interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// 圓形玻璃鈕（設定）。
struct GlassCircleStyle: ButtonStyle {
    var diameter: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(Palette.horsehair)
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .glassSurface(Circle(), interactive: true)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// 玻璃膠囊裡面的透明圖示鈕。
struct GlassIconStyle: ButtonStyle {
    var diameter: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 20, weight: .light))
            .foregroundStyle(Palette.horsehair)
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// 主要按鈕（全 App 唯一一種）：琥珀橘琴漆，和指揮台的楓木背板同一層漆。
/// 上台、收拍、從頭、存到照片都是它；次要動作用玻璃膠囊。
struct ViolinVarnishStyle: ButtonStyle {
    var height: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        ViolinVarnishButton(configuration: configuration, height: height)
    }
}

private struct ViolinVarnishButton: View {
    let configuration: ButtonStyleConfiguration
    let height: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .tracking(1.4)
            .foregroundStyle(Palette.onVarnish)
            .padding(.horizontal, 26)
            .frame(minHeight: height)
            .background { VarnishedWood() }
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(stops: [
                        .init(color: Color(hex: 0xFFF0CE).opacity(0.38), location: 0),
                        .init(color: .clear, location: 0.5),
                        .init(color: Palette.varnishDeep.opacity(0.18), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

private struct VarnishedWood: View {
    var body: some View {
        Palette.violinVarnish
            .overlay {
                Canvas { context, size in
                    var random = SeededRandom(seed: 42)
                    var y: CGFloat = 0
                    while y < size.height {
                        let isLight = random.next() > 0.5
                        let color = isLight ? Palette.varnishLight : Palette.varnishDeep
                        let opacity = 0.04 + random.next() * 0.05
                        
                        var grain = Path()
                        grain.move(to: CGPoint(x: -10, y: y))
                        grain.addCurve(to: CGPoint(x: size.width + 10, y: y),
                                       control1: CGPoint(x: size.width * 0.33, y: y + (random.next() - 0.5) * 3),
                                       control2: CGPoint(x: size.width * 0.66, y: y + (random.next() - 0.5) * 3))
                        
                        context.stroke(grain,
                                       with: .color(color.opacity(opacity)),
                                       lineWidth: 0.5 + random.next() * 0.3)
                        y += 1.5 + random.next() * 1.5
                    }
                }
            }
            .overlay {
                // 虎紋：斜斜的亮暗帶，像指揮台背板縮小成一片
                Canvas { context, size in
                    var random = SeededRandom(seed: 7)
                    var x: CGFloat = -size.height
                    while x < size.width + size.height {
                        let width = 2 + random.next() * 5
                        var band = Path()
                        band.move(to: CGPoint(x: x, y: size.height))
                        band.addLine(to: CGPoint(x: x + size.height * 0.35, y: 0))
                        band.addLine(to: CGPoint(x: x + size.height * 0.35 + width, y: 0))
                        band.addLine(to: CGPoint(x: x + width, y: size.height))
                        band.closeSubpath()
                        let isLight = random.next() > 0.45
                        context.fill(band, with: .color((isLight ? Color(hex: 0xFFE2B0) : Palette.varnishDeep)
                                                        .opacity(0.05 + random.next() * 0.07)))
                        x += width + 3 + random.next() * 6
                    }
                }
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: Color(hex: 0xFFF0CE).opacity(0.08), location: 0),
                    .init(color: Color(hex: 0xFFF0CE).opacity(0.20), location: 0.16),
                    .init(color: Color(hex: 0xFFF0CE).opacity(0.04), location: 0.38),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
    }
}

// MARK: - 導覽列與轉場

extension View {
    /// 導覽列透明、標題留空（只留系統的返回鈕）。
    @ViewBuilder
    func bareNavigationBar() -> some View {
        #if os(macOS)
        self.navigationTitle("")
        #else
        self.navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }

    /// 首頁不要導覽列。
    @ViewBuilder
    func hiddenNavigationBar() -> some View {
        #if os(macOS)
        self
        #else
        self.toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// 選曲卡片放大成下一頁（iOS 18 起）。
    @ViewBuilder
    func zoomTransition(id: String, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
