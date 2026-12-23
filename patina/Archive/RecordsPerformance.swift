import SwiftUI
import SwiftData

extension View {
    /// 指揮台用：把這次演出錄下來。右上角 REC 開著時錄成有聲音的影片，曲終自動存進檔案館；
    /// 關著的話曲終畫面上方會有「Keep in Archive」可以只存成績。破個人紀錄時浮出提示。
    func recordsPerformance(_ conductor: Conductor, pieceID: String) -> some View {
        modifier(RecordsPerformance(conductor: conductor, pieceID: pieceID))
    }
}

private struct RecordsPerformance: ViewModifier {
    @ObservedObject var conductor: Conductor
    let pieceID: String

    @EnvironmentObject private var app: AppModel
    @Environment(\.modelContext) private var context
    @StateObject private var recorder = PerformanceRecorder()
    @StateObject private var video = PerformanceVideoRecorder()
    /// 開著：錄影，曲終自動存進檔案館。關著時還是會在記憶體裡記（動畫回放要用），只是不存。
    /// 每次進指揮台都是關的，要錄自己按 REC（不記住上次的選擇，免得一進來就跳錄影權限）。
    @State private var armed = false
    @State private var newRecord = false
    /// 這次曲終存好的那筆；影片錄完後補上檔名。
    @State private var savedEntry: PerformanceEntry?
    /// 曲終後「再錄幾秒 Bravo」的計時；重來或離開時取消，免得停掉下一段錄影。
    @State private var encoreTask: Task<Void, Never>?
    /// 曲終後再錄幾秒（Bravo 動畫）才停。
    private let encoreSeconds = 3.5
    /// 這段錄影已經起奏（有真的在演）；中途離開時也要把影片留下來。
    @State private var performanceBegan = false
    /// 曲終畫面上方顯示影片存到哪了。
    @State private var videoStatus: VideoStatus?

    func body(content: Content) -> some View {
        content
            .environmentObject(recorder)
            .overlay(alignment: .topTrailing) {
                if conductor.finale == nil {
                    RecordToggle(isOn: $armed, isLive: video.isRecording)
                        .padding(.top, 4)
                        .padding(.trailing, 16)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .top) {
                Group {
                    if newRecord {
                        NewRecordBadge()
                    } else if conductor.finale != nil, recorder.lastFinished != nil {
                        if savedEntry != nil {
                            SavedBadge(status: videoStatus) { openArchive() }
                        } else {
                            Button { save() } label: {
                                Label("Keep in Archive", systemImage: "tray.and.arrow.down")
                                    .font(.callout)
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(GlassCapsuleStyle(minHeight: 40))
                        }
                    } else if let error = video.lastError, armed {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Palette.horsehair)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 32)
                            .glassSurface(Capsule())
                    }
                }
                // 貼齊安全區上緣，避開曲終的 Bravo 光環。
                .padding(.top, 0)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            .animation(.spring(duration: 0.6), value: newRecord)
            .animation(.easeInOut(duration: 0.3), value: savedEntry == nil)
            .animation(.easeInOut(duration: 0.3), value: videoStatus)
            .animation(.easeInOut(duration: 0.3), value: conductor.finale == nil)
            .onAppear {
                recorder.onFinish = { _ in
                    guard armed else { return }
                    save()
                    encoreTask?.cancel()
                    encoreTask = Task {
                        try? await Task.sleep(for: .seconds(encoreSeconds))
                        guard !Task.isCancelled else { return }
                        await finishVideo()
                    }
                }
                recorder.attach(to: conductor, pieceID: pieceID)
                if armed { video.start() }
            }
            .onDisappear {
                encoreTask?.cancel()
                recorder.detach()
                // 曲終存好了，或已經起奏、演到一半離開：影片都留下來（存進照片）。
                if savedEntry != nil || performanceBegan, let job = videoJob() {
                    Task { await job.run() }
                } else {
                    video.cancel()
                }
            }
            .onChange(of: recorder.current != nil) { _, began in
                if began { performanceBegan = true }
            }
            .onChange(of: armed) { _, on in
                if on, conductor.finale == nil {
                    video.start()
                } else if !on {
                    video.cancel()
                }
            }
            .onChange(of: conductor.finale == nil) { _, cleared in
                guard cleared else { return }
                encoreTask?.cancel()
                // 重來：上一段錄影還在錄 Bravo 就先收好，再開始錄新的一段。
                newRecord = false
                performanceBegan = false
                videoStatus = nil
                if savedEntry != nil, let job = videoJob() {
                    Task { await job.run() }
                } else {
                    video.cancel()
                }
                savedEntry = nil
                // start 會先等上一段的 ReplayKit 停好才開始。
                if armed { video.start() }
            }
    }

    private func save() {
        guard savedEntry == nil, let log = recorder.lastFinished else { return }
        let result = Archive.save(log, venue: app.venue, in: context, studioPiece: app.pieces[log.pieceID])
        savedEntry = result.entry
        newRecord = result.isNewBest
    }

    /// 停止錄影，把影片接到存好的那一筆，再存一份到「照片」。
    private func finishVideo() async {
        guard let job = videoJob() else { return }
        videoStatus = .saving
        videoStatus = await job.run()
    }

    /// 把正在錄的這段交出來，收尾要用的東西也先抓好：
    /// 離開指揮台後這個畫面已經不在，不能再讀 @StateObject。沒在錄是 nil。
    private func videoJob() -> VideoJob? {
        guard let take = video.takeOver() else { return nil }
        return VideoJob(take: take, entry: savedEntry, context: context, entryHost: recorder.origin)
    }

    private func openArchive() {
        app.path.removeAll()
        app.selectedTab = .archive
    }
}

enum VideoStatus: Equatable {
    case saving
    case saved
    /// 影片存進檔案館了，但沒進照片（沒權限之類）。
    case notInPhotos(String)
    case failed(String)
}

/// 停止一段錄影並存好：接到檔案館那一筆，再複製一份到照片。
private struct VideoJob {
    let take: PerformanceVideoRecorder.Take
    let entry: PerformanceEntry?
    let context: ModelContext
    let entryHost: Double

    @discardableResult
    func run() async -> VideoStatus {
        let name: String
        switch await PerformanceVideoRecorder.save(take, entryHost: entryHost) {
        case .success(let saved): name = saved
        case .failure(let reason): return .failed(reason.message)
        }
        if let entry {
            entry.videoFileName = name
            try? context.save()
        }
        if let problem = await PerformanceVideoStore.saveToPhotos(PerformanceVideoStore.url(for: name)) {
            // 沒有檔案館那一筆（演到一半離開）又進不了照片，就沒地方看了，不要留檔。
            if entry == nil { PerformanceVideoStore.delete(name) }
            return .notInPhotos(problem)
        }
        return .saved
    }
}

/// 指揮台右上角的錄製開關：關著是空心圈，開著是紅點，演奏中錄製時紅點會呼吸。
private struct RecordToggle: View {
    @Binding var isOn: Bool
    let isLive: Bool
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .strokeBorder(isOn ? Color.clear : Palette.horsehair, lineWidth: 1.2)
                    Circle()
                        .fill(Color(hex: 0xC0392B))
                        .opacity(isOn ? (isLive && pulse ? 0.45 : 1) : 0)
                }
                .frame(width: 10, height: 10)
                Text("REC").smallCapsLabel(size: 10, color: Palette.horsehair)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .shadow(color: .black.opacity(0.8), radius: 6)
            .glassSurface(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Keep in Archive")
        .accessibilityValue(isOn ? "On" : "Off")
        .onAppear { updatePulse(isLive) }
        .onChange(of: isLive) { _, live in updatePulse(live) }
    }

    private func updatePulse(_ live: Bool) {
        guard live, !reduceMotion else { pulse = false; return }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
    }
}

/// 曲終後：已存進檔案館；有錄影時也說影片存到哪了。點一下去檔案館。
private struct SavedBadge: View {
    let status: VideoStatus?
    let open: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 8) {
                    if status == .saving {
                        ProgressView().controlSize(.small).tint(Palette.horsehair)
                    } else {
                        Image(systemName: "checkmark")
                    }
                    Text(title)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                }
                .font(.callout)
                .foregroundStyle(Palette.horsehair)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .glassSurface(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Archive")
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Palette.oldIvory)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
    }

    private var title: String {
        switch status {
        case .saving: "Saving video…"
        case .saved: "Video saved to Photos and Archive"
        case .notInPhotos: "Video kept in Archive"
        case .failed, nil: "Kept in Archive"
        }
    }

    private var note: String? {
        switch status {
        case .notInPhotos(let reason), .failed(let reason): reason
        default: nil
        }
    }
}

private struct NewRecordBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "laurel.leading")
            Text("New Personal Best").smallCapsLabel(size: 11, color: Palette.onGold)
            Image(systemName: "laurel.trailing")
        }
        .foregroundStyle(Palette.onGold)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Palette.brushedGold, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
