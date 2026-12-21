import AVFoundation

/// 片段的長度、小節數和速度，給首頁和預覽卡顯示。音檔長度只讀檔頭，讀過就記住。
enum ClipInfo {
    private static var durations: [String: Double] = [:]

    /// 音檔長度（秒）；找不到音檔就退回最後一拍的時間。
    static func duration(of piece: Piece) -> Double? {
        if let cached = durations[piece.id] { return cached }
        var seconds = piece.beatMap.beats.last
        if let url = piece.audioURL, let file = try? AVAudioFile(forReading: url),
           file.fileFormat.sampleRate > 0 {
            seconds = Double(file.length) / file.fileFormat.sampleRate
        }
        if let seconds { durations[piece.id] = seconds }
        return seconds
    }

    /// 例如 "1:42"。
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// 一共幾小節（照拍點地圖）。
    static func bars(of piece: Piece) -> Int? {
        let map = piece.beatMap
        guard map.count >= 2 else { return nil }
        return map.barAndBeat(ofBeat: map.lastBeatIndex).bar
    }
}
