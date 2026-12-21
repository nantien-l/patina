import Foundation
import AVFoundation
import Combine
import OSLog
import Photos
#if os(iOS)
import ReplayKit
#endif

nonisolated let videoLog = Logger(subsystem: "patina", category: "performance-video")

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

    /// 把影片複製一份到「照片」。成功回傳 nil，失敗回傳給人看的原因。
    static func saveToPhotos(_ url: URL) async -> String? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return "Patina isn't allowed to add to Photos. You can turn it on in Settings."
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            return nil
        } catch {
            videoLog.error("Photos save failed: \(error.localizedDescription, privacy: .public)")
            return "Couldn't save to Photos: \(error.localizedDescription)"
        }
    }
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

    /// ReplayKit 全 App 只有一個；上一段還在停（離開指揮台、重來）時馬上再開會失敗，
    /// 所以每次停都記在這裡，開始前先等它停好。
    private static var pendingStop: Task<Void, Never>?

    /// 開始錄影。系統第一次會問「允許錄製螢幕嗎」。
    func start() {
        #if os(iOS)
        guard !isRecording else { return }
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            lastError = "Screen recording isn't available right now."
            videoLog.error("RPScreenRecorder not available")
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
        let previousStop = Self.pendingStop
        Task {
            await previousStop?.value
            // 等的時候被取消或換了一段，就不要開。
            guard self.writer === writer else { return }
            videoLog.info("startCapture \(name, privacy: .public)")
            recorder.startCapture(handler: Self.handler(for: writer), completionHandler: Self.completion(failed))
        }
        #endif
    }

    private func captureFailed(_ message: String, writer: VideoFileWriter) {
        videoLog.error("capture failed: \(message, privacy: .public)")
        guard self.writer === writer else { return }
        lastError = message
        isRecording = false
        self.writer = nil
        fileName = nil
    }

    /// 一段錄好的影片，交給 `save` 收尾。
    struct Take {
        fileprivate let writer: VideoFileWriter
        fileprivate let name: String
    }

    /// 停止錄影（同步地把這段交出來，之後可以馬上開始下一段）。沒在錄是 nil。
    func takeOver() -> Take? {
        guard isRecording, let writer, let name = fileName else { return nil }
        isRecording = false
        self.writer = nil
        fileName = nil
        return Take(writer: writer, name: name)
    }

    /// 停止並存檔。entryHost 是起奏的真實時間：會從它前 3 秒開始剪。
    /// 完成時回傳檔名；失敗回傳給人看的原因。
    static func save(_ take: Take, entryHost: Double?) async -> Result<String, VideoFileWriter.Failure> {
        #if os(iOS)
        await stop()
        let raw: URL
        switch await take.writer.finish() {
        case .success(let url): raw = url
        case .failure(let reason):
            videoLog.error("writer failed: \(reason.message, privacy: .public)")
            return .failure(reason)
        }
        let final = PerformanceVideoStore.url(for: take.name)
        let leadIn = entryHost.map { max(0, $0 - take.writer.firstFrameHost - 3) } ?? 0
        if leadIn > 1, await trim(raw, from: leadIn, to: final) {
            try? FileManager.default.removeItem(at: raw)
        } else {
            try? FileManager.default.removeItem(at: final)
            try? FileManager.default.moveItem(at: raw, to: final)
        }
        guard FileManager.default.fileExists(atPath: final.path) else {
            return .failure(.init(message: "The video couldn't be written."))
        }
        videoLog.info("saved \(take.name, privacy: .public)")
        return .success(take.name)
        #else
        return .failure(.init(message: "Recording isn't supported here."))
        #endif
    }

    /// 不要這段錄影了（重來前沒存、REC 關掉）。
    func cancel() {
        #if os(iOS)
        guard isRecording, let writer else { return }
        isRecording = false
        self.writer = nil
        fileName = nil
        let stopping = Self.stopTask()
        Task {
            await stopping.value
            if case .success(let raw) = await writer.finish() { try? FileManager.default.removeItem(at: raw) }
        }
        #endif
    }

    #if os(iOS)
    /// 停止 ReplayKit，並把這次停記成 `pendingStop`，下一段開始前會等它。
    private static func stopTask() -> Task<Void, Never> {
        let previous = pendingStop
        let task = Task {
            await previous?.value
            await stopCapture()
        }
        pendingStop = task
        return task
    }

    private static func stop() async { await stopTask().value }
    #endif

    #if os(iOS)
    /// ReplayKit 在背景執行緒呼叫；這個閉包刻意不屬於主執行緒。
    nonisolated private static func handler(for writer: VideoFileWriter)
        -> (CMSampleBuffer, RPSampleBufferType, Error?) -> Void {
        { buffer, type, error in
            writer.noteCallback(type.rawValue, error: error)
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
    private var videoFrames = 0
    /// 第一格畫面進來的真實時間（剪片頭用）。
    private(set) var firstFrameHost: Double = 0

    init(url: URL) {
        self.url = url
        try? FileManager.default.removeItem(at: url)
    }

    private var callbacks: [Int: Int] = [:]
    /// 記下 ReplayKit 每種資料第一次進來（除錯用）。
    func noteCallback(_ kind: Int, error: Error?) {
        queue.sync {
            callbacks[kind, default: 0] += 1
            if callbacks[kind] == 1 || error != nil {
                videoLog.info("ReplayKit buffer type \(kind) #\(self.callbacks[kind] ?? 0) error: \(error?.localizedDescription ?? "none", privacy: .public)")
            }
        }
    }

    func append(video buffer: CMSampleBuffer) {
        queue.sync {
            guard !isFinished, CMSampleBufferDataIsReady(buffer) else { return }
            if writer == nil { setUp(firstFrame: buffer) }
            guard let writer, writer.status == .writing,
                  let input = videoInput, input.isReadyForMoreMediaData else { return }
            if input.append(buffer) { videoFrames += 1 }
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

    struct Failure: Error {
        let message: String
    }

    /// 收尾；成功回傳檔案位置，失敗說明原因。
    func finish() async -> Result<URL, Failure> {
        let (writer, frames): (AVAssetWriter?, Int) = queue.sync {
            isFinished = true
            videoInput?.markAsFinished()
            audioInput?.markAsFinished()
            return (self.writer, videoFrames)
        }
        guard let writer else {
            return .failure(Failure(message: "No picture came through from screen recording."))
        }
        guard writer.status == .writing else {
            return .failure(Failure(message: "The video stopped writing: \(writer.error?.localizedDescription ?? "unknown error")"))
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            return .failure(Failure(message: "The video couldn't be finished: \(writer.error?.localizedDescription ?? "unknown error")"))
        }
        videoLog.info("writer finished, \(frames) frames")
        return .success(url)
    }

    private func setUp(firstFrame buffer: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(buffer),
              let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            videoLog.error("couldn't create AVAssetWriter")
            return
        }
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
        guard writer.canAdd(video), writer.canAdd(audio) else {
            videoLog.error("writer can't add inputs for \(size.width)x\(size.height)")
            return
        }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else {
            videoLog.error("startWriting failed: \(writer.error?.localizedDescription ?? "", privacy: .public)")
            return
        }
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(buffer))
        self.writer = writer
        videoInput = video
        audioInput = audio
        firstFrameHost = PerformanceVideoStore.hostNow()
    }
}
