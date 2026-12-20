import Foundation

/// 強弱的算式：揮得越大，樂團越大聲；揮得越小，越小聲。只有數字、不碰音訊，所以可以單獨測試。
///
/// - 基準：最先揮的幾下（通常就是預備拍）的幅度當作「中強（mf）」。
///   之後每一下和基準比：大一倍就大聲約 8 dB，小一半就小聲約 8 dB。
/// - 平滑：每一下只往新的音量靠一半，單獨一下手抖不會忽大忽小；
///   連續幾下都揮大，才會一路漸強上去，像真的樂團跟著指揮漸強。
/// - 不揮的時候音量維持不變。
nonisolated struct DynamicsFollower: Sendable {
    /// 中強的音量（dB）。留一點空間給漸強。
    static let mezzoDecibels = -6.0
    /// 最小聲到最大聲（dB）。0 dB = 錄音原本的音量。
    static let decibelRange: ClosedRange<Double> = -22...0
    /// 幅度大一倍（或小一半）時，音量差幾 dB。
    static let decibelsPerDoubling = 8.0
    /// 每一下往新音量靠多少（0–1）。
    static let smoothing = 0.5
    /// 用最先幾下建立基準。
    static let calibrationBeats = 3

    /// 「中強」的揮拍幅度；還沒建立時是 nil，音量停在中強。
    private(set) var reference: Double?
    /// 目前的目標音量（dB）。
    private(set) var decibels = DynamicsFollower.mezzoDecibels
    private var calibration: [Double] = []

    init() {}

    /// 用預備拍的幅度建立基準（不改變音量）。
    mutating func calibrate(with amplitudes: [Double]) {
        for amplitude in amplitudes where reference == nil { collect(amplitude) }
    }

    /// 演奏中的一下。回傳 true 代表音量目標改變了。
    @discardableResult
    mutating func measure(amplitude: Double) -> Bool {
        guard amplitude.isFinite, amplitude > 0 else { return false }
        guard let reference else {
            collect(amplitude)
            return false
        }
        let raw = Self.decibels(forRatio: amplitude / reference)
        let next = decibels + Self.smoothing * (raw - decibels)
        let changed = abs(next - decibels) > 0.05
        decibels = next
        return changed
    }

    /// 音量倍率（0–1），給播放器用。
    var volume: Double { Self.volume(forDecibels: decibels) }

    static func decibels(forRatio ratio: Double) -> Double {
        let db = mezzoDecibels + decibelsPerDoubling * log2(max(ratio, 1e-6))
        return min(max(db, decibelRange.lowerBound), decibelRange.upperBound)
    }

    static func volume(forDecibels db: Double) -> Double { pow(10, db / 20) }

    private mutating func collect(_ amplitude: Double) {
        guard amplitude.isFinite, amplitude > 0 else { return }
        calibration.append(amplitude)
        guard calibration.count >= Self.calibrationBeats else { return }
        let sorted = calibration.sorted()
        reference = sorted[sorted.count / 2]
    }
}
