#if DEBUG
import Foundation

/// 截圖用：啟動時直接打開某個畫面，例如 `-screen podium`。只存在於 Debug 版。
enum DebugScreen: String {
    case home, hall, podium, settings, finale, game, tapper

    static var current: DebugScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(DebugScreen.init(rawValue:))
    }

    private static let pieceID = "Dvorak-9-mov4-theEpicOne"

    var path: [Route] {
        switch self {
        case .hall: return [.hall(pieceID: Self.pieceID)]
        case .podium: return [.hall(pieceID: Self.pieceID), .podium(pieceID: Self.pieceID)]
        case .game: return [.downbeatGame]
        case .home, .settings, .finale, .tapper: return []
        }
    }
}
#endif
