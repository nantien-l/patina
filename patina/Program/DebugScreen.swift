#if DEBUG
import Foundation

/// 截圖用：啟動時直接打開某個畫面，例如 `-screen podium`。只存在於 Debug 版。
enum DebugScreen: String {
    case home, studio, studioEditor, hall, podium, settings, finale, concertoFinale, game, tapper

    static var current: DebugScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(DebugScreen.init(rawValue:))
    }

    /// 哪一段，例如 `-piece R2-1-opening`；省略時是新世界第四樂章。
    private static var pieceID: String { UserDefaults.standard.string(forKey: "piece") ?? "D9-4-epic" }

    var path: [Route] {
        switch self {
        case .hall: return [.hall(pieceID: Self.pieceID)]
        case .podium: return [.hall(pieceID: Self.pieceID), .podium(pieceID: Self.pieceID)]
        case .home, .studio, .studioEditor, .settings, .finale, .concertoFinale, .tapper, .game: return []
        }
    }

    /// 打開哪個分頁：`-screen game` 是小遊戲的選曲，`-screen studio` 是工作室。
    var tab: AppTab {
        switch self {
        case .game: return .downbeat
        case .studio, .studioEditor: return .studio
        default: return .conduct
        }
    }

    static let studioSampleID = "studio-00000000-0000-4000-8000-000000000001"

    static func prepareStudioSample(for screen: DebugScreen?, in store: StudioStore) throws {
        guard let screen = screen, (screen == .studio || screen == .studioEditor) else { return }
        
        if try store.load().contains(where: { $0.id == studioSampleID }) {
            return
        }

        let sampleFolder = store.folder.appendingPathComponent(studioSampleID, isDirectory: true)
        guard let audioURL = ClickTrack.audioURL(in: sampleFolder) else {
            throw StudioStore.StoreError.missingAudioFile
        }
        let audioFile = audioURL.lastPathComponent

        let beats = (0..<12).map { ClickTrack.leadIn + Double($0) * 60 / ClickTrack.bpm }
        let beatMap = BeatMap(beats: beats, beatsPerBar: 3, firstDownbeat: 0)
        let duration = ClickTrack.leadIn + Double(ClickTrack.bars * ClickTrack.beatsPerBar) * 60 / ClickTrack.bpm

        let track = StudioTrack(
            id: studioSampleID,
            title: "Sample Waltz",
            composer: "Metronome",
            audioFile: audioFile,
            duration: duration,
            createdAt: Date(),
            beatMap: beatMap,
            draft: nil
        )
        try store.save(track)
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
