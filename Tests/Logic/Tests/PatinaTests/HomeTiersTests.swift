import Foundation
import Testing
@testable import patina

/// 首頁分區、場地和片段長度。
struct HomeTiersTests {
    @Test func concertosGoToAdvancedAndEverythingElseToBasic() {
        let advanced = Set(Repertoire.works.filter(\.isConcerto).map(\.id))
        #expect(advanced == ["rach2", "rach3"])
        // 切換器的兩區剛好分完全部作品，不重複也不漏。
        for work in Repertoire.works {
            #expect(Tier.allCases.filter { $0.contains(work) }.count == 1)
        }
        #expect(Tier.advanced.contains(Repertoire.works.first { $0.id == "rach2" }!))
    }

    @Test func everyClipWithStemsIsInAConcerto() throws {
        for piece in try ClipsTests.pieces() where piece.concerto != nil {
            let work = try #require(Repertoire.locate(piece.id)?.work)
            #expect(work.isConcerto, "\(piece.id) has solo and orchestra stems but sits in \(work.id)")
        }
    }

    @Test func venuesHaveDistinctNamesAndSaneReverb() {
        #expect(Venue.allCases.count == 4)
        #expect(Set(Venue.allCases.map(\.name)).count == Venue.allCases.count)
        for venue in Venue.allCases {
            #expect((0...100).contains(venue.wetDryMix))
            #expect(!venue.blurb.isEmpty)
        }
        // 舊紀錄存的 rawValue 要讀得回來。
        #expect(Venue(rawValue: "concertHall") == .concertHall)
        #expect(Venue(rawValue: "cathedral") == .cathedral)
    }

    @Test func clockFormatsMinutesAndSeconds() {
        #expect(ClipInfo.clock(0) == "0:00")
        #expect(ClipInfo.clock(61.4) == "1:01")
        #expect(ClipInfo.clock(119.6) == "2:00")
    }

    @Test func barsCountFollowsTheBeatMap() {
        let piece = Piece(id: "x", title: "x", composer: "x", audioFile: "missing.m4a",
                          beatMap: BeatMap(beats: (0..<17).map { Double($0) * 0.5 }, beatsPerBar: 4))
        #expect(ClipInfo.bars(of: piece) == 5)
        #expect(ClipInfo.duration(of: piece) == 8)
    }
}
