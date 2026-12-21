import SwiftUI

/// 一部作品（例如德弗札克第九號〈新世界〉），底下分樂章，樂章底下是可以指揮的片段。
/// 片段對應到 App 裡的一個 `<id>.beats.json`（`Piece.id`）。
struct Work: Identifiable, Hashable {
    let id: String
    /// 作曲家，節目單上全大寫顯示。
    let composer: String
    /// 中文曲名，例如「新世界」。
    let title: String
    /// 編號與調性，例如 "Symphony No. 9 in E minor, Op. 95"。
    let catalogue: String
    /// 小卡用的短版，例如 "No. 9 · Op. 95"。
    let shortCatalogue: String
    let winding: Winding
    /// 卡片底色（琴盒絨布或弓根木頭）。
    let cloth: Color
    /// 演出單位；曲目 json 沒寫時用這個。
    let performer: String?
    let movements: [Movement]
}

struct Movement: Identifiable, Hashable {
    /// 羅馬數字，例如 "IV."。
    let numeral: String
    /// 義大利文速度標記，例如 "Allegro con fuoco"。
    let tempo: String
    /// 中文，例如「第四樂章」。
    let name: String
    let segments: [Segment]
    var id: String { numeral }
}

struct Segment: Identifiable, Hashable {
    /// 對應的 `Piece.id`。
    let pieceID: String
    /// 同一樂章有好幾段時的名字，例如「結尾」。只有一段就留空。
    let label: String?
    var id: String { pieceID }
}

/// 節目單：App 裡有哪些作品。沒有音檔的作品顯示「即將上演」。
enum Repertoire {
    static let ntuso = "National Taiwan University Symphony Orchestra"

    static let works: [Work] = [
        Work(id: "newworld", composer: "Dvořák", title: "New World",
             catalogue: "Symphony No. 9 in E minor, Op. 95", shortCatalogue: "No. 9 · Op. 95",
             winding: .newWorld, cloth: Palette.forest, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Adagio – Allegro molto", name: "1st Movement", segments: [
                    Segment(pieceID: "Dvorak-9-mov1-clip1", label: "Segment 1"),
                    Segment(pieceID: "Dvorak-9-mov1-clip2-end", label: "Ending"),
                ]),
                Movement(numeral: "II.", tempo: "Largo", name: "2nd Movement", segments: [
                    Segment(pieceID: "Dvorak-9-mov2-clip1", label: nil),
                ]),
                Movement(numeral: "IV.", tempo: "Allegro con fuoco", name: "4th Movement", segments: [
                    Segment(pieceID: "Dvorak-9-mov4-theEpicOne", label: nil),
                ]),
             ]),
        Work(id: "eroica", composer: "Beethoven", title: "Eroica",
             catalogue: "Symphony No. 3 in E-flat major, Op. 55", shortCatalogue: "No. 3 · Op. 55",
             winding: .eroica, cloth: Palette.frog, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Allegro con brio", name: "1st Movement", segments: [
                    Segment(pieceID: "B3-1", label: nil),
                ]),
                Movement(numeral: "II.", tempo: "Marcia funebre", name: "2nd Movement", segments: [
                    Segment(pieceID: "B3-fugue", label: "Fugue"),
                ]),
                Movement(numeral: "III.", tempo: "Scherzo", name: "3rd Movement", segments: [
                    Segment(pieceID: "B3-3movt", label: nil),
                ]),
                Movement(numeral: "IV.", tempo: "Finale", name: "4th Movement", segments: [
                    Segment(pieceID: "B3-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "pathetique", composer: "Tchaikovsky", title: "Pathétique",
             catalogue: "Symphony No. 6 in B minor, Op. 74", shortCatalogue: "No. 6 · Op. 74",
             winding: .pathetique, cloth: Palette.oxblood, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Adagio – Allegro non troppo", name: "1st Movement", segments: [
                    Segment(pieceID: "T6-madness", label: "Madness"),
                    Segment(pieceID: "T6-mercy", label: "Mercy"),
                ]),
                Movement(numeral: "IV.", tempo: "Adagio lamentoso", name: "4th Movement", segments: [
                    Segment(pieceID: "T6-sadness", label: "Sadness"),
                    Segment(pieceID: "T6-Despair", label: "Despair"),
                    Segment(pieceID: "T6-Dead", label: "Dead"),
                ]),
             ]),
        Work(id: "tannhauser", composer: "Wagner", title: "Tannhäuser",
             catalogue: "Overture, WWV 70", shortCatalogue: "Overture · WWV 70",
             winding: .tannhauser, cloth: Palette.pernambuco, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Andante maestoso – Allegro", name: "Overture", segments: [
                    Segment(pieceID: "W-Beggining", label: "Beginning"),
                    Segment(pieceID: "W-crazy", label: "Crazy"),
                    Segment(pieceID: "W-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "rach2", composer: "Rachmaninoff", title: "Rach 2",
             catalogue: "Piano Concerto No. 2 in C minor, Op. 18", shortCatalogue: "No. 2 · Op. 18",
             winding: .rach2, cloth: Palette.midnight, performer: "Chun-Chieh Yen, piano\n\(ntuso)",
             movements: [
                Movement(numeral: "I.", tempo: "Moderato", name: "1st Movement", segments: [
                    Segment(pieceID: "R2-movt1", label: "Theme"),
                    Segment(pieceID: "R2-movt1-high", label: "High"),
                ]),
                Movement(numeral: "II.", tempo: "Adagio sostenuto", name: "2nd Movement", segments: [
                    Segment(pieceID: "R2-movt2", label: nil),
                ]),
                Movement(numeral: "III.", tempo: "Allegro scherzando", name: "3rd Movement", segments: [
                    Segment(pieceID: "R2-movt3-entry", label: "Entry"),
                    Segment(pieceID: "R2-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "brahms4", composer: "Brahms", title: "Brahms 4",
             catalogue: "Symphony No. 4 in E minor, Op. 98", shortCatalogue: "No. 4 · Op. 98",
             winding: .eroica, cloth: Palette.forest, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Allegro non troppo", name: "1st Movement", segments: [
                    Segment(pieceID: "B4-1-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "midsummer", composer: "Mendelssohn", title: "A Midsummer Night’s Dream",
             catalogue: "Overture, Op. 21", shortCatalogue: "Overture · Op. 21",
             winding: .newWorld, cloth: Palette.midnight, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Allegro di molto", name: "Overture", segments: [
                    Segment(pieceID: "MD-clip", label: nil),
                ]),
             ]),
        Work(id: "romeoJuliet", composer: "Tchaikovsky", title: "Romeo and Juliet",
             catalogue: "Fantasy Overture, TH 42", shortCatalogue: "TH 42",
             winding: .pathetique, cloth: Palette.oxblood, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Allegro giusto", name: "Fantasy Overture", segments: [
                    Segment(pieceID: "TRJ-clip1", label: nil),
                ]),
             ]),
        Work(id: "overture1812", composer: "Tchaikovsky", title: "1812 Overture",
             catalogue: "Festival Overture, Op. 49", shortCatalogue: "Op. 49",
             winding: .tannhauser, cloth: Palette.pernambuco, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Overture", name: "Overture", segments: [
                    Segment(pieceID: "1812-clip1", label: nil),
                ]),
             ]),
        // 節拍器：沒有音樂，測試變速用；流程和樂曲完全一樣。
        Work(id: "tempotest", composer: "Metronome", title: "Tempo Beat Test",
             catalogue: "Click track in 4/4, no music", shortCatalogue: "4/4 · 100 BPM",
             winding: .eroica, cloth: Palette.frog, performer: "Metronome",
             movements: [
                Movement(numeral: "4/4", tempo: "100 BPM", name: "Metronome", segments: [
                    Segment(pieceID: ClickTrack.piece.id, label: nil),
                ]),
             ]),
    ]

    /// 一次演出：哪部作品、哪個樂章、哪一段。
    struct Program: Hashable {
        let work: Work
        let movement: Movement
        let segment: Segment

        /// 例如「第四樂章」或「第一樂章 · 結尾」。
        var movementTitle: String {
            segment.label.map { "\(movement.name) · \($0)" } ?? movement.name
        }
    }

    static func locate(_ pieceID: String) -> Program? {
        for work in works {
            for movement in work.movements {
                if let segment = movement.segments.first(where: { $0.pieceID == pieceID }) {
                    return Program(work: work, movement: movement, segment: segment)
                }
            }
        }
        return nil
    }

    /// 將作品分組，排除節拍器，並略過沒有對應音檔的作品。
    static func tapperLibrary(pieces: [String: Piece]) -> [(work: Work, pieces: [Piece])] {
        works.compactMap { work in
            let found = work.movements.flatMap(\.segments).compactMap { pieces[$0.pieceID] }
                .filter { $0.id != ClickTrack.piece.id }
            return found.isEmpty ? nil : (work, found)
        }
    }
}
