import Foundation

/// 響度正規化：每段錄音原本大小聲差很多（最小聲的比最大聲的小 20 dB），
/// 這裡算出每段該推大（或壓小）幾 dB，讓所有片段聽起來差不多大聲。
/// 推大後最大聲的地方交給 `AudioManager` 的限幅器接住，不會破音。
/// 揮拍控制大小聲（`DynamicsFollower`）是在這之上再調，不受影響。
nonisolated enum Loudness {
    /// 目標響度（LUFS）：和串流平台的一般音樂差不多大聲。
    static let target = -14.0
    /// 最多推大幾 dB（很安靜的片段也不要推到全是雜音）。
    static let maxBoost = 16.0
    /// 最多壓小幾 dB。
    static let maxCut = 6.0

    /// 這個音檔要加幾 dB；沒量過的（例如測試用的節拍器）是 0。
    static func gain(forFile name: String) -> Double {
        guard let m = measured[name] else { return 0 }
        return min(max(target - m.lufs, -maxCut), maxBoost)
    }
}
