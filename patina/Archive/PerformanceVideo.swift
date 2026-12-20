import Foundation
import AVFoundation
import Combine
#if os(iOS)
import ReplayKit
#endif

/// 演出影片存在哪裡：Application Support/Performances/<名稱>.mp4。
nonisolated enum PerformanceVideoStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appending(path: "Performances", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func url(for name: String) -> URL { folder.appending(path: name) }

    static func exists(_ name: String?) -> Bool {
        guard let name else { return false }
        return FileManager.default.fileExists(atPath: url(for: name).path)
    }

    static func delete(_ name: String?) {
        guard let name else { return }
        try? FileManager.default.removeItem(at: url(for: name))
    }

    /// 現在的真實時間（秒），和 `AudioManager.now()` 同一個時鐘，但不用在主執行緒。
    static func hostNow() -> Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
}

/// 指揮台的錄影：用 ReplayKit 錄下 App 的畫面和聲音（不錄麥克風），寫成 mp4。
/// 錄影從 REC 打開（或進指揮台時 REC 已開）就開始，曲終後再錄幾秒 Bravo 才停；
/// 停的時候把開頭空等的部分剪掉，只留起奏前 3 秒開始的段落。
final class PerformanceVideoRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var lastError: String?

    /// 這次錄影的檔名（錄好之後才真的有檔案）。
    private(set) var fileName: String?
    private var writer: VideoFileWriter?

    /// 開始錄影。系統第一次會問「允許錄製螢幕嗎」。
    func start() {
        #if os(iOS)
        guard !isRecording else { return }
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            lastError = "Screen recording isn't available right now."
            return
        }
        let name = "\(UUID().uuidString).mp4"
        let writer = VideoFileWriter(url: PerformanceVideoStore.url(for: "raw-\(name)"))
        self.writer = writer
        fileName = name
        isRecording = true
        lastError = nil
        recorder.isMicrophoneEnabled = false
        let failed: @Sendable (String) -> Void = { [weak self] message in
            Task { @MainActor [weak self] in self?.captureFailed(message, writer: writer) }
        }
        recorder.startCapture(handler: Self.handler(for: writer), completionHandler: Self.completion(failed))
        #endif
    }

    private func captureFailed(_ message: String, writer: VideoFileWriter) {
        guard self.writer === writer else { return }
        lastError = message
        isRecording = false
        self.writer = nil
        fileName = nil
    }

    /// 停止並存檔。entryHost 是起奏的真實時間：會從它前 3 秒開始剪。
    /// 完成時回傳檔名；失敗是 nil。
    func finish(entryHost: Double?) async -> String? {
        #if os(iOS)
        guard isRecording, let writer, let name = fileName else { return nil }
        isRecording = false
        self.writer = nil
        fileName = nil
        await Self.stopCapture()
        guard let raw = await writer.finish() else { return nil }
        let final = PerformanceVideoStore.url(for: name)
        let leadIn = entryHost.map { max(0, $0 - writer.firstFrameHost - 3) } ?? 0
        if leadIn > 1, await Self.trim(raw, from: leadIn, to: final) {
            try? FileManager.default.removeItem(at: raw)
        } else {
            try? FileManager.default.moveItem(at: raw, to: final)
        }
        return FileManager.default.fileExists(atPath: final.path) ? name : nil
        #else
        return nil
        #endif
    }

    /// 不要這段錄影了（離開指揮台、重來、REC 關掉）。
    func cancel() {
        #if os(iOS)
        guard isRecording, let writer else { return }
        isRecording = false
        self.writer = nil
        fileName = nil
        Task {
            await Self.stopCapture()
            if let raw = await writer.finish() { try? FileManager.default.removeItem(at: raw) }
        }
        #endif
    }

    #if os(iOS)
    /// ReplayKit 在背景執行緒呼叫；這個閉包刻意不屬於主執行緒。
    nonisolated private static func handler(for writer: VideoFileWriter)
        -> (CMSampleBuffer, RPSampleBufferType, Error?) -> Void {
        { buffer, type, error in
            guard error == nil else { return }
            switch type {
            case .video: writer.append(video: buffer)
            case .audioApp: writer.append(audio: buffer)
            default: break
            }
        }
    }

    /// 等系統真的停好才回來；停止的回呼也在背景執行緒。
    nonisolated private static func stopCapture() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            RPScreenRecorder.shared().stopCapture { _ in done.resume() }
        }
    }

    nonisolated private static func completion(_ failed: @escaping @Sendable (String) -> Void) -> (Error?) -> Void {
        { error in
            if let error { failed(error.localizedDescription) }
        }
    }
    #endif

    /// 剪掉前面 seconds 秒（直接複製，不重新壓縮）。
    nonisolated private static func trim(_ source: URL, from seconds: Double, to destination: URL) async -> Bool {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return false
        }
        let duration = (try? await asset.load(.duration)) ?? .positiveInfinity
        let start = CMTime(seconds: seconds, preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: start, end: duration)
        try? FileManager.default.removeItem(at: destination)
        do {
            try await session.export(to: destination, as: .mp4)
            return true
        } catch {
            return false
        }
    }
}

/// 把 ReplayKit 給的畫面與聲音寫成 mp4。所有工作都在自己的佇列上做。
nonisolated final class VideoFileWriter: @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "patina.performance-video")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var isFinished = false
    /// 第一格畫面進來的真實時間（剪片頭用）。
    private(set) var firstFrameHost: Double = 0

    init(url: URL) {
        self.url = url
        try? FileManager.default.removeItem(at: url)
    }

    func append(video buffer: CMSampleBuffer) {
        queue.sync {
            guard !isFinished, CMSampleBufferDataIsReady(buffer) else { return }
            if writer == nil { setUp(firstFrame: buffer) }
            guard let writer, writer.status == .writing,
                  let input = videoInput, input.isReadyForMoreMediaData else { return }
            input.append(buffer)
        }
    }

    func append(audio buffer: CMSampleBuffer) {
        queue.sync {
            // 第一格畫面之前的聲音不要，影片和聲音才會從同一刻開始。
            guard !isFinished, let writer, writer.status == .writing,
                  let input = audioInput, input.isReadyForMoreMediaData,
                  CMSampleBufferDataIsReady(buffer) else { return }
            input.append(buffer)
        }
    }

    /// 收尾；成功回傳檔案位置。
    func finish() async -> URL? {
        let writer: AVAssetWriter? = queue.sync {
            isFinished = true
            videoInput?.markAsFinished()
            audioInput?.markAsFinished()
            return self.writer
        }
        guard let writer, writer.status == .writing else { return nil }
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }

    private func setUp(firstFrame buffer: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(buffer),
              let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(size.width) * Int(size.height) * 4,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 44_100,
            AVEncoderBitRateKey: 160_000,
        ])
        audio.expectsMediaDataInRealTime = true
        guard writer.canAdd(video), writer.canAdd(audio) else { return }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(buffer))
        self.writer = writer
        videoInput = video
        audioInput = audio
        firstFrameHost = PerformanceVideoStore.hostNow()
    }
}
