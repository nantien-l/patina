import Foundation
import Testing
@testable import patina

struct TapStoreTests {
    private let original = BeatMap(beats: [1, 3, 5, 7], beatsPerBar: 1, pickupStart: 0.5, swingsPerBeat: 2)

    @Test func keepsPickupAndSwingsWhenTappedTheSameWay() {
        let map = original.retapped(beats: [1.1, 3.0, 5.1, 7.0], beatsPerBar: 1, firstDownbeat: 0)
        #expect(map.pickupStart == 0.5)
        #expect(map.swingsPerBeat == 2)
        #expect(map.validate().isEmpty)
    }

    @Test func dropsSwingsWhenTheDensityChanges() {
        let perBeat = BeatMap(beats: [1, 2, 3, 4, 5, 6, 7], beatsPerBar: 1, swingsPerBeat: 1)
        #expect(perBeat.retapped(beats: [1, 4, 7], beatsPerBar: 1, firstDownbeat: 0).swingsPerBeat == nil)
    }

    @Test func dropsPickupAfterTheFirstTap() {
        let map = original.retapped(beats: [0.2, 2.2, 4.2], beatsPerBar: 1, firstDownbeat: 0)
        #expect(map.pickupStart == nil)
        #expect(map.validate().isEmpty)
    }

    @Test func savesSeveralPiecesInOneFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = TapStore(folder: folder)
        #expect(store.load().isEmpty)
        let pieces = ["a", "b"].map { Piece(id: $0, title: $0, composer: "—", audioFile: "\($0).m4a", beatMap: original) }
        let url = try store.save(Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, $0) }))
        #expect(store.load() == ["a": pieces[0], "b": pieces[1]])
        #expect(try JSONDecoder().decode([Piece].self, from: Data(contentsOf: url)).map(\.id) == ["a", "b"])
    }
}
