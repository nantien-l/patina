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

    /// 協奏曲：首頁放在 Advanced 區，因為要跟上不等你的獨奏家。
    var isConcerto: Bool { catalogue.contains("Concerto") }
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
                    Segment(pieceID: "D9-1-intro", label: "Introduction"),
                    Segment(pieceID: "D9-1-ending", label: "Ending"),
                ]),
                Movement(numeral: "II.", tempo: "Largo", name: "2nd Movement", segments: [
                    Segment(pieceID: "D9-2-theme", label: "Theme"),
                ]),
                Movement(numeral: "IV.", tempo: "Allegro con fuoco", name: "4th Movement", segments: [
                    Segment(pieceID: "D9-4-epic", label: "Epic"),
                ]),
             ]),
        Work(id: "eroica", composer: "Beethoven", title: "Eroica",
             catalogue: "Symphony No. 3 in E-flat major, Op. 55", shortCatalogue: "No. 3 · Op. 55",
             winding: .eroica, cloth: Palette.frog, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Allegro con brio", name: "1st Movement", segments: [
                    Segment(pieceID: "B3-1-opening", label: "Opening"),
                ]),
                Movement(numeral: "II.", tempo: "Marcia funebre", name: "2nd Movement", segments: [
                    Segment(pieceID: "B3-2-fugue", label: "Fugue"),
                ]),
                Movement(numeral: "III.", tempo: "Scherzo", name: "3rd Movement", segments: [
                    Segment(pieceID: "B3-3-scherzo", label: "Scherzo"),
                ]),
                Movement(numeral: "IV.", tempo: "Finale", name: "4th Movement", segments: [
                    Segment(pieceID: "B3-4-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "pathetique", composer: "Tchaikovsky", title: "Pathétique",
             catalogue: "Symphony No. 6 in B minor, Op. 74", shortCatalogue: "No. 6 · Op. 74",
             winding: .pathetique, cloth: Palette.oxblood, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Adagio – Allegro non troppo", name: "1st Movement", segments: [
                    Segment(pieceID: "T6-1-madness", label: "Madness"),
                    Segment(pieceID: "T6-1-mercy", label: "Mercy"),
                ]),
                Movement(numeral: "IV.", tempo: "Adagio lamentoso", name: "4th Movement", segments: [
                    Segment(pieceID: "T6-4-sadness", label: "Sadness"),
                    Segment(pieceID: "T6-4-despair", label: "Despair"),
                ]),
             ]),
        Work(id: "tannhauser", composer: "Wagner", title: "Tannhäuser",
             catalogue: "Overture, WWV 70", shortCatalogue: "Overture · WWV 70",
             winding: .ochre, cloth: Palette.ochre, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Andante maestoso – Allegro", name: "Overture", segments: [
                    Segment(pieceID: "W-beginning", label: "Beginning"),
                    Segment(pieceID: "W-crazy", label: "Crazy"),
                    Segment(pieceID: "W-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "rach2", composer: "Rachmaninoff", title: "Rach 2",
             catalogue: "Piano Concerto No. 2 in C minor, Op. 18", shortCatalogue: "No. 2 · Op. 18",
             winding: .rach2, cloth: Palette.midnight, performer: "Chun-Chieh Yen, piano\n\(ntuso)",
             movements: [
                Movement(numeral: "I.", tempo: "Moderato", name: "1st Movement", segments: [
                    Segment(pieceID: "R2-1-opening", label: "Opening"),
                    Segment(pieceID: "R2-1-theme", label: "Theme"),
                    Segment(pieceID: "R2-1-high", label: "High"),
                ]),
                Movement(numeral: "II.", tempo: "Adagio sostenuto", name: "2nd Movement", segments: [
                    Segment(pieceID: "R2-2-ending", label: "Ending"),
                ]),
                Movement(numeral: "III.", tempo: "Allegro scherzando", name: "3rd Movement", segments: [
                    Segment(pieceID: "R2-3-entry", label: "Entry"),
                    Segment(pieceID: "R2-3-ending", label: "Ending"),
                ]),
             ]),
        Work(id: "rach3", composer: "Rachmaninoff", title: "Rach 3",
             catalogue: "Piano Concerto No. 3 in D minor, Op. 30", shortCatalogue: "No. 3 · Op. 30",
             winding: .sapphire, cloth: Palette.sapphire, performer: ntuso,
             movements: [
                Movement(numeral: "I.", tempo: "Allegro ma non tanto", name: "1st Movement", segments: [
                    Segment(pieceID: "R3-1-opening", label: "Opening"),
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
                    Segment(pieceID: "MD-fairies", label: "Fairies"),
                ]),
             ]),
        Work(id: "romeoJuliet", composer: "Tchaikovsky", title: "Romeo and Juliet",
             catalogue: "Fantasy Overture, TH 42", shortCatalogue: "TH 42",
             winding: .pathetique, cloth: Palette.oxblood, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Andante – Allegro giusto", name: "Fantasy Overture", segments: [
                    Segment(pieceID: "TRJ-first-attempt", label: "First Attempt"),
                    Segment(pieceID: "TRJ-ultra-hard", label: "Ultra Hard"),
                    Segment(pieceID: "TRJ-epic", label: "Epic"),
                    Segment(pieceID: "TRJ-struggle", label: "Struggle"),
                ]),
             ]),
        Work(id: "overture1812", composer: "Tchaikovsky", title: "1812 Overture",
             catalogue: "Festival Overture, Op. 49", shortCatalogue: "Op. 49",
             winding: .sapphire, cloth: Palette.prussian, performer: ntuso,
             movements: [
                Movement(numeral: "Ov.", tempo: "Largo – Allegro giusto", name: "Overture", segments: [
                    Segment(pieceID: "1812-opening", label: "Opening"),
                    Segment(pieceID: "1812-ending", label: "Ending"),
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

    /// 2026-12-21 片段統一改名前的舊代號 → 新代號。舊的演出紀錄和已標拍點靠這張表接上。
    /// 羅密歐與茱麗葉的 TRJ-clip1 換成別段音樂，沒有對應。
    static let renamedIDs: [String: String] = [
        "Dvorak-9-mov1-clip1": "D9-1-intro",
        "Dvorak-9-mov1-clip2-end": "D9-1-ending",
        "Dvorak-9-mov2-clip1": "D9-2-theme",
        "Dvorak-9-mov4-theEpicOne": "D9-4-epic",
        "B3-1": "B3-1-opening",
        "B3-fugue": "B3-2-fugue",
        "B3-3movt": "B3-3-scherzo",
        "B3-ending": "B3-4-ending",
        "T6-madness": "T6-1-madness",
        "T6-mercy": "T6-1-mercy",
        "T6-sadness": "T6-4-sadness",
        "T6-Despair": "T6-4-despair",
        "W-Beggining": "W-beginning",
        "R2-movt1": "R2-1-theme",
        "R2-movt1-high": "R2-1-high",
        "R2-movt2": "R2-2-ending",
        "R2-movt3-entry": "R2-3-entry",
        "R2-ending": "R2-3-ending",
        "MD-clip": "MD-fairies",
        "1812-clip1": "1812-opening",
    ]

    /// 舊代號換成新代號；本來就是新的就原樣回傳。
    static func currentID(_ pieceID: String) -> String { renamedIDs[pieceID] ?? pieceID }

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
        let pieceID = currentID(pieceID)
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
                .filter { $0.id != ClickTrack.piece.id && $0.handTapped != true }
            return found.isEmpty ? nil : (work, found)
        }
    }
}
