import Foundation
import Testing
@testable import patina

/// 強弱：揮大聲大、揮小聲小，而且變化是平滑的。
struct DynamicsFollowerTests {
    func calibrated(_ size: Double = 0.2) -> DynamicsFollower {
        var d = DynamicsFollower()
        d.calibrate(with: [size, size, size])
        return d
    }

    @Test func startsAtMezzoUntilCalibrated() {
        var d = DynamicsFollower()
        #expect(d.decibels == DynamicsFollower.mezzoDecibels)
        // 沒有預備拍（揮下去就進來）：最先三下建立基準，音量先不動。
        for size in [0.1, 0.4, 0.2] {
            let changed = d.measure(amplitude: size)
            #expect(!changed)
        }
        #expect(d.reference == 0.2)
        #expect(d.decibels == DynamicsFollower.mezzoDecibels)
    }

    @Test func sameSizeStaysMezzo() {
        var d = calibrated()
        for _ in 0..<8 { d.measure(amplitude: 0.2) }
        #expect(abs(d.decibels - DynamicsFollower.mezzoDecibels) < 0.01)
    }

    @Test func biggerIsLouderSmallerIsSofter() {
        var loud = calibrated(), soft = calibrated()
        for _ in 0..<8 {
            loud.measure(amplitude: 0.4)
            soft.measure(amplitude: 0.1)
        }
        #expect(loud.volume > DynamicsFollower.volume(forDecibels: DynamicsFollower.mezzoDecibels))
        #expect(soft.volume < DynamicsFollower.volume(forDecibels: DynamicsFollower.mezzoDecibels))
        #expect(loud.volume <= 1)
        #expect(soft.decibels >= DynamicsFollower.decibelRange.lowerBound)
    }

    @Test func crescendoIsGradual() {
        var d = calibrated()
        var last = d.decibels
        var steps: [Double] = []
        for _ in 0..<6 {
            d.measure(amplitude: 0.35)
            steps.append(d.decibels - last)
            last = d.decibels
        }
        // 每一下都更大聲，但越來越接近目標，不會一下跳到底。
        #expect(steps.allSatisfy { $0 > 0 })
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 > $1 })
        #expect(steps[0] < DynamicsFollower.decibels(forRatio: 0.35 / 0.2) - DynamicsFollower.mezzoDecibels)
    }

    @Test func oneShakyBeatDoesNotJump() {
        var d = calibrated()
        d.measure(amplitude: 2.0) // 突然一下很大
        let afterSpike = d.decibels
        d.measure(amplitude: 0.2)
        #expect(afterSpike - DynamicsFollower.mezzoDecibels <= 3.01)
        #expect(d.decibels < afterSpike)
    }

    @Test func ignoresInvalidAmplitudes() {
        var d = calibrated()
        let zero = d.measure(amplitude: 0)
        let nan = d.measure(amplitude: .nan)
        #expect(!zero && !nan)
        #expect(d.decibels == DynamicsFollower.mezzoDecibels)
    }
}
