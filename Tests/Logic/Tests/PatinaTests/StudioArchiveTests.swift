import SwiftData
import Testing
import Foundation
@testable import patina

@Suite("Studio Archive Tests") struct StudioArchiveTests {
    func makeContainer() throws -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(for: PerformanceEntry.self, configurations: config)
    }

    @Test func testStudioPieceSnapshot() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        
        let id = StudioTrack.makeID()
        let piece = Piece(id: id, title: "My Great Piece", composer: "Me", audioFile: "test.m4a", beatMap: .constant(bpm: 120, duration: 60))
        let log = PerformanceLog(pieceID: id, startedAt: Date(), duration: 60, beats: [], tempo: [], motion: [], attitude: [], events: [])
        
        Archive.save(log, venue: .concertHall, in: context, studioPiece: piece)
        
        let entry = try context.fetch(FetchDescriptor<PerformanceEntry>()).first!
        #expect(entry.displayTitle == "My Great Piece")
        #expect(entry.displayComposer == "Me")
    }

    @Test func testStudioPieceRenamed() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        
        let id = StudioTrack.makeID()
        let piece = Piece(id: id, title: "Old Title", composer: "Me", audioFile: "test.m4a", beatMap: .constant(bpm: 120, duration: 60))
        let log = PerformanceLog(pieceID: id, startedAt: Date(), duration: 60, beats: [], tempo: [], motion: [], attitude: [], events: [])
        
        Archive.save(log, venue: .concertHall, in: context, studioPiece: piece)
        
        // Piece is renamed in AppModel, but PerformanceEntry should keep the snapshot.
        let entry = try context.fetch(FetchDescriptor<PerformanceEntry>()).first!
        #expect(entry.displayTitle == "Old Title")
    }

    @Test func testStudioPieceNoSnapshot() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        
        // Save without studioPiece
        let id = StudioTrack.makeID()
        let log = PerformanceLog(pieceID: id, startedAt: Date(), duration: 60, beats: [], tempo: [], motion: [], attitude: [], events: [])
        Archive.save(log, venue: .concertHall, in: context, studioPiece: nil)
        
        let entry = try context.fetch(FetchDescriptor<PerformanceEntry>()).first!
        #expect(entry.displayTitle == "My recording")
    }

    @Test func testUnknownID() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        
        let log = PerformanceLog(pieceID: "unknown-123", startedAt: Date(), duration: 60, beats: [], tempo: [], motion: [], attitude: [], events: [])
        Archive.save(log, venue: .concertHall, in: context, studioPiece: nil)
        
        let entry = try context.fetch(FetchDescriptor<PerformanceEntry>()).first!
        #expect(entry.displayTitle == "unknown-123")
    }

    @Test func testBuiltInPiece() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        
        // Use a known built-in piece ID (from Repertoire)
        let pieceID = "D9-1-intro"
        let log = PerformanceLog(pieceID: pieceID, startedAt: Date(), duration: 60, beats: [], tempo: [], motion: [], attitude: [], events: [])
        
        Archive.save(log, venue: .concertHall, in: context, studioPiece: nil)
        
        let entry = try context.fetch(FetchDescriptor<PerformanceEntry>()).first!
        // Should use Repertoire.locate(pieceID)
        #expect(!entry.displayTitle.isEmpty)
        #expect(entry.displayTitle != pieceID)
    }
}
