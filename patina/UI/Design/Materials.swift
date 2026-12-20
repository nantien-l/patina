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
            .ignoresSafeArea()
            .accessibilityHidden(true)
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

/// 主要按鈕：拉絲金，像弓根的金鑲件。
struct BrushedGoldStyle: ButtonStyle {
    var height: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        BrushedGoldButton(configuration: configuration, height: height)
    }
}

private struct BrushedGoldButton: View {
    let configuration: ButtonStyleConfiguration
    let height: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .tracking(1.4)
            .foregroundStyle(Palette.onGold)
            .padding(.horizontal, 26)
            .frame(minHeight: height)
            .background { BrushedMetal() }
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.0)],
                                   startPoint: .top, endPoint: .center),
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

/// 拉絲金屬：金色漸層上一道道極細的橫向拉絲。
private struct BrushedMetal: View {
    var body: some View {
        Palette.brushedGold
            .overlay {
                Canvas { context, size in
                    var random = SeededRandom(seed: 42)
                    var y: CGFloat = 0
                    while y < size.height {
                        let light = random.next() > 0.5
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)),
                                     with: .color((light ? Color.white : .black).opacity(0.03 + random.next() * 0.05)))
                        y += 1 + random.next() * 1.5
                    }
                }
            }
    }
}

/// 主要按鈕：琥珀橘琴漆，像古典小提琴的溫潤質感。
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
