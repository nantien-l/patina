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
}
