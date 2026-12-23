import Foundation

/// 一段曲目：音檔、演出資訊，加上它的拍點地圖。
/// 每段曲目對應 App 裡的一個 `<id>.beats.json` 檔（格式見 docs/BEATMAP.md）。
nonisolated struct Piece: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var composer: String
    /// 演出單位，App 內需註明（例如「國立臺灣大學交響樂團」）。
    var performer: String?
    /// 演出日期，自由格式，例如 "2025-05-24"。
    var performanceDate: String?
    /// 音檔檔名（含副檔名），和 json 一起放在 App 裡，例如 "eroica.m4a"。
    var audioFile: String
    var beatMap: BeatMap
    /// 協奏曲：獨奏和樂團分開的兩軌。有它，指揮時獨奏照錄音原速，只有樂團跟著你變速。
    var concerto: Concerto?
    /// lnt 已經用 Beat Tapper 親手標過每小節第一拍；標過的不再出現在 Beat Tapper。
    var handTapped: Bool?

    /// 還沒有真的拍點時，App 用固定速度假造的地圖。
    var isPlaceholder: Bool = false

    private enum CodingKeys: String, CodingKey {
        case id, title, composer, performer, performanceDate, audioFile, beatMap, concerto, handTapped
    }

    init(id: String, title: String, composer: String, performer: String? = nil,
         performanceDate: String? = nil, audioFile: String, beatMap: BeatMap,
         concerto: Concerto? = nil, isPlaceholder: Bool = false) {
        self.id = id
        self.title = title
        self.composer = composer
        self.performer = performer
        self.performanceDate = performanceDate
        self.audioFile = audioFile
        self.beatMap = beatMap
        self.concerto = concerto
        self.isPlaceholder = isPlaceholder
    }

    /// 在 App bundle 裡找這段曲目的音檔；節拍器沒有附檔，用合成的。
    var audioURL: URL? {
        if id == ClickTrack.piece.id {
            return ClickTrack.audioURL()
        }
        if StudioTrack.isStudioID(id) {
            return StudioStore.standard.audioURL(id: id, file: audioFile)
        }
        return PieceLibrary.findResource(named: audioFile)
    }

    /// 匯出成 JSON 文字（拍點標記工具用）。
    func jsonString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// 協奏曲的兩軌：用 AI 從原本的錄音分出來，長度和原檔一樣，拍點地圖共用。
nonisolated struct Concerto: Codable, Equatable, Sendable {
    /// 獨奏樂器，畫面上顯示，例如 "Piano"。
    var soloist: String
    /// 只有獨奏的音檔，例如 "R2-1-opening-solo.m4a"。
    var soloFile: String
    /// 只有樂團的音檔，例如 "R2-1-opening-orch.m4a"。
    var orchestraFile: String
    /// 樂團從地圖的第幾拍開始需要指揮。之前是獨奏的前奏，自動照原速播；0 = 一開始就指揮。
    var orchestraEntry: Int = 0

    init(soloist: String, soloFile: String, orchestraFile: String, orchestraEntry: Int = 0) {
        self.soloist = soloist
        self.soloFile = soloFile
        self.orchestraFile = orchestraFile
        self.orchestraEntry = orchestraEntry
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        soloist = try c.decode(String.self, forKey: .soloist)
        soloFile = try c.decode(String.self, forKey: .soloFile)
        orchestraFile = try c.decode(String.self, forKey: .orchestraFile)
        orchestraEntry = try c.decodeIfPresent(Int.self, forKey: .orchestraEntry) ?? 0
    }

    var files: [String] { [soloFile, orchestraFile] }
}

/// 從 App bundle 讀出所有曲目，再加上合成的節拍器。
nonisolated enum PieceLibrary {
    static let fileSuffix = ".beats.json"

    /// 讀出 bundle 內所有 `*.beats.json`。
    /// 另外，沒有對應 json 的音檔也會列出來（假拍點），方便直接拿去標拍點。
    static func loadAll(bundle: Bundle = .main) -> [Piece] {
        var pieces: [Piece] = []
        for url in allResourceURLs(bundle: bundle) where url.lastPathComponent.hasSuffix(fileSuffix) {
            do {
                let data = try Data(contentsOf: url)
                let piece = try JSONDecoder().decode(Piece.self, from: data)
                let problems = piece.beatMap.validate()
                if problems.isEmpty {
                    pieces.append(piece)
                } else {
                    print("⚠️ \(url.lastPathComponent) 拍點有問題：\(problems)")
                }
            } catch {
                print("⚠️ 讀不到 \(url.lastPathComponent)：\(error)")
            }
        }
        pieces.append(ClickTrack.piece)
        // 還沒有拍點的音檔：用 120 BPM 的假地圖頂著，方便先播放、再用拍點標記工具標出真的拍點。
        // 協奏曲分出來的兩軌不是獨立的曲目。
        let used = Set(pieces.map(\.audioFile) + pieces.flatMap { $0.concerto?.files ?? [] })
        for url in allResourceURLs(bundle: bundle)
        where audioExtensions.contains(url.pathExtension.lowercased()) && !used.contains(url.lastPathComponent) {
            let name = url.deletingPathExtension().lastPathComponent
            pieces.append(Piece(id: name, title: "\(name)（尚未標拍點）", composer: "—",
                                audioFile: url.lastPathComponent,
                                beatMap: .constant(bpm: 120, duration: 60),
                                isPlaceholder: true))
        }
        return pieces.sorted { ($0.isPlaceholder ? 1 : 0, $0.id) < ($1.isPlaceholder ? 1 : 0, $1.id) }
    }

    private static let audioExtensions: Set<String> = ["m4a", "wav", "mp3", "aif", "aiff", "caf"]

    /// 依檔名在 bundle 裡找檔案；不管 Xcode 有沒有保留資料夾結構都找得到。
    static func findResource(named name: String, bundle: Bundle = .main) -> URL? {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        if let url = bundle.url(forResource: base, withExtension: ext) { return url }
        return allResourceURLs(bundle: bundle).first { $0.lastPathComponent == name }
    }

    private static func allResourceURLs(bundle: Bundle) -> [URL] {
        guard let root = bundle.resourceURL,
              let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { $0 as? URL }
    }
}
