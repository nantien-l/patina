#if DEBUG
import Foundation

/// 截圖用：啟動時直接打開某個畫面，例如 `-screen podium`。只存在於 Debug 版。
enum DebugScreen: String {
    case home, studio, hall, podium, settings, finale, concertoFinale, game, tapper

    static var current: DebugScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(DebugScreen.init(rawValue:))
    }

    /// 哪一段，例如 `-piece R2-1-opening`；省略時是新世界第四樂章。
    private static var pieceID: String { UserDefaults.standard.string(forKey: "piece") ?? "D9-4-epic" }

    var path: [Route] {
        switch self {
        case .hall: return [.hall(pieceID: Self.pieceID)]
        case .podium: return [.hall(pieceID: Self.pieceID), .podium(pieceID: Self.pieceID)]
        case .home, .studio, .settings, .finale, .concertoFinale, .tapper, .game: return []
        }
    }

    /// 打開哪個分頁：`-screen game` 是小遊戲的選曲，`-screen studio` 是工作室。
    var tab: AppTab {
        switch self {
        case .game: return .downbeat
        case .studio: return .studio
        default: return .conduct
        }
    }
}

/// 截圖用的協奏曲成績：前面黏得很緊，中段越揮越快跑在鋼琴前面，被拉回來，最後拖了一下。
extension EnsembleReport {
    static var demo: EnsembleReport {
        let samples = (0..<600).map { i -> Sample in
            let t = Double(i) / 10
            var lead = 0.025 * sin(t * 1.3)
            if t > 22 && t < 34 { lead += 0.32 * sin((t - 22) / 12 * .pi) }
            if t > 47 && t < 53 { lead -= 0.17 * sin((t - 47) / 6 * .pi) }
            return Sample(bar: Int(t / 1.7) + 1, lead: lead)
        }
        return EnsembleReport(samples: samples)
    }
}
#endif
