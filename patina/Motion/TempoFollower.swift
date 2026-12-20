import Foundation

/// 變速的算式：每揮一下，算出樂團該用多快的倍率。只有數字、不碰音訊，所以可以單獨測試。
///
/// 1. 速度：你一下幾秒（平滑過，不會因為一下手抖就暴衝）→ 換算成播放倍率。
/// 2. 對齊：你比樂團早，樂團暫時再快一點追上你；比較晚，就稍微等你。
nonisolated struct TempoFollower: Sendable {
    static let rateRange: ClosedRange<Double> = 0.5...2.0

    /// 你一下幾秒（平滑後的估計）。
    private(set) var gap: Double
    /// 目前的播放倍率。
    private(set) var rate: Double
    /// 上一下的誤差，用來判斷這一下是超前還是落後。
    private var lastOffset: Double?
    /// 突然改變、還沒採用的間隔；接下來也是這樣，才是真的換速度。
    private var doubtful: (gap: Double, count: Int)?
    /// 剛剛直接換速度之前的間隔；萬一判斷錯了，下一下就能換回來。
    private var gapBeforeJump: Double?
    /// 上一下比估計慢（+1）、快（−1）或差不多（0）。
    private var trend = 0
    /// 這一下比之前的速度快，正在加速。
    private var speedingUp = false
    /// 這一下確認你換了速度，目標直接設成你的速度。
    private var jumped = false

    init(gap: Double, rate: Double) {
        self.gap = gap
        self.rate = min(max(rate, Self.rateRange.lowerBound), Self.rateRange.upperBound)
    }

    /// 樂團要花幾秒滑到新倍率：平常的小調整約半拍，突然換速度約一拍多，聽起來才不突兀。
    var glideSeconds: Double {
        jumped ? min(max(gap * 1.2, 0.4), 1.2) : gap * 0.5
    }

    /// 比較最近的拍點時，超前超過半拍會被看成「落後下一拍」，樂團就會反過來放慢。
    /// 所以接近半拍、方向又突然相反時，沿用上一下的方向。
    /// - period: 樂團現在一下幾秒。
    mutating func resolveOffset(_ nearest: Double, period: Double) -> Double {
        var offset = nearest
        if let last = lastOffset, last * nearest < 0, abs(last) > period * 0.25, abs(nearest) > period * 0.25 {
            offset += nearest > 0 ? -period : period
        }
        lastOffset = offset
        return offset
    }

    /// 用這一下和上一下的間隔更新你的速度；回傳 false 代表這個間隔先不採用。
    mutating func measure(gap measured: Double) -> Bool {
        jumped = false
        // 停下來很久才又揮：只當作新的起點。本來就揮得很慢（例如 Largo）時，上限跟著放寬。
        guard measured < max(2.5, gap * 1.6) else {
            doubtful = nil
            return false
        }
        let ratio = measured / gap
        // 揮很快（超過 120 BPM）時，加速中漏抓一下，間隔只會變成 1.2–1.6 倍，所以門檻要低一點。
        let isLong = ratio > (gap < 0.5 ? 1.2 : 1.6)
        let isShort = ratio < 0.6
        if isLong || isShort { return confirmJump(to: measured, isLong: isLong) }
        doubtful = nil
        gapBeforeJump = nil

        speedingUp = ratio < 0.97
        // 平滑：新的速度只採用 40%；連續兩下都往同一邊偏，代表你真的在變速，採用 70%。
        let direction = ratio > 1.08 ? 1 : ratio < 0.92 ? -1 : 0
        gap += (direction != 0 && direction == trend ? 0.7 : 0.4) * (measured - gap)
        trend = direction
        return true
    }

    /// 間隔突然差很多：只有一下可能是漏抓或多抓，連續發生就是你真的換速度了，直接換過去。
    /// 變慢要連續兩下，變快要連續三下（揮完的反彈比較容易被多算）。
    private mutating func confirmJump(to measured: Double, isLong: Bool) -> Bool {
        if !isLong, let before = gapBeforeJump, abs(measured - before) < before * 0.2 {
            // 剛才其實是連續漏抓，馬上換回原來的速度。
            return jump(to: measured, from: nil)
        }
        var count = 1
        if let last = doubtful, isLong == (last.gap > gap) {
            // 逐漸慢下來時會一下比一下長，所以變長不用和上一下一樣。
            let change = measured / last.gap
            if change > 0.85, change < (isLong ? 1.6 : 1.15) { count = last.count + 1 }
        }
        doubtful = (measured, count)
        guard count >= (isLong ? 2 : 3) else { return false }
        return jump(to: measured, from: isLong ? gap : nil)
    }

    private mutating func jump(to measured: Double, from before: Double?) -> Bool {
        speedingUp = measured < gap
        trend = speedingUp ? -1 : 1
        gap = measured
        gapBeforeJump = before
        doubtful = nil
        lastOffset = nil
        jumped = true
        return true
    }

    /// 把樂團的倍率往你靠。
    /// - recordedGap: 錄音在這個位置，你的一下原本是幾秒。
    mutating func follow(recordedGap: Double, offset: Double?) {
        let yours = recordedGap / gap
        if jumped {
            rate = min(max(yours, Self.rateRange.lowerBound), Self.rateRange.upperBound)
            return
        }
        var target = yours
        if let offset {
            let correction = min(max(1 - 0.3 * offset / gap, 0.85), 1.15)
            // 你正在加速、還比樂團快（或已經到樂團的上限）時，不因為對齊而放慢。
            let outrunning = (speedingUp && yours > rate) || yours >= Self.rateRange.upperBound * 0.98
            target *= outrunning ? max(correction, 1) : correction
        }
        target = min(max(target, Self.rateRange.lowerBound), Self.rateRange.upperBound)
        // 往目標靠 60%，聽起來是「追上來」而不是「跳過去」。
        rate += 0.6 * (target - rate)
    }
}
