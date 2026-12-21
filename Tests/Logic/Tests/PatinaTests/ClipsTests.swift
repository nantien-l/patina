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
        let piece = try #require(pieces.first { $0.id == "MD-fairies" })
        
        #expect(piece.beatMap.beats.count == 121)
        #expect(piece.beatMap.beatsPerBar == 2)
        #expect(piece.beatMap.swingsPerBeat == 1)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.unsuitable.contains(piece.id))
    }

    @Test func overture1812UsesIndividualBeats() throws {
        let pieces = try Self.pieces()
        let piece = try #require(pieces.first { $0.id == "1812-opening" })
        
        #expect(piece.beatMap.beats.count == 127)
        #expect(piece.beatMap.beats[0] == 0.33)
        #expect(piece.beatMap.beatsPerBar == 4)
        #expect(piece.beatMap.swingsPerBeat == 1)
        #expect(piece.performer == "National Taiwan University Symphony Orchestra")
        #expect(DownbeatMeter.unsuitable.contains(piece.id))
    }

    @Test func romeoAndJulietUsesLntsFourClips() throws {
        let ids = ["TRJ-first-attempt", "TRJ-ultra-hard", "TRJ-epic", "TRJ-struggle"]
        let work = try #require(Repertoire.works.first { $0.id == "romeoJuliet" })
        #expect(work.movements.flatMap(\.segments).map(\.pieceID) == ids)
        let pieces = try Self.pieces()
        for id in ids {
            let piece = try #require(pieces.first { $0.id == id })
            #expect(piece.performer == Repertoire.ntuso)
            #expect(DownbeatMeter.unsuitable.contains(id), "每一拍一點的初稿，不考第一拍")
        }
        #expect(!pieces.contains { $0.id == "TRJ-clip1" })
    }

    @Test func everyWorkIsSelectableInBeatTapper() throws {
        var pieces = Dictionary(try Self.pieces().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        pieces[ClickTrack.piece.id] = ClickTrack.piece
        let library = Repertoire.tapperLibrary(pieces: pieces)
        for work in Repertoire.works where work.id != "tempotest" {
            let group = try #require(library.first { $0.work.id == work.id })
            #expect(group.pieces.map(\.id) == work.movements.flatMap(\.segments).map(\.pieceID))
        }
        #expect(library.first { $0.work.id == "tempotest" } == nil)
    }

    /// 片段代號統一成「作品-樂章-名稱」（序曲沒有樂章），每段都有名字。
    @Test func clipNamesFollowOneFormat() throws {
        let pattern = try Regex("(D9|B3|T6|R2|R3|B4)-[1-4]-[a-z]+(-[a-z]+)*|(W|MD|TRJ|1812)-[a-z]+(-[a-z]+)*")
        for work in Repertoire.works where work.id != "tempotest" {
            for segment in work.movements.flatMap(\.segments) {
                #expect(segment.pieceID.wholeMatch(of: pattern) != nil, "\(segment.pieceID)")
                #expect(segment.label?.isEmpty == false, "\(segment.pieceID)")
            }
        }
        for piece in try Self.pieces() {
            #expect(piece.audioFile == "\(piece.id).m4a")
        }
    }

    /// 協奏曲：兩軌都在、和原檔一樣長，樂團進來的拍在地圖裡。
    @Test func concertoClipsHaveMatchingStems() throws {
        let concertos = try Self.pieces().filter { $0.concerto != nil }
        #expect(Set(concertos.map(\.id)).isSuperset(of: ["R2-1-opening", "R2-1-theme", "R3-1-opening"]))
        for piece in concertos {
            let stems = try #require(piece.concerto)
            let mix = try AVAudioFile(forReading: Self.folder.appending(path: piece.audioFile))
            for name in stems.files {
                let stem = try AVAudioFile(forReading: Self.folder.appending(path: name))
                let gap = abs(Double(stem.length) / stem.processingFormat.sampleRate - Double(mix.length) / mix.processingFormat.sampleRate)
                #expect(gap < 0.1, "\(name) 和 \(piece.audioFile) 長度差 \(gap) 秒")
            }
            #expect(stems.orchestraEntry >= 0 && stems.orchestraEntry < piece.beatMap.count, "\(piece.id)")
        }
        // 拉二開頭：鋼琴先獨奏，樂團 30 秒左右才進來。
        let opening = try #require(concertos.first { $0.id == "R2-1-opening" })
        let entry = opening.beatMap.beats[try #require(opening.concerto?.orchestraEntry)]
        #expect(entry > 28 && entry < 33)
    }

    /// 兩軌不是獨立的曲目，不會被當成「尚未標拍點」的音檔列出來。
    @Test func stemsAreNotListedAsPieces() throws {
        let concerto = Concerto(soloist: "Piano", soloFile: "X-solo.m4a", orchestraFile: "X-orch.m4a", orchestraEntry: 3)
        let piece = Piece(id: "X", title: "X", composer: "X", audioFile: "X.m4a",
                          beatMap: BeatMap(beats: [0, 1, 2, 3, 4]), concerto: concerto)
        let decoded = try JSONDecoder().decode(Piece.self, from: Data(piece.jsonString().utf8))
        #expect(decoded.concerto == concerto)
        let bare = try JSONDecoder().decode(Concerto.self, from: Data(#"{"soloist":"Violin","soloFile":"a","orchestraFile":"b"}"#.utf8))
        #expect(bare.orchestraEntry == 0)
    }

    @Test func oldClipNamesStillFindTheirPiece() throws {
        let ids = Set(try Self.pieces().map(\.id))
        for (old, new) in Repertoire.renamedIDs {
            #expect(ids.contains(new), "\(old) → \(new)")
            #expect(Repertoire.locate(old)?.segment.pieceID == new)
        }
        #expect(Repertoire.currentID("T6-Despair") == "T6-4-despair")
    }

    @Test func savedTapsMoveToTheNewNames() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = TapStore(folder: folder)
        let map = BeatMap(beats: [1, 2, 3], beatsPerBar: 1)
        try store.save(["T6-Despair": Piece(id: "T6-Despair", title: "悲愴", composer: "柴可夫斯基",
                                            audioFile: "T6-Despair.m4a", beatMap: map)])
        let piece = try #require(store.load()["T6-4-despair"])
        #expect(piece.audioFile == "T6-4-despair.m4a")
        #expect(piece.beatMap.beats == [1, 2, 3])
    }
}
