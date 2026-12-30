import Foundation

/// 進度條的計算：拍點在哪裡、放大區看哪一段、點到的是哪一拍。
nonisolated struct StudioTimeline: Equatable, Sendable {
    struct Mark: Equatable, Sendable {
        /// 在 `StudioDraft.taps` 裡的位置。
        let index: Int
        let time: Double
    }

    /// 放大區一次看幾秒。
    static let window = 8.0
    /// 播放位置停在放大區的幾分之幾：左邊留給剛按的拍，右邊看得到接下來的拍。
    static let playheadFraction = 0.65

    let marks: [Mark]
    let duration: Double

    /// 錄製時用原始時間，標記才會落在按下的那一刻；其他時候套用平移，和試聽的聲音對齊。
    init(draft: StudioDraft, duration: Double, isRecording: Bool) {
        self.duration = duration
        marks = isRecording
            ? draft.taps.enumerated().map { Mark(index: $0.offset, time: $0.element) }
            : draft.shiftedMarks(duration: duration)
    }

    var span: Double { max(0.001, min(Self.window, duration)) }

    func clampedStart(_ start: Double) -> Double {
        guard start.isFinite else { return 0 }
        return min(max(0, start), max(0, duration - span))
    }

    func start(following time: Double) -> Double {
        clampedStart(time - span * Self.playheadFraction)
    }

    func start(centeredOn time: Double) -> Double {
        clampedStart(time - span / 2)
    }

    func visibleMarks(from start: Double) -> [Mark] {
        marks.filter { $0.time >= start && $0.time <= start + span }
    }

    /// 離這個時間最近的拍；超過 tolerance 就當作點在空白處。
    func nearestMark(to time: Double, tolerance: Double) -> Mark? {
        guard let mark = marks.min(by: { abs($0.time - time) < abs($1.time - time) }),
              abs(mark.time - time) <= tolerance else { return nil }
        return mark
    }

    /// 這個時間正響到哪一拍；第一拍之前是 nil。
    func currentMark(at time: Double) -> Mark? {
        marks.last { $0.time <= time }
    }

    func mark(at index: Int) -> Mark? {
        marks.first { $0.index == index }
    }
}
