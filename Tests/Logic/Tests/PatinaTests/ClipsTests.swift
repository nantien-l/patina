import AVFoundation
import Foundation
import Testing
@testable import patina

/// App 裡真正附的片段：json、音檔和節目單要對得起來。
struct ClipsTests {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../../patina/Clips").standardizedFileURL

    static func pieces() throws -> [Piece] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(PieceLibrary.fileSuffix) }
            .map { try JSONDecoder().decode(Piece.self, from: Data(contentsOf: $0)) }
    }

    @Test func everyClipHasValidBeatsInsideItsRecording() throws {
        let pieces = try Self.pieces()
        #expect(!pieces.isEmpty)
        for piece in pieces {
            #expect(piece.beatMap.validate().isEmpty, "\(piece.id)")
            let file = try AVAudioFile(forReading: Self.folder.appending(path: piece.audioFile))
            let seconds = Double(file.length) / file.processingFormat.sampleRate
            #expect(try #require(piece.beatMap.beats.last) <= seconds, "\(piece.id)")
        }
    }

    @Test func everySegmentOnTheProgrammeHasAClip() throws {
        let ids = Set(try Self.pieces().map(\.id) + [ClickTrack.piece.id])
        for work in Repertoire.works {
            for segment in work.movements.flatMap(\.segments) {
                #expect(ids.contains(segment.pieceID), "\(work.title): \(segment.pieceID)")
                #expect(Repertoire.locate(segment.pieceID)?.work.id == work.id)
            }
        }
    }

    @Test func brahmsEndingUsesIndividualBeats() throws {
        let pieces = try Self.pieces()
        let piece = try #require(pieces.first { $0.id == "B4-1-ending" })
        
        #expect(piece.beatMap.beats.count == 168)
        #expect(piece.beatMap.beatsPerBar == 2)
        #expect(piece.beatMap.swingsPerBeat == 1)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.unsuitable.contains(piece.id))
    }

    @Test func midsummerUsesIndividualBeats() throws {
        let pieces = try Self.pieces()
        let piece = try #require(pieces.first { $0.id == "MD-clip" })
        
        #expect(piece.beatMap.beats.count == 121)
        #expect(piece.beatMap.beatsPerBar == 2)
        #expect(piece.beatMap.swingsPerBeat == 1)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.unsuitable.contains(piece.id))
    }

    @Test func overture1812UsesIndividualBeats() throws {
        let pieces = try Self.pieces()
        let piece = try #require(pieces.first { $0.id == "1812-clip1" })
        
        #expect(piece.beatMap.beats.count == 127)
        #expect(piece.beatMap.beats[0] == 0.33)
        #expect(piece.beatMap.beatsPerBar == 4)
        #expect(piece.beatMap.swingsPerBeat == 1)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.unsuitable.contains(piece.id))
    }

    @Test func romeoAndJulietUsesBarDownbeats() throws {
        let pieces = try Self.pieces()
        let piece = try #require(pieces.first { $0.id == "TRJ-clip1" })
        
        #expect(piece.beatMap.beats.count == 15)
        #expect(piece.beatMap.beatsPerBar == 1)
        #expect(piece.beatMap.swingsPerBeat == 2)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.meter(for: piece) == 2)
        #expect(!DownbeatMeter.unsuitable.contains(piece.id))
        
        let round = DownbeatRound(map: piece.beatMap, meter: DownbeatMeter.meter(for: piece))
        #expect(round.barCount >= 8)
    }

    @Test func newWorksAreSelectableInBeatTapper() throws {
        let pieces = try Self.pieces()
        let pieceDict = Dictionary(pieces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var allPiecesDict = pieceDict
        allPiecesDict[ClickTrack.piece.id] = ClickTrack.piece
        
        let library = Repertoire.tapperLibrary(pieces: allPiecesDict)
        
        let expectedWorks = [
            ("brahms4", "B4-1-ending"),
            ("midsummer", "MD-clip"),
            ("romeoJuliet", "TRJ-clip1"),
            ("overture1812", "1812-clip1")
        ]
        
        for (workID, pieceID) in expectedWorks {
            let group = try #require(library.first { $0.work.id == workID })
            #expect(group.pieces.count == 1)
            let piece = try #require(group.pieces.first)
            #expect(piece.id == pieceID)
            #expect(!piece.isPlaceholder)
            #expect(piece.performer == Repertoire.ntuso)
            #expect(group.work.performer == Repertoire.ntuso)
            
            let located = Repertoire.locate(pieceID)
            #expect(located?.work.id == workID)
            #expect(located?.movement.tempo.trimmingCharacters(in: .whitespaces).isEmpty == false)
        }
        
        #expect(library.first { $0.work.id == "tempotest" } == nil)
    }
}
