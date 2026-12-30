import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 工作室的進度條：上面放大看目前這一段，下面是整首。每一拍都是一個標記，點了就選取。
struct StudioTimelineView: View {
    let timeline: StudioTimeline
    /// 每小節第一拍的判斷，由編輯器提供。
    let isDownbeat: (Int) -> Bool
    let isPlaying: Bool
    let isPreviewing: Bool
    /// 耳朵此刻聽到第幾秒（沒在播放時為 nil）。
    let currentTime: () -> Double?
    /// 剛按下的那一刻，用來讓新標記閃一下。
    let lastTapFlash: Double
    let reduceMotion: Bool

    @Binding var selectedIndex: Int?
    /// 使用者自己翻到的段落起點；nil 時跟著音樂走。
    @Binding var browseStart: Double?

    @State private var dragOrigin: Double?

    private static let detailHeight: CGFloat = 92
    private static let overviewHeight: CGFloat = 44
    /// 放大區左右留白，靠邊的標記才不會被切掉一半。
    private static let inset: CGFloat = 16

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { _ in
            let now = currentTime().map { min(max(0, $0), timeline.duration) }
            let start = windowStart(now: now)

            VStack(spacing: 6) {
                detail(now: now, start: start)
                overview(now: now, start: start)
                HStack {
                    Text(ClipInfo.clock(now ?? start))
                    Spacer()
                    if isPlaying, browseStart != nil {
                        Button("Follow music") { browseStart = nil }
                            .foregroundStyle(Palette.gold)
                    }
                    Spacer()
                    Text(ClipInfo.clock(timeline.duration))
                }
                .font(.serif(.caption))
                .monospacedDigit()
                .foregroundStyle(Palette.oldIvory)
            }
        }
    }

    private func windowStart(now: Double?) -> Double {
        if let browseStart { return timeline.clampedStart(browseStart) }
        return now.map(timeline.start(following:)) ?? 0
    }

    // MARK: - 放大區

    private func detail(now: Double?, start: Double) -> some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 2 * Self.inset)
            Canvas { context, size in
                drawDetail(context, size: size, now: now, start: start)
            }
            #if os(iOS)
            .overlay {
                TimelineTouch { x in
                    select(atX: x, width: width, start: start)
                } onPan: { translation in
                    let origin = dragOrigin ?? start
                    dragOrigin = origin
                    browseStart = timeline.clampedStart(origin - translation / width * timeline.span)
                } onPanEnd: {
                    dragOrigin = nil
                }
            }
            #endif
        }
        .frame(height: Self.detailHeight)
        .background(Palette.ebony.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel("Beat timeline")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to choose a beat.")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
    }

    private func select(atX x: CGFloat, width: CGFloat, start: Double) {
        let mark = timeline.nearestMark(to: start + (x - Self.inset) / width * timeline.span, tolerance: 22 / width * timeline.span)
        selectedIndex = mark?.index
        // 選好之後停在這一段，不要被音樂帶走。
        if mark != nil { browseStart = start }
    }

    private func drawDetail(_ context: GraphicsContext, size: CGSize, now: Double?, start: Double) {
        func x(_ time: Double) -> CGFloat { Self.inset + (time - start) / timeline.span * (size.width - 2 * Self.inset) }
        let baseline = size.height - 14
        let current = isPreviewing ? now.flatMap(timeline.currentMark(at:))?.index : nil

        context.fill(Path(CGRect(x: 0, y: baseline, width: size.width, height: 1)),
                     with: .color(Palette.nickel.opacity(0.35)))
        if let now {
            context.fill(Path(CGRect(x: 0, y: baseline, width: max(0, x(now)), height: 2)),
                         with: .color(Palette.saffron.opacity(0.7)))
        }

        var lastLabelX = -CGFloat.infinity
        // 選中和正在響的最後畫，才不會被擠在旁邊的拍蓋住。
        func isEmphasized(_ mark: StudioTimeline.Mark) -> Bool { mark.index == selectedIndex || mark.index == current }
        let visible = timeline.visibleMarks(from: start)
        let emphasizedX = visible.filter(isEmphasized).map { x($0.time) }
        for mark in visible.filter({ !isEmphasized($0) }) + visible.filter(isEmphasized) {
            let px = x(mark.time)
            let down = isDownbeat(mark.index)
            let isSelected = mark.index == selectedIndex
            let isCurrent = mark.index == current
            let emphasized = isSelected || isCurrent
            let color = isSelected ? Palette.horsehair : isCurrent ? Palette.saffron : down ? Palette.gold : Palette.oldIvory

            var radius: CGFloat = emphasized ? 9 : down ? 7 : 5
            if mark.index == timeline.marks.last?.index, !reduceMotion {
                radius += 6 * max(0, 1 - (AudioManager.now() - lastTapFlash) / 0.3)
            }
            let head = CGPoint(x: px, y: 36)
            context.fill(Path(CGRect(x: px - 1, y: head.y, width: 2, height: baseline - head.y)), with: .color(color))
            context.fill(Path(ellipseIn: CGRect(x: px - radius, y: head.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(color))
            // 一點受光，像鑲在木頭上的小釘。
            context.fill(Path(ellipseIn: CGRect(x: px - radius * 0.55, y: head.y - radius * 0.65, width: radius * 0.7, height: radius * 0.5)),
                         with: .color(.white.opacity(0.28)))
            if isSelected {
                context.stroke(Path(ellipseIn: CGRect(x: px - 13, y: head.y - 13, width: 26, height: 26)),
                               with: .color(Palette.saffron), lineWidth: 2)
            }

            // 拍子太密時略過擠在一起的編號，選中和正在響的一定標出來。
            let hasRoom = px - lastLabelX >= 20 && emphasizedX.allSatisfy { abs($0 - px) >= 20 }
            if emphasized || hasRoom {
                context.draw(Text("\(mark.index + 1)")
                    .font(.serif(size: 13, weight: emphasized ? .semibold : .regular))
                    .foregroundStyle(color), at: CGPoint(x: px, y: 11))
                lastLabelX = px
            }
        }

        if let now, now >= start, now <= start + timeline.span {
            context.fill(Path(CGRect(x: x(now) - 1, y: 0, width: 2, height: size.height)),
                         with: .color(Palette.horsehair))
        }
    }

    // MARK: - 整首

    private func overview(now: Double?, start: Double) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { context, size in
                func x(_ time: Double) -> CGFloat { time / max(0.001, timeline.duration) * size.width }
                let bar = CGRect(x: 0, y: size.height / 2 - 2, width: size.width, height: 4)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(Palette.horsehair.opacity(0.14)))
                if let now {
                    context.fill(Path(roundedRect: CGRect(x: 0, y: bar.minY, width: x(now), height: 4), cornerRadius: 2),
                                 with: .color(Palette.saffron))
                }
                for mark in timeline.marks {
                    let selected = mark.index == selectedIndex
                    let height: CGFloat = selected ? 22 : 12
                    context.fill(Path(CGRect(x: x(mark.time) - 0.75, y: (size.height - height) / 2, width: 1.5, height: height)),
                                 with: .color(selected ? Palette.horsehair : Palette.gold.opacity(0.8)))
                }
                let frame = CGRect(x: x(start), y: size.height / 2 - 14, width: x(timeline.span), height: 28)
                    .insetBy(dx: 1, dy: 0)
                context.stroke(Path(roundedRect: frame, cornerRadius: 7), with: .color(Palette.goldLight.opacity(0.75)), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                browseStart = timeline.start(centeredOn: point.x / width * timeline.duration)
            }
        }
        .frame(height: Self.overviewHeight)
        .accessibilityHidden(true)
    }

    // MARK: - 旁白

    private var accessibilityValue: String {
        guard let selectedIndex, let mark = timeline.mark(at: selectedIndex) else {
            return "\(timeline.marks.count) beats, none selected"
        }
        let time = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), mark.time)
        return "Beat \(selectedIndex + 1) of \(timeline.marks.count), \(time) seconds" + (isDownbeat(selectedIndex) ? ", downbeat" : "")
    }

    private func step(_ delta: Int) {
        guard !timeline.marks.isEmpty else { return }
        let next = selectedIndex.map { $0 + delta } ?? 0
        guard let mark = timeline.mark(at: next) else { return }
        selectedIndex = next
        browseStart = timeline.start(centeredOn: mark.time)
    }
}

#if os(iOS)
/// 放大區的觸控：點一下選拍、橫向拖曳翻段落，直向的留給整頁捲動。
/// SwiftUI 的 DragGesture 有時會連直向的也吃掉，所以用 UIKit 的手勢。
private struct TimelineTouch: UIViewRepresentable {
    let onTap: (CGFloat) -> Void
    let onPan: (CGFloat) -> Void
    let onPanEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped)))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.touch = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var touch: TimelineTouch

        init(_ touch: TimelineTouch) { self.touch = touch }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            touch.onTap(tap.location(in: tap.view).x)
        }

        @objc func panned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed: touch.onPan(pan.translation(in: pan.view).x)
            case .ended, .cancelled, .failed: touch.onPanEnd()
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
#endif
