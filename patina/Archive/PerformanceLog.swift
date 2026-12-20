import Foundation

/// 一次演出的完整紀錄：每一拍、速度曲線、手的動作。
/// 檔案館存它、回放畫面畫它、光痕動畫照它重播，所以只放「發生了什麼」，不放畫面。
/// 時間一律是「離開始錄的秒數」（`t`），和裝置時鐘無關，存起來再讀也能重播。
nonisolated struct PerformanceLog: Codable, Equatable, Sendable {
    /// 格式版本；之後加欄位時用來判斷舊紀錄。
    var version = 1
    var pieceID: String
    var startedAt: Date
    /// 實際演奏的秒數（不含收拍停下的時間），和曲終畫面的 Duration 一樣。
    var duration: Double
    /// 演奏中每一下揮拍（預備拍不算）。
    var beats: [Beat] = []
    /// 約每 0.1 秒一筆的速度取樣。
    var tempo: [TempoSample] = []
    /// 手機垂直方向的加速度（往上為正，g），約 50 筆／秒。模擬器上是空的。
    var motion: [MotionSample] = []
    /// 手機姿態（四元數與 pitch／roll／yaw），約 33 筆／秒。模擬器上是空的。
    var attitude: [AttitudeSample] = []
    /// 起奏、收拍、續奏、曲終。
    var events: [Event] = []

    nonisolated struct Beat: Codable, Equatable, Sendable {
        var t: Double
        /// 這一下多用力（g）。
        var strength: Double
        /// 和樂團差幾秒：正 = 你比樂團晚，負 = 你比樂團早。量不到是 nil。
        var offset: Double?
        /// 揮完這一下後估計的你的速度（BPM，以你揮的拍為單位）。
        var bpm: Double?
        /// 這一下時樂團演到地圖的第幾拍。
        var musicBeat: Double?
        var isSimulated: Bool
    }

    nonisolated struct TempoSample: Codable, Equatable, Sendable {
        var t: Double
        /// 你的速度（BPM）。
        var conductedBPM: Double?
        /// 樂團聽起來的速度（BPM，以你揮的拍為單位）= 錄音原速 × 倍率 × 一拍揮幾下。
        var orchestraBPM: Double?
        /// 播放倍率（1 = 錄音原速）。
        var rate: Double
        /// 樂團演到地圖的第幾拍。
        var musicBeat: Double?
    }

    nonisolated struct MotionSample: Codable, Equatable, Sendable {
        var t: Double
        var value: Double
    }

    /// t 是離開始錄的秒數；角度是弧度。
    nonisolated struct AttitudeSample: Codable, Equatable, Sendable {
        var t: Double
        var x: Double, y: Double, z: Double, w: Double
        var pitch: Double, roll: Double, yaw: Double
    }

    nonisolated struct Event: Codable, Equatable, Sendable {
        nonisolated enum Kind: String, Codable, Sendable {
            case entry, cutOff, resume, finale
        }
        var t: Double
        var kind: Kind
    }
}

// MARK: - 統計

extension PerformanceLog {
    /// 有量到誤差的拍。
    var offsets: [Double] { beats.compactMap(\.offset) }

    /// 平均速度（BPM）。
    var averageBPM: Double? {
        let values = beats.compactMap(\.bpm)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// 平均誤差（秒，取絕對值）。
    var averageOffset: Double? {
        let values = offsets
        return values.isEmpty ? nil : values.map(abs).reduce(0, +) / Double(values.count)
    }

    /// 平均是早還是晚（秒，帶正負）。正 = 習慣拖拍，負 = 習慣搶拍。
    var bias: Double? {
        let values = offsets
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// 誤差在 ±60 ms 之內的拍佔幾成。
    var onBeatRatio: Double? {
        let values = offsets
        guard !values.isEmpty else { return nil }
        return Double(values.filter { abs($0) <= 0.06 }.count) / Double(values.count)
    }

    /// 穩定度（0–1）：相鄰兩下的間隔變化多大。故意漸快漸慢只會小幅扣分，忽快忽慢扣很多。
    var steadiness: Double? {
        let times = beats.map(\.t)
        guard times.count >= 4 else { return nil }
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 > 0.15 && $0 < 2.5 }
        guard gaps.count >= 3 else { return nil }
        let changes = zip(gaps.dropFirst(), gaps).map { abs($0 / $1 - 1) }.sorted()
        let median = changes[changes.count / 2]
        return min(max(1 - median / 0.25, 0), 1)
    }

    /// 總分（0–100）：準度佔 65%、穩定度佔 35%。量不到就是 nil。
    var score: Int? {
        guard let offset = averageOffset else { return nil }
        let accuracy = min(max(1 - offset / 0.15, 0), 1)
        let steady = steadiness ?? accuracy
        return Int((100 * (0.65 * accuracy + 0.35 * steady)).rounded())
    }

    /// 評語（Magnifico／Bravo／Bene／Ancora）。
    var grade: String { ArchiveFormat.grade(score) }
}

// MARK: - 存檔

extension PerformanceLog {
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> PerformanceLog {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PerformanceLog.self, from: data)
    }
}
