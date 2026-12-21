import SwiftUI
import Combine

/// 正式流程的路線：選曲 → 場地 → 指揮台（曲終在指揮台上浮出）。
nonisolated enum Route: Hashable, Sendable {
    case hall(pieceID: String)
    case podium(pieceID: String)
}

/// 下方的兩個分頁：指揮、「抓第一拍」小遊戲。
nonisolated enum AppTab: Hashable, Sendable {
    case conduct
    case downbeat
    case archive
}

/// 整個 App 共用的狀態：播放器、讀進來的曲目、導覽路徑和演出設定。
final class AppModel: ObservableObject {
    let audio = AudioManager()

    @Published var path: [Route] = []
    @Published var selectedTab: AppTab = .conduct
    /// bundle 裡讀到的曲目，以 id 查詢。
    @Published private(set) var pieces: [String: Piece] = [:]

    /// 起奏前的預備拍數（0–2）。
    @Published var countInBeats: Int {
        didSet { UserDefaults.standard.set(countInBeats, forKey: Keys.countIn) }
    }
    /// 演奏中樂團跟著你變速。
    @Published var followsTempo: Bool {
        didSet { UserDefaults.standard.set(followsTempo, forKey: Keys.followsTempo) }
    }
    /// 揮得越大樂團越大聲。
    @Published var followsDynamics: Bool {
        didSet { UserDefaults.standard.set(followsDynamics, forKey: Keys.followsDynamics) }
    }
    /// 協奏曲模式：有獨奏、樂團兩軌的曲目，獨奏照原速，只有樂團跟著你。
    @Published var concertoMode: Bool {
        didSet { UserDefaults.standard.set(concertoMode, forKey: Keys.concertoMode) }
    }
    @Published var venue: Venue {
        didSet {
            audio.venue = venue
            UserDefaults.standard.set(venue.rawValue, forKey: Keys.venue)
        }
    }

    private enum Keys {
        static let countIn = "countInBeats"
        static let followsTempo = "followsTempo"
        /// 2026-12-21 起揮拍控制音量預設關閉（太不穩定）；換新鍵，舊的「開」不沿用。
        static let followsDynamics = "followsDynamics.v2"
        static let venue = "venue"
        static let concertoMode = "concertoMode"
    }

    init() {
        let defaults = UserDefaults.standard
        countInBeats = defaults.object(forKey: Keys.countIn) as? Int ?? 2
        followsTempo = defaults.object(forKey: Keys.followsTempo) as? Bool ?? true
        followsDynamics = defaults.object(forKey: Keys.followsDynamics) as? Bool ?? false
        concertoMode = defaults.object(forKey: Keys.concertoMode) as? Bool ?? true
        venue = Venue(rawValue: defaults.string(forKey: Keys.venue) ?? "") ?? .concertHall
        audio.venue = venue
        let loaded = PieceLibrary.loadAll().filter { !$0.isPlaceholder }
        pieces = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        #if DEBUG
        path = DebugScreen.current?.path ?? []
        selectedTab = DebugScreen.current?.tab ?? .conduct
        #endif
    }

    /// 這個樂章裡 App 真的有音檔的片段。
    func availableSegments(of movement: Movement) -> [Segment] {
        movement.segments.filter { pieces[$0.pieceID] != nil }
    }

    func isAvailable(_ work: Work) -> Bool {
        work.movements.contains { !availableSegments(of: $0).isEmpty }
    }

    /// 演出單位：曲目 json 有寫就用 json 的。
    func performer(for program: Repertoire.Program) -> String? {
        pieces[program.segment.pieceID]?.performer ?? program.work.performer
    }

    /// 小遊戲能選的片段：節目單上有音檔、親手標過第一拍的樂曲（不含節拍器），照節目單順序。
    var gamePieces: [Piece] {
        Repertoire.works.flatMap(\.movements).flatMap(\.segments)
            .compactMap { pieces[$0.pieceID] }
            .filter(DownbeatMeter.isPlayable)
    }

    /// 先把曲目載進播放器（已經載好、模式也一樣就不動）。
    /// - concerto: 指揮台用；有兩軌的協奏曲照設定載入兩軌。其他頁面（拍點標記等）都用原本的混音。
    func prepare(pieceID: String, concerto: Bool = false) {
        guard let piece = pieces[pieceID] else { return }
        let wantsStems = concerto && concertoMode && piece.concerto != nil
        guard audio.piece?.id != piece.id || audio.isConcerto != wantsStems else { return }
        audio.load(piece, concerto: wantsStems)
    }
}
