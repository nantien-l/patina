import AVFoundation

/// 演出場地：用 AVAudioUnitReverb 的內建預設模擬不同空間的殘響。
nonisolated enum Venue: String, CaseIterable, Identifiable, Sendable {
    case concertHall
    case cathedral

    var id: String { rawValue }

    var name: String {
        switch self {
        case .concertHall: return "Concert Hall"
        case .cathedral: return "Cathedral"
        }
    }

    var latinName: String {
        switch self {
        case .concertHall: return "Concert Hall"
        case .cathedral: return "Cathedral"
        }
    }

    var reverbPreset: AVAudioUnitReverbPreset {
        switch self {
        case .concertHall: return .mediumHall
        case .cathedral: return .cathedral
        }
    }

    /// 殘響比例（0–100）。錄音本身已經在音樂廳裡，所以音樂廳只加一點點。
    var wetDryMix: Float {
        switch self {
        case .concertHall: return 10
        case .cathedral: return 38
        }
    }
}
