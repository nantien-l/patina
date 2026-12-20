/// 播放倍率從現在的速度滑到新速度的曲線：慢慢起步、慢慢停，不會突然跳過去。
nonisolated struct RateGlide: Equatable, Sendable {
    var from: Double
    var to: Double
    /// 開始的真實時間（`AudioManager.now()` 的時鐘）。
    var start: Double
    var duration: Double

    var end: Double { start + duration }

    /// 在真實時間 host 那一刻的倍率；時間到了就剛好是 `to`，不會超過。
    func rate(at host: Double) -> Double {
        guard duration > 0, host < end else { return to }
        let x = max(0, (host - start) / duration)
        return from + (to - from) * x * x * (3 - 2 * x)
    }
}
