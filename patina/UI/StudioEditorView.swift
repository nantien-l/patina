import SwiftUI

/// 樂曲工作室編輯器：讓使用者跟著音樂點拍，建立自己的拍點地圖。
struct StudioEditorView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @EnvironmentObject var app: AppModel
    @ObservedObject var audio: AudioManager

    @State var track: StudioTrack

    @State private var title: String
    @State private var composer: String
    @State private var draft: StudioDraft
    @State private var isTapping = false
    @State private var countdownEnd = 0.0
    @State private var playbackRate: Float = 0.75
    @GestureState private var padPressed = false
    @State private var showClearConfirmation = false
    @State private var lastTapFlash = 0.0
    @State private var studioError: String?
    @State private var originalPlaybackRate: Float = 1.0
    @State private var isPreviewing = false
    @State private var originalClicksEnabled = false
    @State private var didCommitAndDismiss = false
    @State private var showSaveErrorAlert = false

    @FocusState private var padFocused: Bool

    private var hasUnsavedChanges: Bool {
        let baselineDraft = track.draft ?? StudioDraft(map: track.beatMap)
        return title != track.title || 
               composer != track.composer || 
               draft != baselineDraft
    }

    init(track: StudioTrack, audio: AudioManager) {
        self._track = State(initialValue: track)
        self._audio = ObservedObject(wrappedValue: audio)
        self._title = State(initialValue: track.title)
        self._composer = State(initialValue: track.composer)
        self._draft = State(initialValue: track.draft ?? StudioDraft(map: track.beatMap))
    }

    var body: some View {
        ZStack {
            EbonyBackground()

            ScrollView {
                VStack(spacing: 24) {
                    // --- 頂部資訊 ---
                    VStack(spacing: 8) {
                        HStack {
                            Spacer()
                            Button("關閉") {
                                if saveDraft() {
                                    dismiss()
                                } else {
                                    showSaveErrorAlert = true
                                }
                            }
                            .font(.callout)
                            .foregroundStyle(Palette.horsehair)
                        }
                        
                        TextField("曲名", text: $title)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.oldIvory)
                            .textFieldStyle(.plain)

                        TextField("作曲家", text: $composer)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.oldIvory.opacity(0.7))
                            .textFieldStyle(.plain)

                        Text(ClipInfo.clock(track.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Palette.horsehair)
                    }
                    .padding(.top, 20)

                    // --- 設定區 ---
                    VStack(spacing: 16) {
                        Text("Tap the first beat of each bar, or mark every beat.")
                            .font(.callout)
                            .foregroundStyle(Palette.oldIvory.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        HStack {
                            Stepper("每小節 \(draft.beatsPerBar) 拍", value: $draft.beatsPerBar, in: 1...12)
                                .foregroundStyle(Palette.oldIvory)
                        }

                        Picker("錄製速度", selection: $playbackRate) {
                            Text("0.5x").tag(Float(0.5))
                            Text("0.75x").tag(Float(0.75))
                            Text("1.0x").tag(Float(1.0))
                        }
                        .pickerStyle(.segmented)
                        .disabled(isTapping)
                    }
                    .padding(20)
                    .lacquerCard(cornerRadius: 24, fill: Palette.frog)
                    .frame(maxWidth: 400)

                    // --- 點拍區 ---
                    tapPad
                        .frame(minHeight: 200)

                    // --- 操作區 ---
                    HStack(spacing: 16) {
                        if isTapping {
                            Button("停止") { finishTapping() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("開始錄製") {
                                if !draft.taps.isEmpty {
                                    showClearConfirmation = true
                                } else {
                                    startTapping()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(audio.lastError != nil)
                        }

                        if !isTapping {
                            Button("撤銷") {
                                draft.undo()
                            }
                            .buttonStyle(.bordered)
                            .disabled(draft.taps.isEmpty)

                            Button("清空") {
                                draft.clear()
                            }
                            .buttonStyle(.bordered)
                            .disabled(draft.taps.isEmpty)
                        }
                    }
                    .buttonStyle(.bordered)
                    .confirmationDialog("清空拍點？", isPresented: $showClearConfirmation) {
                        Button("清空並重新錄製", role: .destructive) {
                            startTapping()
                        }
                        Button("取消", role: .cancel) { }
                    }

                    if !isTapping {
                        reviewSection
                    }

                    if !isTapping {
                        Button("儲存曲目") { save() }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 8)
                    }

                    if let studioError {
                        Text(studioError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .transition(.opacity)
                    }
                }
                .padding()
            }
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .onAppear {
            originalPlaybackRate = audio.playbackRate
            originalClicksEnabled = audio.clicksEnabled
            audio.load(track.playbackPiece)
            studioError = audio.lastError
            padFocused = true
        }
        .onDisappear {
            if !didCommitAndDismiss {
                saveDraft()
            }
            if isPreviewing { stopPreview() }
            audio.stop()
            audio.playbackRate = originalPlaybackRate
            audio.clicksEnabled = originalClicksEnabled
        }
        .onChange(of: draft) { _, _ in
            if isPreviewing { stopPreview() }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if !playing {
                isTapping = false
                isPreviewing = false
            }
        }
        .alert("儲存失敗", isPresented: $showSaveErrorAlert) {
            Button("確定", role: .cancel) { }
        } message: {
            Text(studioError ?? "發生未知錯誤")
        }
    }

    // MARK: - 點拍區

    @ViewBuilder
    private var reviewSection: some View {
        let map = currentMap
        let beats = draft.previewBeats(duration: track.duration)
        let cleaned = draft.cleanedBeats(duration: track.duration)
        
        if draft.taps.count < 2 {
            VStack(spacing: 16) {
                Text("Mark at least two beats to conduct.")
                    .font(.callout)
                    .foregroundStyle(Palette.horsehair)
                    .padding()
            }
        } else {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack {
                        if let map = map {
                            Text("有效拍點：\(map.beats.count)")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(Palette.oldIvory)
                        } else {
                            Text(mapErrorHint(cleaned: cleaned))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        
                        if isPreviewing {
                            Button("停止試聽") { stopPreview() }
                                .font(.callout)
                                .foregroundStyle(Palette.gold)
                        } else {
                            Button("Listen with clicks") { startPreview() }
                                .font(.callout)
                                .foregroundStyle(Palette.gold)
                                .disabled(map == nil)
                        }
                    }
                    
                    // 拍點預覽圖
                    if let map = map {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                let startIdx = map.beats.count - beats.count
                                ForEach(0..<beats.count, id: \.self) { i in
                                    beatCircle(index: i, startIdx: startIdx, map: map)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("最近 \(beats.count) 拍，其中每小節第一拍以金黃色標記。")
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(0..<beats.count, id: \.self) { _ in
                                    Circle()
                                        .fill(Palette.oldIvory.opacity(0.4))
                                        .frame(width: 6, height: 6)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(0.5)
                    }
                    
                    VStack(spacing: 16) {
                        // 首拍索引
                        VStack(alignment: .leading) {
                            Text("首拍索引").font(.caption2).foregroundStyle(Palette.horsehair)
                            Stepper("第 \(draft.firstDownbeat + 1) 拍", value: $draft.firstDownbeat, in: 0...max(0, draft.taps.count - 1))
                                .foregroundStyle(Palette.oldIvory)
                        }
                        
                        // 平移校正
                        VStack(alignment: .leading) {
                            Text("Timing offset").font(.caption2).foregroundStyle(Palette.horsehair)
                            HStack {
                                Text("\(draft.shiftMs > 0 ? "+" : "")\(Int(draft.shiftMs))ms")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Palette.oldIvory)
                                
                                Slider(value: $draft.shiftMs, in: -300...300, step: 5)
                                    .tint(Palette.gold)
                                
                                Button("Reset") { draft.shiftMs = 0 }
                                    .font(.caption)
                                    .foregroundStyle(Palette.horsehair)
                            }
                        }
                    }
                }
                .padding(16)
                .background(Palette.frog.opacity(0.3))
                .cornerRadius(16)
            }
        }
    }

    private func mapErrorHint(cleaned: [Double]) -> String {
        if cleaned.count < 2 {
            return "有效拍點不足兩個"
        }
        if draft.resolvedFirstDownbeat(duration: track.duration) == nil {
            return "強拍定位失效，請調整首拍索引或平移量"
        }
        return "拍點地圖無效"
    }

    private func beatCircle(index: Int, startIdx: Int, map: BeatMap) -> some View {
        let bIdx = startIdx + index
        let isDownbeat = map.isDownbeat(bIdx)
        
        return Circle()
            .fill(isDownbeat ? Palette.gold : Palette.oldIvory.opacity(0.4))
            .frame(width: isDownbeat ? 8 : 6, height: isDownbeat ? 8 : 6)
    }

    private var currentMap: BeatMap? {
        draft.makeMap(duration: track.duration)
    }

    private var currentPosition: String {
        guard let now = audio.audibleSourceTime else { return "---" }
        
        let beats: [Double]
        let bpb: Int
        let firstDownbeat: Int
        
        if isTapping {
            beats = draft.taps
            bpb = draft.beatsPerBar
            firstDownbeat = draft.firstDownbeat
        } else if let map = audio.piece?.beatMap {
            beats = map.beats
            bpb = map.beatsPerBar
            firstDownbeat = map.firstDownbeat
        } else {
            beats = track.beatMap?.beats ?? []
            bpb = track.beatMap?.beatsPerBar ?? 1
            firstDownbeat = track.beatMap?.firstDownbeat ?? 0
        }
        
        if beats.isEmpty { return "---" }
        
        let beatIndex = beats.lastIndex(where: { $0 <= now }) ?? -1
        let relativeBeatIndex = beatIndex - firstDownbeat
        
        if relativeBeatIndex < 0 {
            return "Pickup"
        }
        
        let bar = (relativeBeatIndex / bpb) + 1
        let beat = (relativeBeatIndex % bpb) + 1
        
        return "Bar \(bar), Beat \(beat)"
    }

    private var tapPad: some View {
        TimelineView(.animation) { _ in
            let now = AudioManager.now()
            let glow = reduceMotion ? 0 : max(0, 1 - (now - lastTapFlash) / 0.25)
            
            RoundedRectangle(cornerRadius: 32)
                .fill(Palette.gold.opacity(0.12 + 0.5 * glow))
                .overlay {
                    VStack(spacing: 8) {
                        if isTapping && now < countdownEnd {
                            let progress = 1.0 - (countdownEnd - now) / 3.0
                            VStack(spacing: 8) {
                                Text("\(Int((countdownEnd - now).rounded(.up)))")
                                    .font(.system(size: 72, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Palette.oldIvory)
                                
                                ProgressView(value: progress)
                                    .progressViewStyle(.linear)
                                    .frame(width: 120)
                                    .tint(Palette.oldIvory)
                                
                                Text("準備，音樂即將開始").foregroundStyle(Palette.oldIvory.opacity(0.6))
                            }
                        } else {
                            VStack(spacing: 4) {
                                Text("\(draft.taps.count)")
                                    .font(.system(size: 72, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Palette.oldIvory)
                                
                                Text(currentPosition)
                                    .font(.title3.monospacedDigit())
                                    .foregroundStyle(Palette.oldIvory.opacity(0.6))
                            }
                            
                            if isTapping {
                                Text("點擊此處，或按空白鍵")
                                    .font(.callout)
                                    .foregroundStyle(Palette.oldIvory.opacity(0.6))
                            } else {
                                Text("按下「開始錄製」")
                                    .font(.callout)
                                    .foregroundStyle(Palette.oldIvory.opacity(0.6))
                            }
                        }
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($padPressed) { value, state, _ in
                    state = true
                }
        )
        .onChange(of: padPressed) { _, pressed in
            if pressed {
                recordTap()
            }
        }
        .focusable()
        .focused($padFocused)
        .onKeyPress(.space, phases: .down) { _ in
            recordTap()
            return .handled
        }
    }

    // MARK: - 邏輯

    private func startPreview() {
        guard let map = currentMap else { return }
        
        audio.replaceBeatMap(map)
        audio.clicksEnabled = true
        audio.playbackRate = 1.0
        audio.play(fromSourceTime: 0)
        
        if audio.isPlaying {
            isPreviewing = true
            studioError = nil
        } else {
            isPreviewing = false
            studioError = audio.lastError ?? "播放失敗"
        }
    }

    private func stopPreview() {
        audio.stop()
        isPreviewing = false
    }

    private func startTapping() {
        if isPreviewing { stopPreview() }
        
        draft.clear()
        audio.clicksEnabled = false
        audio.playbackRate = playbackRate
        countdownEnd = AudioManager.now() + 3
        audio.play(fromSourceTime: 0, soundingAt: countdownEnd)
        
        if audio.isPlaying {
            isTapping = true
            padFocused = true
            studioError = nil
        } else {
            isTapping = false
            studioError = audio.lastError ?? "播放失敗"
        }
    }

    private func recordTap() {
        guard isTapping, AudioManager.now() > countdownEnd - 0.3,
              let t = audio.audibleSourceTime else { return }
        
        let previousCount = draft.taps.count
        draft.record(t, duration: track.duration)
        if draft.taps.count > previousCount {
            lastTapFlash = AudioManager.now()
        }
    }

    private func finishTapping() {
        audio.stop()
        isTapping = false
    }

    private func save() {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            studioError = "標題不能空白"
            return
        }

        if isPreviewing { stopPreview() }

        let map = draft.makeMap(duration: track.duration)
        
        // 驗證：沒有有效地圖時不可覆蓋已完成版本
        if map == nil && track.beatMap != nil {
            studioError = "拍點地圖無效，無法覆蓋已完成的版本"
            return
        }

        var updatedTrack = track
        updatedTrack.title = title
        updatedTrack.composer = composer
        if let map = map {
            updatedTrack.beatMap = map
            updatedTrack.draft = nil // 正式儲存後清除草稿
            didCommitAndDismiss = true
        } else {
            updatedTrack.draft = draft
        }

        do {
            try app.saveStudioTrack(updatedTrack)
            track = updatedTrack
            studioError = nil
            if map != nil {
                dismiss()
            }
        } catch {
            studioError = "儲存失敗：\(error.localizedDescription)"
        }
    }

    @discardableResult
    private func saveDraft() -> Bool {
        if didCommitAndDismiss { return true }
        if !hasUnsavedChanges { return true }
        
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            studioError = "標題不能空白"
            return false
        }
        
        var updatedTrack = track
        updatedTrack.title = title
        updatedTrack.composer = composer
        
        if draft != (track.draft ?? StudioDraft(map: track.beatMap)) {
            updatedTrack.draft = draft
        }
        
        do {
            try app.saveStudioTrack(updatedTrack)
            track = updatedTrack
            studioError = nil
            return true
        } catch {
            studioError = "儲存失敗：\(error.localizedDescription)"
            return false
        }
    }
}
