import AVFoundation

/// 演出場地：用 AVAudioUnitReverb 的內建預設模擬不同空間的殘響。
/// 錄音本身是在音樂廳錄的，原本的殘響拿不掉，所以「戶外」只是不再多加。
nonisolated enum Venue: String, CaseIterable, Identifiable, Sendable {
    case concertHall
    case cathedral
    case openAir
    case cistern

    var id: String { rawValue }

    var name: String {
        switch self {
        case .concertHall: return "Concert Hall"
        case .cathedral: return "Cathedral"
        case .openAir: return "Open Air"
        case .cistern: return "Cistern"
        }
    }

    /// 場地卡上的一句話：聽起來怎樣。
    var blurb: String {
        switch self {
        case .concertHall: return "Warm and balanced"
        case .cathedral: return "Long stone echo"
        case .openAir: return "Dry, under the stars"
        case .cistern: return "Underground, eerie"
        }
    }

    var reverbPreset: AVAudioUnitReverbPreset {
        switch self {
        case .concertHall: return .mediumHall
        case .cathedral: return .cathedral
        case .openAir: return .smallRoom
        case .cistern: return .largeChamber
        }
    }

    /// 殘響比例（0–100）。錄音本身已經在音樂廳裡，所以音樂廳只加一點點。
    var wetDryMix: Float {
        switch self {
        case .concertHall: return 10
        case .cathedral: return 38
        case .openAir: return 0
        case .cistern: return 55
        }
    }
}
