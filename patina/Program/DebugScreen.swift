#if DEBUG
import Foundation

/// 截圖用：啟動時直接打開某個畫面，例如 `-screen podium`。只存在於 Debug 版。
enum DebugScreen: String {
    case home, hall, podium, settings, finale, game, tapper

    static var current: DebugScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(DebugScreen.init(rawValue:))
    }

    /// 哪一段，例如 `-piece R2-1-opening`；省略時是新世界第四樂章。
    private static var pieceID: String { UserDefaults.standard.string(forKey: "piece") ?? "D9-4-epic" }

    var path: [Route] {
        switch self {
        case .hall: return [.hall(pieceID: Self.pieceID)]
        case .podium: return [.hall(pieceID: Self.pieceID), .podium(pieceID: Self.pieceID)]
        case .home, .settings, .finale, .tapper, .game: return []
        }
    }

    /// 打開哪個分頁：`-screen game` 是小遊戲的選曲。
    var tab: AppTab { self == .game ? .downbeat : .conduct }
}
#endif
