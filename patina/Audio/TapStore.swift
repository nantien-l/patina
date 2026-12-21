import Foundation

/// 拍點標記工具標好的結果，存在手機裡：換片段、關掉 App 都不會不見，最後一次匯出。
nonisolated struct TapStore {
    static let exportName = "patina-taps.json"

    let folder: URL

    static var standard: TapStore {
        TapStore(folder: URL.documentsDirectory)
    }

    private var file: URL { folder.appending(path: Self.exportName) }

    /// 片段代號 → 標好的曲目。
    func load() -> [String: Piece] {
        guard let data = try? Data(contentsOf: file),
              var pieces = try? JSONDecoder().decode([Piece].self, from: data) else { return [:] }
        // 片段改名前標的：換成新代號和新檔名，拍點時間不變。
        for i in pieces.indices {
            let id = Repertoire.currentID(pieces[i].id)
            if id != pieces[i].id {
                pieces[i].id = id
                pieces[i].audioFile = "\(id).m4a"
            }
        }
        return Dictionary(pieces.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// 寫成一個 JSON 檔（曲目陣列），回傳檔案位置，可以直接分享。
    @discardableResult
    func save(_ pieces: [String: Piece]) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(pieces.values.sorted { $0.id < $1.id }).write(to: file, options: .atomic)
        return file
    }
}

extension BeatMap {
    /// 用新點的拍點換掉舊的，保留弱起和「一拍揮幾下」。
    /// 點的疏密和原本差很多（例如原本記每一拍、現在只點每小節第一拍）時，
    /// 原本的「一拍揮幾下」就不對了，改成省略，起奏時自動判斷。
    nonisolated func retapped(beats newBeats: [Double], beatsPerBar: Int, firstDownbeat: Int) -> BeatMap {
        func typicalGap(_ b: [Double]) -> Double? {
            let gaps = zip(b.dropFirst(), b).map { $0 - $1 }.sorted()
            return gaps.isEmpty ? nil : gaps[gaps.count / 2]
        }
        var swings = swingsPerBeat
        if let old = typicalGap(beats), let new = typicalGap(newBeats), old > 0, abs(log(new / old)) > log(1.4) {
            swings = nil
        }
        let pickup = pickupStart.flatMap { p in newBeats.first.map { p <= $0 } == true ? p : nil }
        return BeatMap(beats: newBeats, beatsPerBar: beatsPerBar, firstDownbeat: firstDownbeat,
                       pickupStart: pickup, swingsPerBeat: swings)
    }
}
