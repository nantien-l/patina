import AVFoundation
import Foundation
import Testing
@testable import patina

/// 節拍器曲目：拍點地圖和合成出來的聲音要對得起來。
struct ClickTrackTests {
    let map = ClickTrack.piece.beatMap

    @Test func mapIsSteadyFourFour() {
        #expect(map.validate().isEmpty)
        #expect(map.beatsPerBar == 4)
        #expect(map.swingsPerBeat == 1)
        #expect(map.pickupStart == nil)
        #expect(map.isDownbeat(0) && !map.isDownbeat(1) && map.isDownbeat(4))
        for beat in [0.0, 1, 300, Double(map.lastBeatIndex)] {
            #expect(abs(map.recordedBPM(atBeat: beat) - 100) < 1e-6)
        }
    }

    @Test func isListedWithTheOtherPieces() {
        #expect(PieceLibrary.loadAll().contains(ClickTrack.piece))
    }

    @Test func everyBeatHasAClickAndNothingSoundsBetween() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try #require(ClickTrack.audioURL(in: folder))

        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                   frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0],
                                          count: Int(buffer.frameLength))
        #expect(abs(Double(samples.count) / rate - 360.5) < 0.001)

        func peak(_ from: Double, _ to: Double) -> Float {
            samples[Int(from * rate)..<min(Int(to * rate), samples.count)].reduce(0) { max($0, abs($1)) }
        }
        #expect(peak(0, map.beats[0] - 0.001) == 0)
        var bad: [Int] = []
        for (i, t) in map.beats.enumerated() {
            let click = peak(t, t + 0.01)
            let loudEnough = map.isDownbeat(i) ? click > 0.65 : (click > 0.4 && click < 0.6)
            if !loudEnough || peak(t + 0.06, t + 0.59) != 0 { bad.append(i) }
        }
        #expect(bad.isEmpty)
    }

    @Test func rebuildsAnIncompleteFileButKeepsAGoodOne() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try #require(ClickTrack.audioURL(in: folder))
        func created() throws -> Date? {
            try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        }
        let first = try created()
        #expect(ClickTrack.audioURL(in: folder) == url)
        #expect(try created() == first)
        try Data("broken".utf8).write(to: url)
        _ = ClickTrack.audioURL(in: folder)
        #expect(try AVAudioFile(forReading: url).length > 0)
    }
}
