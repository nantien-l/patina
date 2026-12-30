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
    /// 剛錄完的一小段時間不收觸控：最後一拍或連按 Finish 不能落到同一位置的 Save。
    @State private var isSettling = false
    @State private var countdownEnd = 0.0
    /// 錄製暫停時停在錄音的第幾秒；沒有暫停是 nil。
    @State private var pausedAt: Double?
    /// 暫停後接回去的設定；沒有暫停過是 nil。
    @State private var activeResume: StudioResume?
    @State private var playbackRate: Float = 0.75
    @State private var showRestoreConfirmation = false
    @State private var showClearAllConfirmation = false
    @State private var lastTapFlash = 0.0
    @State private var studioError: String?
    @State private var originalPlaybackRate: Float = 1.0
    @State private var isPreviewing = false
    @State private var originalClicksEnabled = false
    @State private var didCommitAndDismiss = false
    @State private var showSaveErrorAlert = false

    /// 還沒打到曲尾：主要動作是接著錄。只在進來和錄完時判斷，修拍途中按鈕才不會換來換去。
    @State private var isUnfinished: Bool
    /// 沒錄完時按了 Edit beats，改看逐拍修改的畫面。
    @State private var isEditingBeats = false

    @State private var pendingRetake: StudioRetake?
    @State private var activeRetake: StudioRetake?

    @State private var selectedBeatIndex: Int?
    /// 進度條翻到的段落起點；nil 時跟著音樂走。
    @State private var browseStart: Double?

    private var hasUnsavedChanges: Bool {
        StudioSavePlan.hasChanges(track: track, title: title, composer: composer, draft: draft)
    }

    @Environment(\.scenePhase) private var scenePhase

    init(track: StudioTrack, audio: AudioManager) {
        self._track = State(initialValue: track)
        self._audio = ObservedObject(wrappedValue: audio)
        self._title = State(initialValue: track.title)
        self._composer = State(initialValue: track.composer)
        let draft = track.draft ?? StudioDraft(map: track.beatMap)
        self._draft = State(initialValue: draft)
        // 存過檔也一樣判斷：只打到一半就存的，回來要能接著錄。
        let unfinished = draft.isUnfinished(duration: track.duration)
        self._isUnfinished = State(initialValue: unfinished)
        // 打開就先選好一拍，修拍的工具才看得到。
        self._selectedBeatIndex = State(initialValue: unfinished || draft.taps.isEmpty ? nil : 0)
    }

    var body: some View {
        ZStack {
            if isTapping {
                recordingScreen
                    .transition(.opacity)
            } else {
                editorScreen
                    .allowsHitTesting(!isSettling)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: isTapping)
        .background {
            ZStack(alignment: .top) {
                EbonyBackground()
                WindingStrip(winding: .sapphire)
                    .frame(height: 6)
            }
            .ignoresSafeArea()
        }
        // 錄製中連點不能把整頁滑掉。
        .interactiveDismissDisabled(isTapping || hasUnsavedChanges)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            originalPlaybackRate = audio.playbackRate
            originalClicksEnabled = audio.clicksEnabled
            audio.load(track.playbackPiece)
            if audio.lastError != nil {
                studioError = "Could not load this audio file."
            }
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
                // 接電話或切到別的 App 時音樂會停，錄製先暫停，回來由使用者按 Resume。
                pauseTapping()
                _ = persist(.background)
            }
        }
        .onReceive(audio.interruptions) { pauseTapping() }
        .onChange(of: draft) { _, _ in
            if isPreviewing { stopPreview() }
            if let index = selectedBeatIndex, !draft.taps.indices.contains(index) {
                selectedBeatIndex = draft.taps.indices.last
            }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if !playing {
                isPreviewing = false
                // 暫停也會停止播放，但錄製還沒結束。
                if pausedAt == nil { handleTappingFinished() }
            }
        }
        .alert("Save failed", isPresented: $showSaveErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(studioError ?? "An unknown error occurred.")
        }
    }

    // MARK: - 錄製中

    private var recordingScreen: some View {
        StudioRecordingView(
            title: title,
            duration: track.duration,
            speed: speedLabel(playbackRate),
            retakeBeat: activeRetake.map { $0.index + 1 },
            beatCount: draft.taps.count,
            beatsPerBar: draft.beatsPerBar,
            beatInBar: draft.taps.isEmpty ? nil : beatPosition(for: draft.taps.count - 1).beat - 1,
            position: draft.taps.isEmpty ? "" : positionText(for: draft.taps.count - 1),
            // 暫停時畫面不再更新，亮光要直接收掉，不能停在半路。
            lastTap: pausedAt == nil ? lastTapFlash : 0,
            canUndo: draft.taps.count > (activeRetake?.index ?? 0),
            isPaused: pausedAt != nil,
            resumeError: pausedAt == nil ? nil : studioError,
            snapshot: recordingSnapshot,
            onTap: recordTap,
            onUndo: { if isTapping { undoLastBeat() } },
            onPause: { if pausedAt == nil { pauseTapping() } else { resumeTapping() } },
            onFinish: finishTapping,
            timeline: AnyView(recordingTimeline)
        )
    }

    private func recordingSnapshot() -> StudioRecordingView.Snapshot {
        let now = AudioManager.now()
        let heard = audio.audibleSourceTime ?? pausedAt ?? 0
        var left: Double?
        if pausedAt != nil {
            left = nil
        } else if let retake = activeRetake, draft.taps.count <= retake.index {
            // 倒數到原本那一拍；提前收拍的一小段不影響倒數。
            if heard < retake.targetTime { left = (retake.targetTime - heard) / Double(max(0.1, audio.playbackRate)) }
        } else if let gate = activeResume?.acceptFrom {
            if heard < gate { left = (gate - heard) / Double(max(0.1, audio.playbackRate)) }
        } else if now < countdownEnd {
            left = countdownEnd - now
        }
        return .init(secondsLeft: left, elapsed: min(max(0, heard), track.duration), now: now)
    }

    private var recordingTimeline: some View {
        VStack(spacing: 8) {
            timelineView
            Group {
                if let index = selectedBeatIndex, draft.taps.indices.contains(index) {
                    HStack(spacing: 4) {
                        beatStepper(for: index)
                        Button {
                            deleteWhileRecording(index)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(Palette.varnishLight)
                        }
                        .buttonStyle(GlassCircleStyle())
                        .accessibilityLabel("Delete beat \(index + 1)")
                    }
                } else {
                    Text("Wrong beat? Tap its mark to remove it.")
                        .font(.caption)
                        .foregroundStyle(Palette.oldIvory)
                }
            }
            // 固定高度：選取時點拍區才不會跳動。
            .frame(height: 48)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .lacquerCard(cornerRadius: 24, fill: Palette.prussian)
    }

    // MARK: - 準備與編輯

    private var editorScreen: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 20)
                .padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if draft.taps.isEmpty {
                        introCard
                        barCard
                        speedSection
                    } else if showsProgress {
                        progressCard
                        speedSection
                    } else {
                        beatsCard
                        barCard
                        // 沒錄完的，速度在前一個畫面選。
                        if !isUnfinished { speedSection }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            bottomBar
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    private var topBar: some View {
        HStack {
            Button {
                if saveDraft() {
                    dismiss()
                } else {
                    showSaveErrorAlert = true
                }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Close")

            Spacer()

            if !draft.taps.isEmpty || canRestore {
                Menu {
                    Button("Undo last beat", systemImage: "arrow.uturn.backward") { undoLastBeat() }
                        .disabled(draft.taps.isEmpty)
                    if canRestore {
                        Button("Restore saved beats", systemImage: "clock.arrow.circlepath") { showRestoreConfirmation = true }
                    }
                    Button("Start over", systemImage: "arrow.counterclockwise", role: .destructive) { showClearAllConfirmation = true }
                        .disabled(draft.taps.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.horsehair)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .glassSurface(Circle(), interactive: true)
                }
                .accessibilityLabel("Beat options")
            }
        }
        .alert("Restore saved beats?", isPresented: $showRestoreConfirmation) {
            Button("Restore", role: .destructive) {
                selectedBeatIndex = nil
                draft = StudioDraft(map: track.beatMap)
                isUnfinished = draft.isUnfinished(duration: track.duration)
                isEditingBeats = false
                if !isUnfinished { selectBeat(0) }
            }
            Button("Keep editing", role: .cancel) { }
        } message: {
            Text("This will discard your current beat draft.")
        }
    }

    private var canRestore: Bool {
        guard let map = track.beatMap else { return false }
        return draft != StudioDraft(map: map)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Studio").eyebrow()
            TextField("Title", text: $title, prompt: Text("Title").foregroundStyle(Palette.faint))
                .font(.pingFang(size: 32, weight: .light, relativeTo: .largeTitle))
                .foregroundStyle(Palette.horsehair)
                .textFieldStyle(.plain)
            TextField("Composer", text: $composer, prompt: Text("Add composer").foregroundStyle(Palette.faint))
                .font(.serif(.body).italic())
                .foregroundStyle(Palette.oldIvory)
                .textFieldStyle(.plain)
            if let studioError {
                Label(studioError, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.varnishLight)
                    .padding(.top, 6)
            }
        }
    }

    /// 還沒有拍點：說明接下來會發生什麼事。
    private var introCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Make it yours").smallCapsLabel(color: Palette.azure)
                Text("Tap along to the music")
                    .font(.pingFang(size: 24, weight: .light, relativeTo: .title2))
                    .foregroundStyle(Palette.horsehair)
            }
            VStack(alignment: .leading, spacing: 10) {
                introStep("timer", "A count of three, then the music plays.")
                introStep("hand.tap", "Tap the screen on the beat.")
                introStep("slider.horizontal.3", "Listen back and fix any beat.")
            }
            fact(ClipInfo.clock(track.duration), "clock")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lacquerCard(cornerRadius: 24, fill: Palette.prussian)
    }

    private var showsProgress: Bool { isUnfinished && !isEditingBeats }

    /// 錄到一半：只說錄到哪裡，接著錄或修拍都在底部。
    private var progressCard: some View {
        let last = draft.taps.last ?? 0
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("In progress").smallCapsLabel(color: Palette.azure)
                Text(draft.taps.count == 1 ? "1 beat so far" : "\(draft.taps.count) beats so far")
                    .font(.pingFang(size: 28, weight: .light, relativeTo: .title))
                    .monospacedDigit()
                    .foregroundStyle(Palette.horsehair)
            }
            VStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.horsehair.opacity(0.14))
                        Capsule().fill(Palette.saffron)
                            .frame(width: max(6, geo.size.width * min(1, last / max(0.001, track.duration))))
                    }
                }
                .frame(height: 6)
                HStack {
                    Text("Stopped at \(ClipInfo.clock(last))")
                    Spacer()
                    Text(ClipInfo.clock(track.duration))
                }
                .font(.serif(.subheadline))
                .monospacedDigit()
                .foregroundStyle(Palette.oldIvory)
            }
            Text("Continue plays the last few seconds first, so you can find the beat again.")
                .font(.footnote)
                .foregroundStyle(Palette.horsehair.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lacquerCard(cornerRadius: 24, fill: Palette.prussian)
        .accessibilityElement(children: .combine)
    }

    private func introStep(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(Palette.goldLight)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Palette.horsehair.opacity(0.9))
        }
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(Palette.horsehair.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Palette.ebony.opacity(0.35)))
    }

    // MARK: - 小節與速度

    private var barCard: some View {
        VStack(spacing: 0) {
            settingRow("Beats in a bar",
                       detail: draft.beatsPerBar == 1 ? "Tap once at the start of each bar" : "Tap every beat") {
                valueStepper("\(draft.beatsPerBar)", name: "Beats in a bar",
                             canDecrease: draft.beatsPerBar > 1, canIncrease: draft.beatsPerBar < 12) {
                    draft.beatsPerBar += $0
                }
            }
            if draft.taps.count >= 2 {
                Hairline()
                settingRow("First downbeat", detail: "Where bar 1 begins") {
                    valueStepper("\(draft.firstDownbeat + 1)", name: "First downbeat",
                                 canDecrease: draft.firstDownbeat > 0,
                                 canIncrease: draft.firstDownbeat < draft.taps.count - 1) {
                        draft.adjustFirstDownbeat(delta: $0)
                    }
                }
                Hairline()
                VStack(spacing: 8) {
                    settingRow("Timing offset", detail: "Move every beat together") {
                        HStack(spacing: 10) {
                            if draft.shiftMs != 0 {
                                Button("Reset") { draft.shiftMs = 0 }
                                    .font(.footnote)
                                    .foregroundStyle(Palette.gold)
                                    .frame(minHeight: 44)
                            }
                            Text("\(draft.shiftMs > 0 ? "+" : "")\(Int(draft.shiftMs)) ms")
                                .font(.serif(.title3))
                                .monospacedDigit()
                                .foregroundStyle(Palette.horsehair)
                        }
                    }
                    Slider(value: $draft.shiftMs, in: -300...300, step: 5)
                        .tint(Palette.gold)
                        .accessibilityLabel("Timing offset")
                        .accessibilityValue("\(Int(draft.shiftMs)) milliseconds")
                        .padding(.bottom, 12)
                }
            }
        }
        .padding(.horizontal, 18)
        .lacquerCard(cornerRadius: 22)
    }

    private func settingRow<Value: View>(_ title: String, detail: String, @ViewBuilder value: () -> Value) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.pingFang(size: 17, weight: .light, relativeTo: .body))
                    .foregroundStyle(Palette.horsehair)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.oldIvory)
            }
            Spacer(minLength: 12)
            value()
        }
        .padding(.vertical, 10)
    }

    private func valueStepper(_ value: String, name: String, canDecrease: Bool, canIncrease: Bool,
                              change: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 2) {
            roundButton("minus", enabled: canDecrease) { change(-1) }
            Text(value)
                .font(.serif(.title2))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
                .frame(minWidth: 36)
            roundButton("plus", enabled: canIncrease) { change(1) }
        }
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            if direction == .increment, canIncrease { change(1) }
            if direction == .decrement, canDecrease { change(-1) }
        }
    }

    private func roundButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Palette.goldLight)
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(Palette.goldLight.opacity(0.4), lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private var speedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recording speed").sectionTitle(size: 20)
            HStack(spacing: 10) {
                ForEach([(Float(0.5), "Slow"), (0.75, "Relaxed"), (1, "Original")], id: \.0) { rate, name in
                    speedTile(rate, name)
                }
            }
        }
    }

    private func speedTile(_ rate: Float, _ name: String) -> some View {
        let selected = playbackRate == rate
        return Button {
            withAnimation(.snappy) { playbackRate = rate }
        } label: {
            VStack(spacing: 3) {
                Text(speedLabel(rate))
                    .font(.serif(.title3))
                    .foregroundStyle(Palette.horsehair)
                Text(name)
                    .font(.caption)
                    .foregroundStyle(selected ? Palette.azure : Palette.oldIvory)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background {
                LinearGradient(colors: [Palette.sapphireLight, Palette.sapphireDeep],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(selected ? 1 : 0)
            }
            .lacquerCard(cornerRadius: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Palette.saffron.opacity(selected ? 0.6 : 0), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(speedLabel(rate))")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func speedLabel(_ rate: Float) -> String {
        rate == 1 ? "1×" : rate == 0.5 ? "0.5×" : "0.75×"
    }

    // MARK: - 底部

    private var bottomBar: some View {
        Group {
            if draft.taps.isEmpty {
                Button { startTapping() } label: {
                    Text("Record").frame(maxWidth: .infinity)
                }
                .buttonStyle(ViolinVarnishStyle())
                .disabled(audio.lastError != nil)
            } else if isUnfinished {
                HStack(spacing: 12) {
                    if isEditingBeats {
                        Button { if !isTapping { save() } } label: {
                            Text("Save").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassCapsuleStyle(minHeight: 56))
                        .disabled(currentMap == nil)
                        .opacity(currentMap == nil ? 0.4 : 1)
                    } else {
                        Button {
                            if !isTapping {
                                isEditingBeats = true
                                selectBeat(draft.taps.count - 1)
                            }
                        } label: {
                            Text("Edit beats").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassCapsuleStyle(minHeight: 56))
                    }
                    Button { if !isTapping { continueTapping() } } label: {
                        Text("Continue").frame(maxWidth: .infinity)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .buttonStyle(ViolinVarnishStyle())
                    .disabled(audio.lastError != nil)
                }
            } else {
                Button { if !isTapping { save() } } label: {
                    Text(track.beatMap != nil && track.draft == nil && !hasUnsavedChanges ? "Done" : "Save")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ViolinVarnishStyle())
                .disabled(currentMap == nil)
            }
        }
        .alert("Start over?", isPresented: $showClearAllConfirmation) {
            Button("Start over", role: .destructive) {
                selectedBeatIndex = nil
                browseStart = nil
                isUnfinished = false
                isEditingBeats = false
                draft.clear()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Every beat you tapped will be removed, and you record from the beginning.")
        }
    }

    // MARK: - 拍點

    private var timeline: StudioTimeline {
        StudioTimeline(draft: draft, duration: track.duration, isRecording: isTapping)
    }

    private var timelineView: some View {
        StudioTimelineView(
            timeline: timeline,
            isDownbeat: { beatPosition(for: $0).beat == 1 },
            isPlaying: audio.isPlaying,
            isPreviewing: isPreviewing,
            currentTime: { audio.audibleSourceTime ?? pausedAt },
            lastTapFlash: pausedAt == nil ? lastTapFlash : 0,
            reduceMotion: reduceMotion,
            selectedIndex: $selectedBeatIndex,
            browseStart: $browseStart
        )
    }

    /// 錄好之後的主卡：試聽、進度條、選中那一拍的操作。
    private var beatsCard: some View {
        VStack(spacing: 14) {
            listenRow
            timelineView
            Hairline()
            beatEditor
        }
        .padding(18)
        .lacquerCard(cornerRadius: 24, fill: Palette.prussian)
    }

    private var listenRow: some View {
        let map = currentMap
        return HStack(alignment: .center, spacing: 14) {
            TimelineView(.animation(paused: !isPreviewing)) { _ in
                VStack(alignment: .leading, spacing: 3) {
                    Text(isPreviewing ? "Now playing" : "Your beats")
                        .smallCapsLabel(color: isPreviewing ? Palette.saffron : Palette.azure)
                    Text(isPreviewing ? "Beat \(playingBeat) of \(draft.taps.count)"
                         : draft.taps.count == 1 ? "1 beat" : "\(draft.taps.count) beats")
                        .font(.pingFang(size: 28, weight: .light, relativeTo: .title))
                        .monospacedDigit()
                        .foregroundStyle(Palette.horsehair)
                    Text(isPreviewing ? currentPosition : map == nil ? mapErrorHint : summary)
                        .font(.serif(.subheadline).italic())
                        .monospacedDigit()
                        .foregroundStyle(map == nil ? Palette.varnishLight : Palette.oldIvory)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if isPreviewing { stopPreview() } else { startPreview() }
            } label: {
                Image(systemName: isPreviewing ? "stop.fill" : "play.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(Palette.goldLight)
                    .offset(x: isPreviewing ? 0 : 2)
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
                    .glassSurface(Circle(), tint: Palette.ebony.opacity(0.25), interactive: true)
                    .overlay(Circle().strokeBorder(Palette.goldLight.opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(map == nil)
            .opacity(map == nil ? 0.4 : 1)
            .accessibilityLabel(isPreviewing ? "Stop preview" : "Listen with clicks")
        }
    }

    private var summary: String {
        let last = beatPosition(for: draft.taps.count - 1).bar
        return "\(last) \(last == 1 ? "bar" : "bars") · \(ClipInfo.clock(track.duration))"
    }

    /// 試聽時正在響的第幾拍；第一拍之前是「–」。
    private var playingBeat: String {
        audio.audibleSourceTime.flatMap(timeline.currentMark(at:)).map { "\($0.index + 1)" } ?? "–"
    }

    /// 選中的是哪一拍，左右箭頭換到前後一拍（拍子很密時比較好選）。
    private func beatStepper(for index: Int) -> some View {
        HStack {
            stepButton("chevron.left", label: "Previous beat", to: index - 1)
            Spacer()
            VStack(spacing: 2) {
                Text("Selected beat \(index + 1)")
                    .font(.pingFang(size: 17, weight: .regular, relativeTo: .body))
                    .monospacedDigit()
                    .foregroundStyle(Palette.horsehair)
                Text(beatInfo(for: index))
                    .font(.serif(.caption))
                    .monospacedDigit()
                    .foregroundStyle(Palette.oldIvory)
            }
            Spacer()
            stepButton("chevron.right", label: "Next beat", to: index + 1)
        }
    }

    private func stepButton(_ icon: String, label: String, to index: Int) -> some View {
        Button {
            selectBeat(index)
        } label: {
            Image(systemName: icon)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Palette.gold)
        .disabled(!draft.taps.indices.contains(index))
        .accessibilityLabel(label)
    }

    private func selectBeat(_ index: Int) {
        guard draft.taps.indices.contains(index) else { return }
        selectedBeatIndex = index
        showSelection()
    }

    /// 把進度條翻到選中的那一拍。
    private func showSelection() {
        guard let index = selectedBeatIndex, let mark = timeline.mark(at: index) else { return }
        browseStart = timeline.start(centeredOn: mark.time)
    }

    /// 錄製中刪掉一拍：音樂不停，刪完回到跟著音樂走。
    private func deleteWhileRecording(_ index: Int) {
        guard draft.deleteBeat(at: index) else { return }
        selectedBeatIndex = nil
        browseStart = nil
    }

    @ViewBuilder
    private var beatEditor: some View {
        Group {
            if let index = selectedBeatIndex, draft.taps.indices.contains(index) {
                VStack(spacing: 10) {
                    beatStepper(for: index)
                    HStack(spacing: 8) {
                        beatTool("Earlier", "arrow.left", hint: "Move beat 10 milliseconds earlier",
                                 enabled: draft.canMoveBeat(at: index, direction: .earlier, duration: track.duration)) {
                            _ = draft.moveBeat(at: index, direction: .earlier, duration: track.duration)
                        }
                        beatTool("Later", "arrow.right", hint: "Move beat 10 milliseconds later",
                                 enabled: draft.canMoveBeat(at: index, direction: .later, duration: track.duration)) {
                            _ = draft.moveBeat(at: index, direction: .later, duration: track.duration)
                        }
                        beatTool("Delete", "trash", hint: "Remove the selected beat", tint: Palette.varnishLight) {
                            if draft.deleteBeat(at: index) {
                                selectedBeatIndex = draft.taps.isEmpty ? nil : min(index, draft.taps.count - 1)
                            }
                        }
                    }
                    Button { startRetake() } label: {
                        Label("Record again from beat \(index + 1)", systemImage: "record.circle")
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .disabled(audio.lastError != nil)
                    .accessibilityHint("Keeps the beats before it and replaces the rest")
                }
            } else {
                Text("Tap a beat to fix it.")
                    .font(.footnote)
                    .foregroundStyle(Palette.oldIvory)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
        }
        .confirmationDialog("Record again from beat \((pendingRetake?.index ?? 0) + 1)?", isPresented: Binding(
            get: { pendingRetake != nil },
            set: { if !$0 { pendingRetake = nil } }
        ), titleVisibility: .visible) {
            Button("Record again from here", role: .destructive) {
                confirmRetake()
            }
            Button("Cancel", role: .cancel) {
                pendingRetake = nil
            }
        } message: {
            Text("This beat and every beat after it will be replaced. Earlier beats stay.")
        }
    }

    private func beatTool(_ name: String, _ symbol: String, hint: String, tint: Color = Palette.goldLight,
                          enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(tint)
                    .frame(height: 20)
                Text(name)
                    .font(.caption2)
                    .foregroundStyle(Palette.horsehair)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Palette.ebony.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityHint(hint)
    }

    private func beatPosition(for index: Int) -> (bar: Int, beat: Int) {
        let bpb = max(1, draft.beatsPerBar)
        let offset = index - draft.firstDownbeat
        let bar = Int((Double(offset) / Double(bpb)).rounded(.down))
        return (bar + 1, offset - bar * bpb + 1)
    }

    private func positionText(for index: Int) -> String {
        let position = beatPosition(for: index)
        return index < draft.firstDownbeat
            ? "Pickup, Beat \(position.beat)"
            : "Bar \(position.bar), Beat \(position.beat)"
    }

    private func beatInfo(for index: Int) -> String {
        guard draft.taps.indices.contains(index) else { return "" }
        let time = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), draft.taps[index])
        return "\(positionText(for: index)) · \(time) s"
    }

    private var mapErrorHint: String {
        if draft.cleanedBeats(duration: track.duration).count < 2 {
            return "Mark at least two beats to conduct."
        }
        if draft.resolvedFirstDownbeat(duration: track.duration) == nil {
            return "Adjust the first downbeat or timing offset."
        }
        return "The beat map is invalid."
    }

    private var currentMap: BeatMap? {
        draft.makeMap(duration: track.duration)
    }

    /// 試聽時正在響的是哪一小節哪一拍。
    private var currentPosition: String {
        guard let now = audio.audibleSourceTime, let mark = timeline.currentMark(at: now) else { return "Listening" }
        return positionText(for: mark.index)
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
            browseStart = nil
            studioError = nil
        } else {
            isPreviewing = false
            studioError = "Could not start playback. Please try again."
        }
    }

    private func stopPreview() {
        // 停在剛才聽到的那一段，方便馬上修。
        if browseStart == nil, let now = audio.audibleSourceTime {
            browseStart = timeline.start(following: now)
        }
        audio.stop()
        isPreviewing = false
    }

    private func startTapping() {
        if isPreviewing { stopPreview() }
        
        selectedBeatIndex = nil
        browseStart = nil
        draft.clear()
        activeRetake = nil
        activeResume = nil
        pausedAt = nil
        audio.clicksEnabled = false
        audio.playbackRate = playbackRate
        countdownEnd = AudioManager.now() + 3
        audio.play(fromSourceTime: 0, soundingAt: countdownEnd)
        
        if audio.isPlaying {
            isTapping = true
            studioError = nil
        } else {
            isTapping = false
            studioError = "Could not start playback. Please try again."
        }
    }

    /// 從上次停下的地方接著錄，前面的拍點都留著。
    private func continueTapping() {
        guard !draft.taps.isEmpty else { return }
        if isPreviewing { stopPreview() }
        audio.clicksEnabled = false
        audio.playbackRate = playbackRate
        activeRetake = nil
        if play(StudioResume(draft: draft, pausedAt: 0, retake: nil)) { isTapping = true }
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
            activeResume = nil
            pausedAt = nil
            selectedBeatIndex = nil
            browseStart = nil
            isTapping = true
            countdownEnd = 0
            studioError = nil
        } else {
            studioError = "Could not start playback. Please try again."
        }
    }

    private func pauseTapping() {
        guard isTapping, pausedAt == nil else { return }
        pausedAt = min(max(0, audio.audibleSourceTime ?? 0), track.duration)
        audio.stop()
        studioError = nil
        // 離開 App 也不會丟掉已經記的拍。
        _ = persist(.background)
    }

    private func resumeTapping() {
        guard isTapping, let paused = pausedAt else { return }
        play(StudioResume(draft: draft, pausedAt: paused, retake: activeRetake))
    }

    /// 從接續點前幾秒開始放；放不出來就留在原畫面說明。
    @discardableResult
    private func play(_ resume: StudioResume) -> Bool {
        let now = AudioManager.now()
        // 曲子開頭不夠三秒可以預備時，先倒數再出聲。
        let silence = resume.playbackStart == 0
            ? max(0, StudioResume.leadIn - resume.wait(rate: Double(playbackRate))) : 0
        audio.play(fromSourceTime: resume.playbackStart, soundingAt: silence > 0 ? now + silence : nil)
        guard audio.isPlaying else {
            studioError = "Could not start playback. Please try again."
            return false
        }
        countdownEnd = now + silence
        activeResume = resume
        pausedAt = nil
        selectedBeatIndex = nil
        browseStart = nil
        studioError = nil
        return true
    }

    private func undoLastBeat() {
        draft.undo()
    }

    private func recordTap() {
        guard isTapping, let t = audio.audibleSourceTime else { return }
        
        // 重錄期間：必須通過 accepts 且不使用倒數容錯
        if let resume = activeResume, resume.acceptFrom != nil {
            guard resume.accepts(t) else { return }
        } else if let retake = activeRetake {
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
        isUnfinished = draft.isUnfinished(duration: track.duration)
        isEditingBeats = false
        isTapping = false
        isSettling = true
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            isSettling = false
        }
        activeRetake = nil
        activeResume = nil
        pausedAt = nil
        // 停在最後按的那一段。
        if browseStart == nil, let last = timeline.marks.last {
            browseStart = timeline.start(following: last.time)
        }
        if !isUnfinished { selectBeat(draft.taps.count - 1) }
        _ = persist(.background)
    }

    private func save() {
        if isPreviewing { stopPreview() }
        if persist(.commit) {
            dismiss()
        } else {
            showSaveErrorAlert = true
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
