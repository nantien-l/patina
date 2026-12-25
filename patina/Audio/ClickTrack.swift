import Foundation

/// 節拍器「曲目」：一小節 4 拍的滴答聲，沒有音樂，拿來測試跟著你變速的穩定度和靈敏度。
///
/// 它就是一段普通的 `Piece`，只是音檔不附在 App 裡，而是第一次要播時合成一個 WAV 放進 Caches。
/// 起奏、變速、收拍、曲終全部走和樂曲一樣的流程，所以這裡測到的就是指揮樂團時的反應。
nonisolated enum ClickTrack {
    static let bpm = 100.0
    static let beatsPerBar = 4
    /// 150 小節 × 4 拍 ÷ 100 BPM = 6 分鐘。
    static let bars = 150
    /// 第一拍前留一點安靜，起音才不會被切掉（和真的錄音一樣）。
    static let leadIn = 0.5

    static let piece = Piece(
        id: "tempo-beat-test",
        title: "Tempo Beat Test",
        composer: "Metronome",
        performer: "Metronome",
        audioFile: "Tempo-Beat-Test.wav",
        beatMap: BeatMap(beats: (0..<bars * beatsPerBar).map { leadIn + Double($0) * 60 / bpm },
                         beatsPerBar: beatsPerBar,
                         swingsPerBeat: 1))

    /// 音檔位置；還沒做過（或被系統清掉、內容不完整）就現在做一個。
    static func audioURL(in folder: URL = .cachesDirectory) -> URL? {
        return audioURL(in: folder, fileName: piece.audioFile, beatsPerBar: Self.beatsPerBar, bars: Self.bars)
    }

    static func audioURL(in folder: URL, fileName: String, beatsPerBar: Int, bars: Int) -> URL? {
        let url = folder.appending(path: fileName)
        let expectedSize = calculateFileSize(beatsPerBar: beatsPerBar, bars: bars)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
        if size == expectedSize { return url }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try wav(beatsPerBar: beatsPerBar, bars: bars).write(to: url, options: .atomic)
            return url
        } catch {
            print("⚠️ 節拍器音檔寫不進去：\(error)")
            return nil
        }
    }

    // MARK: - 合成（16-bit 單聲道 WAV）

    private static let sampleRate = 44_100
    private static let headerSize = 44

    private static func calculateFileSize(beatsPerBar: Int, bars: Int) -> Int {
        let framesPerBeat = Int(Double(sampleRate) * 60 / bpm)
        let leadInFrames = Int(Double(sampleRate) * leadIn)
        let dataSize = (leadInFrames + bars * beatsPerBar * framesPerBeat) * 2
        return headerSize + dataSize
    }

    private static func wav(beatsPerBar: Int, bars: Int) -> Data {
        let framesPerBeat = Int(Double(sampleRate) * 60 / bpm)
        let leadInFrames = Int(Double(sampleRate) * leadIn)
        let dataSize = (leadInFrames + bars * beatsPerBar * framesPerBeat) * 2
        let fileSize = headerSize + dataSize

        var bar = Data(capacity: beatsPerBar * framesPerBeat * 2)
        for beat in 0..<beatsPerBar {
            bar.append(click(isDownbeat: beat == 0, framesPerBeat: framesPerBeat))
        }

        var data = Data(capacity: fileSize)
        data.append(header(fileSize: fileSize, dataSize: dataSize))
        data.append(Data(count: leadInFrames * 2))
        for _ in 0..<bars {
            data.append(bar)
        }
        return data
    }

    /// 一拍：短促的「嗒」，後面是安靜。小節第一拍高音（A6），其他拍低一點（D6）。
    private static func click(isDownbeat: Bool, framesPerBeat: Int) -> Data {
        let frequency = isDownbeat ? 1760.0 : 1175.0
        let gain = isDownbeat ? 0.8 : 0.55
        var samples = [Int16](repeating: 0, count: framesPerBeat)
        for i in 0..<sampleRate / 20 {
            let t = Double(i) / Double(sampleRate)
            samples[i] = Int16(sin(2 * .pi * frequency * t) * exp(-t * 90) * gain * 32_767).littleEndian
        }
        return samples.withUnsafeBytes { Data($0) }
    }

    private static func header(fileSize: Int, dataSize: Int) -> Data {
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        text("RIFF"); number(UInt32(fileSize - 8)); text("WAVE")
        text("fmt "); number(UInt32(16))
        number(UInt16(1)) // PCM
        number(UInt16(1)) // 單聲道
        number(UInt32(sampleRate)); number(UInt32(sampleRate * 2))
        number(UInt16(2)); number(UInt16(16))
        text("data"); number(UInt32(dataSize))
        return data
    }
}
