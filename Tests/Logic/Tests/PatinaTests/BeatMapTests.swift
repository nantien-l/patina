import Foundation
import Testing
@testable import patina

struct BeatMapTests {
    /// 忽快忽慢的四拍。
    let map = BeatMap(beats: [1.0, 1.5, 2.1, 2.5, 3.0], beatsPerBar: 2, firstDownbeat: 1)

    @Test func interpolatesBetweenBeatsAndBack() {
        #expect(abs(map.time(atBeat: 1.5) - 1.8) < 1e-9)
        for beat in stride(from: -1.0, through: 6.0, by: 0.25) {
            #expect(abs(map.beat(atTime: map.time(atBeat: beat)) - beat) < 1e-9)
        }
    }

    @Test func numbersBarsAroundThePickup() {
        #expect(map.barAndBeat(ofBeat: 0) == (0, 2))
        #expect(map.barAndBeat(ofBeat: 1) == (1, 1))
        #expect(map.barAndBeat(ofBeat: 4) == (2, 2))
        #expect(map.isDownbeat(3))
        #expect(!map.isDownbeat(2))
    }

    @Test func findsTheNextBeat() {
        #expect(map.nextBeatIndex(atOrAfter: 1.51) == 1)
        #expect(map.nextBeatIndex(atOrAfter: 1.6) == 2)
        #expect(map.nextBeatIndex(atOrAfter: 9) == nil)
    }

    @Test func reportsBadMaps() {
        #expect(map.validate().isEmpty)
        #expect(BeatMap(beats: [1]).validate().count == 1)
        #expect(BeatMap(beats: [1, 1, 2]).validate().count == 1)
        #expect(BeatMap(beats: [1, 2], beatsPerBar: 0, firstDownbeat: 2, pickupStart: 1.5).validate().count == 3)
    }

    @Test func fillsInFieldsMissingFromJSON() throws {
        let map = try JSONDecoder().decode(BeatMap.self, from: Data(#"{"beats": [0, 1]}"#.utf8))
        #expect(map == BeatMap(beats: [0, 1], beatsPerBar: 4, firstDownbeat: 0))
    }
}
