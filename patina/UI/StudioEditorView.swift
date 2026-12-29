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
    @State private var showRestoreConfirmation = false
    @State private var showClearConfirmation = false
    @State private var showClearAllConfirmation = false
    @State private var lastTapFlash = 0.0
    @State private var studioError: String?
    @State private var originalPlaybackRate: Float = 1.0
    @State private var isPreviewing = false
    @State private var originalClicksEnabled = false
    @State private var didCommitAndDismiss = false
    @State private var showSaveErrorAlert = false

    @State private var pendingRetake: StudioRetake?
    @State private var activeRetake: StudioRetake?

    @FocusState private var padFocused: Bool
    @State private var selectedBeatIndex: Int?
    #if DEBUG
    @State private var didPositionBeatEditor = false
    #endif

    private var hasUnsavedChanges: Bool {
        StudioSavePlan.hasChanges(track: track, title: title, composer: composer, draft: draft)
    }

    @Environment(\.scenePhase) private var scenePhase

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

            ScrollViewReader { proxy in
                ScrollView {
                VStack(spacing: 24) {
                    // --- 頂部資訊 ---
                    VStack(spacing: 8) {
                        HStack {
                            Spacer()
                            Button("Close") {
                                if saveDraft() {
                                    dismiss()
                                } else {
                                    showSaveErrorAlert = true
                                }
                            }
                            .font(.callout)
                            .foregroundStyle(Palette.horsehair)
                        }
                        
                        TextField("Title", text: $title)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.oldIvory)
                            .textFieldStyle(.plain)

                        TextField("Composer", text: $composer)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.oldIvory.opacity(0.7))
                            .textFieldStyle(.plain)

                        Text(ClipInfo.clock(track.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Palette.horsehair)
                    }
                    .padding(.top, 20)

                    if !isTapping, let map = track.beatMap, draft != StudioDraft(map: map) {
                        Button("Restore saved beats") {
                            showRestoreConfirmation = true
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.horsehair)
                        .alert("Restore saved beats?", isPresented: $showRestoreConfirmation) {
                            Button("Restore", role: .destructive) {
                                selectedBeatIndex = nil
                                draft = StudioDraft(map: map)
                            }
                            Button("Keep editing", role: .cancel) { }
                        } message: {
                            Text("This will discard your current beat draft.")
                        }
                    }

                    // --- 設定區 ---
                    VStack(spacing: 16) {
                        Text("Tap the first beat of each bar, or mark every beat.")
                            .font(.callout)
                            .foregroundStyle(Palette.oldIvory.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        HStack {
                            Stepper("Beats per bar: \(draft.beatsPerBar)", value: $draft.beatsPerBar, in: 1...12)
                                .foregroundStyle(Palette.oldIvory)
                        }

                        Picker("Recording speed", selection: $playbackRate) {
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
                            Button {
                                finishTapping()
                            } label: {
                                Text("Stop")
                                    .foregroundStyle(Palette.ebony)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.horsehair)
                        } else {
                            Button {
                                if !draft.taps.isEmpty {
                                    showClearConfirmation = true
                                } else {
                                    startTapping()
                                }
                            } label: {
                                Text("Start recording")
                                    .foregroundStyle(Palette.ebony)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.horsehair)
                            .disabled(audio.lastError != nil)
                        }

                        if !isTapping {
                            Button("Undo") {
                                draft.undo()
                            }
                            .buttonStyle(.bordered)
                            .disabled(draft.taps.isEmpty)

                            Button("Clear") {
                                showClearAllConfirmation = true
                            }
                            .buttonStyle(.bordered)
                            .disabled(draft.taps.isEmpty)
                            .alert("Clear all beats?", isPresented: $showClearAllConfirmation) {
                                Button("Clear", role: .destructive) {
                                    selectedBeatIndex = nil
                                    draft.clear()
                                }
                                Button("Cancel", role: .cancel) { }
                            } message: {
                                Text("This will remove every beat you tapped.")
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .confirmationDialog("Clear beats?", isPresented: $showClearConfirmation) {
                        Button("Clear and record again", role: .destructive) {
                            startTapping()
                        }
                        Button("Cancel", role: .cancel) { }
                    }

                    if !isTapping {
                        reviewSection
                    }

                    if !isTapping {
                        Button {
                            save()
                        } label: {
                            Text("Save track")
                                .foregroundStyle(Palette.ebony)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.horsehair)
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
                } // 垂直捲動區
                #if DEBUG
                .task {
                    guard DebugScreen.current == .studioEditor,
                          track.id == DebugScreen.studioSampleID,
                          !didPositionBeatEditor,
                          draft.taps.indices.contains(3) else { return }
                    didPositionBeatEditor = true
                    padFocused = false
                    selectedBeatIndex = 3
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo("studioBeatEditor", anchor: .center)
                }
                #endif
            } // ScrollViewReader
        } // ZStack
        .interactiveDismissDisabled(hasUnsavedChanges)
        .onAppear {
            originalPlaybackRate = audio.playbackRate
            originalClicksEnabled = audio.clicksEnabled
            audio.load(track.playbackPiece)
            if audio.lastError != nil {
                studioError = "Could not load this audio file."
            }
            #if DEBUG
            padFocused = !(DebugScreen.current == .studioEditor && track.id == DebugScreen.studioSampleID)
            #else
            padFocused = true
            #endif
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && !didCommitAndDismiss {
                _ = persist(.background)
            }
        }
        .onChange(of: draft) { _, _ in
            if isPreviewing { stopPreview() }
            if let index = selectedBeatIndex, !draft.taps.indices.contains(index) {
                selectedBeatIndex = draft.taps.indices.last
            }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if !playing {
                isPreviewing = false
                handleTappingFinished()
            }
        }
        .alert("Save failed", isPresented: $showSaveErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(studioError ?? "An unknown error occurred.")
        }
    }

    // MARK: - 點拍區

    @ViewBuilder
    private var reviewSection: some View {
        let map = currentMap
        let cleaned = draft.cleanedBeats(duration: track.duration)
        
        if draft.taps.count < 2 {
            VStack(spacing: 16) {
                Text("Mark at least two beats to conduct.")
                    .font(.callout)
                    .foregroundStyle(Palette.horsehair)
                    .padding()
                beatEditorSection
            }
        } else {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack {
                        if let map = map {
                            Text("Valid beats: \(map.beats.count)")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(Palette.oldIvory)
                        } else {
                            Text(mapErrorHint(cleaned: cleaned))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        
                        if isPreviewing {
                            Button("Stop preview") { stopPreview() }
                                .font(.callout)
                                .foregroundStyle(Palette.gold)
                        } else {
                            Button("Listen with clicks") { startPreview() }
                                .font(.callout)
                                .foregroundStyle(Palette.gold)
                                .disabled(map == nil)
                        }
                    }
                    
                    beatEditorSection
                    
                    VStack(spacing: 16) {
                        // 首拍索引
                        VStack(alignment: .leading) {
                            Text("First downbeat").font(.caption2).foregroundStyle(Palette.horsehair)
                            if !draft.taps.isEmpty {
                                Stepper("Beat \(draft.firstDownbeat + 1)", value: Binding(
                                    get: { draft.firstDownbeat },
                                    set: { newValue in
                                        let delta = newValue - draft.firstDownbeat
                                        draft.adjustFirstDownbeat(delta: delta)
                                    }
                                ), in: 0...max(0, draft.taps.count - 1))
                                .foregroundStyle(Palette.oldIvory)
                            } else {
                                Text("Beat 1").foregroundStyle(Palette.oldIvory)
                            }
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

    @ViewBuilder
    private var beatEditorSection: some View {
        VStack(spacing: 12) {
            if !draft.taps.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 6) {
                            ForEach(draft.taps.indices, id: \.self) { index in
                                Button {
                                    selectedBeatIndex = index
                                } label: {
                                    beatCircle(index: index)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(index)
                                .accessibilityLabel(beatAccessibilityLabel(for: index))
                                .accessibilityAddTraits(selectedBeatIndex == index ? [.isSelected] : [])
                            }
                        }
                    }
                    .frame(height: 44)
                    .onChange(of: selectedBeatIndex) { _, newIndex in
                        if let index = newIndex, draft.taps.indices.contains(index) {
                            withAnimation {
                                proxy.scrollTo(index, anchor: .center)
                            }
                        }
                    }
                }
            }
            
            if let index = selectedBeatIndex, draft.taps.indices.contains(index) {
                VStack(spacing: 12) {
                    Text(beatInfo(for: index))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(Palette.oldIvory)
                    
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            Button {
                                _ = draft.moveBeat(at: index, direction: .earlier, duration: track.duration)
                            } label: {
                                Text("Earlier")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!draft.canMoveBeat(at: index, direction: .earlier, duration: track.duration))
                            .accessibilityHint("Move beat 10 milliseconds earlier")
                            
                            Button {
                                _ = draft.moveBeat(at: index, direction: .later, duration: track.duration)
                            } label: {
                                Text("Later")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!draft.canMoveBeat(at: index, direction: .later, duration: track.duration))
                            .accessibilityHint("Move beat 10 milliseconds later")
                        }
                        
                        GridRow {
                            Button {
                                if draft.insertBeat(after: index) {
                                    selectedBeatIndex = index + 1
                                }
                            } label: {
                                Text("Add after")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!draft.canInsertBeat(after: index))
                            .accessibilityHint("Insert a beat halfway between this beat and the next")
                            
                            Button(role: .destructive) {
                                if draft.deleteBeat(at: index) {
                                    selectedBeatIndex = draft.taps.isEmpty ? nil : min(index, draft.taps.count - 1)
                                }
                            } label: {
                                Text("Delete")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityHint("Remove the selected beat")
                        }
                        
                        Button {
                            startRetake()
                        } label: {
                            Text("Record from here")
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(Palette.ebony)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.horsehair)
                        .disabled(selectedBeatIndex == nil || isTapping || audio.lastError != nil)
                        .accessibilityHint("Keep the beginning and re-record from the selected beat onwards")
                    }
                    .frame(maxWidth: 300)
                }
            } else {
                Text("Select a beat to edit it.")
                    .font(.callout)
                    .foregroundStyle(Palette.horsehair)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            }
        }
        .id("studioBeatEditor")
        .confirmationDialog("Record from here?", isPresented: Binding(
            get: { pendingRetake != nil },
            set: { if !$0 { pendingRetake = nil } }
        )) {
            Button("Record from here", role: .destructive) {
                confirmRetake()
            }
            Button("Cancel", role: .cancel) {
                pendingRetake = nil
            }
        } message: {
            Text("This will replace the selected beat and all following beats. Earlier beats will be kept.")
        }
    }

    private func beatPosition(for index: Int) -> (bar: Int, beat: Int) {
        let bpb = max(1, draft.beatsPerBar)
        let offset = index - draft.firstDownbeat
        let bar = Int((Double(offset) / Double(bpb)).rounded(.down))
        return (bar + 1, offset - bar * bpb + 1)
    }

    private func beatCircle(index: Int) -> some View {
        let isDownbeat = beatPosition(for: index).beat == 1
        let isSelected = selectedBeatIndex == index
        
        return ZStack {
            if isSelected {
                Circle()
                    .stroke(Palette.gold, lineWidth: 2)
                    .frame(width: 28, height: 28)
            }
            
            Circle()
                .fill(isDownbeat ? Palette.gold : Palette.oldIvory)
                .frame(width: isDownbeat ? 8 : 6, height: isDownbeat ? 8 : 6)
        }
    }

    private func beatInfo(for index: Int) -> String {
        guard draft.taps.indices.contains(index) else { return "Select a beat to edit it." }
        let position = beatPosition(for: index)
        let time = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), draft.taps[index])
        let location = index < draft.firstDownbeat
            ? "Pickup, Beat \(position.beat)"
            : "Bar \(position.bar), Beat \(position.beat)"
        return "\(location) · \(time) s"
    }

    private func beatAccessibilityLabel(for index: Int) -> String {
        let total = draft.taps.count
        let position = beatPosition(for: index)
        let time = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), draft.taps[index])
        let location = index < draft.firstDownbeat
            ? "Pickup, Beat \(position.beat)"
            : "Bar \(position.bar), Beat \(position.beat)"
        let isDownbeat = position.beat == 1
        
        var label = "Beat \(index + 1) of \(total), \(location), \(time) s"
        if isDownbeat {
            label += ", Downbeat"
        }
        return label
    }

    private func mapErrorHint(cleaned: [Double]) -> String {
        if cleaned.count < 2 {
            return "At least two valid beats are required."
        }
        if draft.resolvedFirstDownbeat(duration: track.duration) == nil {
            return "Adjust the first downbeat or timing offset."
        }
        return "The beat map is invalid."
    }

    // Removed old beatCircle(index:startIdx:map:)
    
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
                                
                                Text("Get ready. The music will start soon.")
                                    .foregroundStyle(Palette.oldIvory.opacity(0.6))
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
                                let isReady = activeRetake == nil || activeRetake?.accepts(audio.audibleSourceTime ?? -1.0) == true
                                if isReady {
                                    Text("Tap here or press the space bar.")
                                        .font(.callout)
                                        .foregroundStyle(Palette.oldIvory.opacity(0.6))
                                } else {
                                    Text("Get ready. Start tapping at the selected beat.")
                                        .font(.callout)
                                        .foregroundStyle(Palette.oldIvory.opacity(0.6))
                                }
                            } else {
                                Text("Press Start recording.")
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
            studioError = "Could not start playback. Please try again."
        }
    }

    private func stopPreview() {
        audio.stop()
        isPreviewing = false
    }

    private func startTapping() {
        if isPreviewing { stopPreview() }
        
        selectedBeatIndex = nil
        draft.clear()
        activeRetake = nil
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
            studioError = "Could not start playback. Please try again."
        }
    }

    private func startRetake() {
        guard let index = selectedBeatIndex,
              let retake = StudioRetake(draft: draft, index: index, duration: track.duration) else {
            return
        }
        pendingRetake = retake
    }

    private func confirmRetake() {
        guard let plan = pendingRetake else { return }
        pendingRetake = nil
        
        // 再次核對索引與時間
        guard let currentRetake = StudioRetake(draft: draft, index: plan.index, duration: track.duration) else {
            studioError = "Invalid retake point."
            return
        }
        
        var retakeDraft = draft
        if !retakeDraft.truncateForRecording(from: currentRetake.index) {
            studioError = "Failed to truncate draft."
            return
        }
        
        // 停止試聽、關掉 clicks、沿用 playbackRate
        if isPreviewing { stopPreview() }
        audio.clicksEnabled = false
        audio.playbackRate = playbackRate
        
        audio.play(fromSourceTime: plan.playbackStart)
        
        if audio.isPlaying {
            draft = retakeDraft
            activeRetake = currentRetake
            selectedBeatIndex = nil
            isTapping = true
            padFocused = true
            countdownEnd = 0
            studioError = nil
        } else {
            studioError = "Could not start playback. Please try again."
        }
    }

    private func recordTap() {
        guard isTapping, let t = audio.audibleSourceTime else { return }
        
        // 重錄期間：必須通過 accepts 且不使用倒數容錯
        if let retake = activeRetake {
            guard retake.accepts(t) else { return }
        } else {
            // 一般錄製：使用倒數容錯
            guard AudioManager.now() > countdownEnd - 0.3 else { return }
        }
        
        let previousCount = draft.taps.count
        draft.record(t, duration: track.duration)
        if draft.taps.count > previousCount {
            lastTapFlash = AudioManager.now()
        }
    }

    private func finishTapping() {
        audio.stop()
        handleTappingFinished()
    }

    private func handleTappingFinished() {
        guard isTapping else { return }
        isTapping = false
        activeRetake = nil
        _ = persist(.background)
    }

    private func save() {
        if isPreviewing { stopPreview() }
        if persist(.commit) {
            dismiss()
        }
    }

    @discardableResult
    private func saveDraft() -> Bool {
        return persist(.close)
    }

    private func persist(_ intent: StudioSavePlan.Intent) -> Bool {
        do {
            let result = try StudioSavePlan.execute(
                track: track,
                title: title,
                composer: composer,
                draft: draft,
                intent: intent,
                didCommit: didCommitAndDismiss,
                write: { updatedTrack in
                    try app.saveStudioTrack(updatedTrack)
                }
            )
            
            if let updatedTrack = result.track {
                track = updatedTrack
                studioError = nil
            }
            
            if result.isCommit {
                didCommitAndDismiss = true
            }
            
            return result.canDismiss
        } catch {
            if let failure = error as? StudioSavePlan.Failure {
                switch failure {
                case .emptyTitle: studioError = "Title cannot be empty."
                case .invalidMap: studioError = "An invalid beat map cannot replace the saved version."
                }
            } else {
                studioError = "Could not save this track. Please try again."
            }
            return false
        }
    }
}
