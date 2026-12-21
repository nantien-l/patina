import SwiftUI

/// 指揮台（正式版）：螢幕幾乎全黑，只有珍珠母光點回應你，整個畫面都能揮。
/// 起奏、變速、收拍的邏輯都在 `Conductor`；這裡只負責畫面。
struct PodiumView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var audio: AudioManager
    @StateObject private var conductor: Conductor
    /// 虎紋背板上的光（每拍掃光、漆色累積）。
    @StateObject private var trail = MapleTrail()
    let pieceID: String

    @State private var isTouching = false
    @State private var showsSettings = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(pieceID: String, audio: AudioManager) {
        self.pieceID = pieceID
        self.audio = audio
        _conductor = StateObject(wrappedValue: Conductor(audio: audio))
    }

    private var program: Repertoire.Program? { Repertoire.locate(pieceID) }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height * 1.15
            let ring = wide
                ? min(geo.size.height * 0.62, 360)
                : max(160, min(geo.size.width - 100, 360, geo.size.height * 0.4))

            ZStack {
                // 揮拍區：整個畫面
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(swing)

                if let record = conductor.finale {
                    FinaleView(
                        record: record,
                        workTitle: program?.work.title ?? audio.piece?.title ?? "",
                        movementTitle: program?.movementTitle ?? "",
                        performer: program.flatMap { app.performer(for: $0) } ?? audio.piece?.performer,
                        soloist: audio.isConcerto ? audio.piece?.concerto?.soloist : nil,
                        varnish: trail.varnish,
                        coats: trail.coats,
                        onAgain: { withAnimation(.easeInOut(duration: 0.5)) { conductor.reset() } },
                        onChangePiece: { app.path.removeAll() }
                    )
                    .transition(.opacity)
                } else if wide {
                    HStack(spacing: 48) {
                        stageColumn(ring: ring)
                        VStack(spacing: 24) {
                            titleBlock
                            readout
                            controls
                        }
                        .frame(maxWidth: 380)
                    }
                    .padding(.horizontal, 24)
                    .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        titleBlock
                        Spacer(minLength: 12)
                        stageColumn(ring: ring)
                        readout
                            .padding(.top, 30)
                        Spacer(minLength: 12)
                        controls
                            .padding(.bottom, 8)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background {
            ZStack(alignment: .top) {
                EbonyBackground()
                MapleStage(conductor: conductor, trail: trail)
                // 上下壓暗：光掃過時，曲名和底部按鈕仍然讀得清楚
                LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0),
                                       .init(color: .black.opacity(0), location: 0.22),
                                       .init(color: .black.opacity(0), location: 0.74),
                                       .init(color: .black.opacity(0.55), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                WindingStrip(winding: program?.work.winding ?? .newWorld)
                    .frame(height: 4)
                    .opacity(0.85)
            }
            .ignoresSafeArea()
        }
        .background(BeatHaptics(detector: conductor.detector))
        .recordsPerformance(conductor, pieceID: pieceID)
        .volumeHint()
        .animation(.easeInOut(duration: 0.6), value: conductor.finale != nil)
        .bareNavigationBar()
        .focusable()
        .focused($focused)
        .onKeyPress(.space, phases: .down) { _ in
            conductor.tap()
            return .handled
        }
        .onAppear {
            app.prepare(pieceID: pieceID, concerto: true)
            conductor.countInBeats = app.countInBeats
            conductor.followsTempo = app.followsTempo
            conductor.followsDynamics = app.followsDynamics
            conductor.start()
            focused = true
        }
        .onDisappear { conductor.stop() }
        .onChange(of: app.countInBeats) { _, value in conductor.countInBeats = value }
        .onChange(of: app.followsTempo) { _, value in conductor.followsTempo = value }
        .onChange(of: app.followsDynamics) { _, value in conductor.followsDynamics = value }
        .onChange(of: app.concertoMode) { _, _ in
            conductor.reset()
            app.prepare(pieceID: pieceID, concerto: true)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(showsDeveloper: false)
        }
    }

    private var swing: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !isTouching else { return }
                isTouching = true
                conductor.tap()
            }
            .onEnded { _ in isTouching = false }
    }

    // MARK: - 上方：曲目（很淡，不搶戲）

    private var titleBlock: some View {
        VStack(spacing: 4) {
            if let program {
                Text("\(program.movement.numeral) \(program.movement.tempo)")
                    .smallCapsLabel(size: 10)
                Text(program.segment.label.map { "\(program.work.title) · \($0)" } ?? program.work.title)
                    .font(.pingFang(size: 18, weight: .light, relativeTo: .headline))
                    .tracking(1.4)
                    .foregroundStyle(Palette.horsehair)
            } else {
                Text(audio.piece?.title ?? "")
                    .font(.pingFang(size: 18, weight: .light, relativeTo: .headline))
                    .foregroundStyle(Palette.horsehair)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 4)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 中央：光環、珍珠母光點、預備拍

    private func stageColumn(ring: CGFloat) -> some View {
        VStack(spacing: 22) {
            TimelineView(.animation(minimumInterval: nil, paused: conductor.finale != nil)) { context in
                OrbStage(ring: ring,
                         state: stageState(now: AudioManager.now()),
                         time: context.date.timeIntervalSinceReferenceDate,
                         reduceMotion: reduceMotion)
            }
            .frame(width: ring, height: ring)

            HStack(spacing: 14) {
                ForEach(0..<(conductor.countInBeats + 1), id: \.self) { index in
                    CountInDot(isLit: index < litDots)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(accessibilityStatus)
    }

    /// 亮了幾顆預備拍小點（最後一顆是樂團進來的那一下）。
    private var litDots: Int {
        switch conductor.phase {
        case .ready, .paused, .soloIntro: return 0
        case .countingIn(let count): return count
        case .scheduled(let entry):
            return AudioManager.now() >= entry ? conductor.countInBeats + 1 : conductor.countInBeats
        }
    }

    private func stageState(now: Double) -> OrbStage.Snapshot {
        var state = OrbStage.Snapshot()
        if case .scheduled(let entry) = conductor.phase {
            let since = now - entry
            state.flash = since >= 0 && since < 0.35 ? 1 - since / 0.35 : 0
            if since >= 0, let beat = audio.currentBeat {
                state.isPlaying = true
                state.beatFraction = beat - beat.rounded(.down)
                state.bar = bar(atBeat: beat)
            }
        }
        if conductor.phase == .paused {
            state.isPaused = true
            state.bar = audio.pausedAtBeat.flatMap { bar(atBeat: $0) }
        }
        if let offset = conductor.lastOffset {
            state.accuracy = max(0, 1 - abs(offset) / 0.15)
        }
        return state
    }

    private func bar(atBeat beat: Double) -> Int? {
        guard let map = audio.beatMap else { return nil }
        let bar = map.barAndBeat(ofBeat: Int(beat.rounded(.down))).bar
        return bar > 0 ? bar : nil
    }

    private var accessibilityStatus: String {
        switch conductor.phase {
        case .ready: return "Podium"
        case .countingIn(let count): return "Count-in \(count)"
        case .scheduled: return "Playing"
        case .paused: return "Cut off"
        case .soloIntro: return "\(soloist) solo"
        }
    }

    // MARK: - 中下：速度與狀態

    private var readout: some View {
        VStack(spacing: 6) {
            switch conductor.phase {
            case .ready:
                if let soloist = introSoloist {
                    Text("Swing once to start the \(soloist.lowercased()) solo")
                        .font(.footnote)
                        .tracking(0.8)
                        .foregroundStyle(Palette.horsehair)
                        .padding(.top, 10)
                }
            case .paused:
                EmptyView()
            case .soloIntro:
                soloIntroReadout
            case .countingIn(let count):
                Text("\(count)")
                    .font(.serif(size: 48, weight: .light).italic())
                    .foregroundStyle(Palette.horsehair)
                    .contentTransition(.numericText())
            case .scheduled:
                tempoReadout
            }
        }
        .multilineTextAlignment(.center)
        .frame(minHeight: 104, alignment: .top)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: conductor.phase)
    }

    @ViewBuilder
    private var tempoReadout: some View {
        if let bpm = conductor.conductedBPM {
            Text(TempoName.name(forBPM: bpm))
                .font(.serif(size: 48, weight: .light).italic())
                .foregroundStyle(Palette.horsehair)
            Text("♩ = \(Int(bpm.rounded())) · Orchestra \(String(format: "%.2f", audio.playbackRate))×")
                .font(.serif(.subheadline))
                .monospacedDigit()
                .foregroundStyle(Palette.horsehair)
                .shadow(color: .black.opacity(0.8), radius: 6)
            if audio.isConcerto {
                // 樂團和獨奏的距離每一刻都在變，不等揮拍才更新。
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    if let lead = audio.orchestraLead {
                        Text(leadText(lead))
                            .font(.footnote)
                            .tracking(0.8)
                            .monospacedDigit()
                            .foregroundStyle(abs(lead) < 0.08 ? Palette.goldLight : Palette.horsehair)
                            .shadow(color: .black.opacity(0.8), radius: 6)
                    }
                }
                .padding(.top, 10)
            }
            if let offset = conductor.lastOffset {
                Text(offsetText(offset))
                    .font(.footnote)
                    .tracking(0.8)
                    .foregroundStyle(Palette.horsehair)
                    .shadow(color: .black.opacity(0.8), radius: 6)
                    .padding(.top, 10)
            }
        }
    }

    /// 獨奏樂器的名字（協奏曲才有）。
    private var soloist: String { audio.isConcerto ? audio.piece?.concerto?.soloist ?? "Soloist" : "Soloist" }

    /// 還沒開始、這次會先播獨奏前奏時，獨奏樂器的名字。
    private var introSoloist: String? {
        guard audio.isConcerto, conductor.finale == nil, audio.pausedAtBeat == nil,
              let concerto = audio.piece?.concerto, concerto.orchestraEntry > conductor.startBeat else { return nil }
        return concerto.soloist
    }

    /// 前奏：獨奏在演奏，樂團快進來時倒數。每一幀重算，倒數才會動。
    private var soloIntroReadout: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let left = conductor.secondsUntilOrchestra ?? 0
            VStack(spacing: 6) {
                if left > Conductor.cueSeconds {
                    Text("\(soloist) Solo")
                        .font(.serif(size: 40, weight: .light).italic())
                        .foregroundStyle(Palette.horsehair)
                    Text("Listen. The orchestra comes in later.")
                        .font(.footnote)
                        .tracking(0.8)
                        .foregroundStyle(Palette.horsehair)
                } else {
                    Text("Orchestra in \(Int(left.rounded(.up)))")
                        .font(.serif(size: 40, weight: .light).italic())
                        .foregroundStyle(Palette.goldLight)
                        .contentTransition(.numericText())
                    Text("Give two preparatory beats, then bring them in")
                        .font(.footnote)
                        .tracking(0.8)
                        .foregroundStyle(Palette.horsehair)
                }
            }
            .shadow(color: .black.opacity(0.8), radius: 6)
        }
    }

    private func leadText(_ lead: Double) -> String {
        let ms = Int((abs(lead) * 1000).rounded())
        if ms < 40 { return "With the \(soloist.lowercased())" }
        return lead > 0 ? "Orchestra \(ms) ms ahead of the \(soloist.lowercased())"
            : "Orchestra \(ms) ms behind the \(soloist.lowercased())"
    }

    private func offsetText(_ offset: Double) -> String {
        let ms = Int((abs(offset) * 1000).rounded())
        if ms < 20 { return "±0 ms" }
        return offset > 0 ? "+\(ms) ms" : "−\(ms) ms"
    }

    // MARK: - 底部：玻璃膠囊

    private var isScheduled: Bool {
        if case .scheduled = conductor.phase { return true }
        return false
    }

    private var controls: some View {
        let paused = conductor.phase == .paused
        return HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { conductor.reset() }
            } label: {
                Image(systemName: "backward.end")
            }
            .buttonStyle(GlassIconStyle())
            .accessibilityLabel("Restart")

            Button {
                if paused { conductor.resumeNow() } else { conductor.cutOff() }
            } label: {
                Label(paused ? "Resume" : "Cut off", systemImage: paused ? "play" : "hand.raised")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(ViolinVarnishStyle(height: 56))
            .disabled(!(paused || isScheduled))
            
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(GlassIconStyle())
            .accessibilityLabel("設定")
        }
        .padding(6)
        .glassSurface(Capsule())
        .animation(.snappy, value: paused)
    }

}

// MARK: - 光環與光點

/// 光環、珍珠母光點、每拍擴散的光圈。每一幀重畫。
private struct OrbStage: View {
    struct Snapshot {
        var isPlaying = false
        var isPaused = false
        /// 這一拍走了多少（0 = 拍點上）。
        var beatFraction: Double = 0
        /// 樂團剛進來的閃光（1 → 0）。
        var flash: Double = 0
        /// 你打得多準（0…1），越準虹彩越亮越集中。
        var accuracy: Double = 0.7
        var bar: Int?
    }

    let ring: CGFloat
    let state: Snapshot
    let time: Double
    let reduceMotion: Bool

    var body: some View {
        let orb: CGFloat = ring * 0.157
        let pulse: Double = state.isPlaying ? 1 - state.beatFraction : 0
        // 等你起拍時，約 60 BPM 的慢速呼吸
        let breath: Double = state.isPlaying || state.isPaused ? 0 : 0.5 + 0.5 * sin(2 * Double.pi * time)
        let focus: Double = state.isPlaying ? state.accuracy : 0.7
        let haloScale: Double = 1.2 + 0.45 * pulse + 0.7 * (1 - focus) + 0.15 * breath
        let haloRadius: CGFloat = orb * CGFloat(haloScale)
        let pulseGlow: Double = 0.22 * pulse * pulse * (0.5 + 0.5 * focus)
        let haloOpacity: Double = 0.10 + pulseGlow + 0.35 * state.flash + 0.08 * breath
        let orbSwell: Double = 0.16 * pulse + 0.05 * breath
        let orbFlash: Double = 0.25 * state.flash
        let orbScale: CGFloat = CGFloat(1 + orbSwell + orbFlash)
        let orbOpacity: Double = state.isPaused ? 0 : (state.isPlaying ? 0.6 + 0.4 * max(pulse, focus) : 1)
        let brilliance: Double = state.isPlaying ? 0.3 + 0.7 * max(focus, pulse * 0.6) : 0.55 + 0.25 * breath
        let ringOpacity: Double = (1 - state.beatFraction) * 0.32 * (0.35 + 0.65 * focus)
        let ringGap: CGFloat = state.bar == nil ? 0 : 14.0 / 360
        let spread: CGFloat = CGFloat(1 - pow(1 - state.beatFraction, 3))
        let ripple: CGFloat = orb + (ring * 0.84 - orb) * spread

        ZStack {
            // 有小節數時，外圈在正上方留一個缺口（±14°）給它
            Circle()
                .inset(by: 0.5)
                .trim(from: ringGap, to: 1 - ringGap)
                .stroke(Palette.nickel.opacity(0.38), lineWidth: 1)
                .rotationEffect(.degrees(-90))
            Circle()
                .strokeBorder(Palette.nickel.opacity(0.16), lineWidth: 1)
                .padding(ring * 0.079)

            // 每一拍擴散一次的光圈
            if state.isPlaying && !reduceMotion {
                Circle()
                    .stroke(Palette.pearl.opacity(ringOpacity), lineWidth: 1)
                    .frame(width: ripple, height: ripple)
            }

            Circle()
                .fill(RadialGradient(colors: [Palette.pearl.opacity(haloOpacity), Palette.pearl.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: haloRadius))
                .frame(width: haloRadius * 2, height: haloRadius * 2)
                .opacity(state.isPaused ? 0 : 1)

            // 收拍：光點收成一條細細的金線
            Capsule()
                .fill(Palette.brushedGold)
                .frame(width: orb * 1.8, height: 1.5)
                .scaleEffect(x: state.isPaused ? 1 : 0.2, y: 1)
                .opacity(state.isPaused ? 1 : 0)

            PearlEye(diameter: orb,
                     rotation: .degrees(reduceMotion ? 30 : time * 18),
                     brilliance: brilliance)
                .scaleEffect(x: state.isPaused ? 1.8 : orbScale,
                             y: state.isPaused ? 0.04 : orbScale)
                .opacity(orbOpacity)
                .shadow(color: Palette.pearl.opacity(0.12 + 0.18 * focus), radius: 11)

            if let bar = state.bar {
                Text("Bar \(bar)")
                    .font(.serif(size: 13))
                    .monospacedDigit()
                    .tracking(0.8)
                    .foregroundStyle(Palette.horsehair)
                    .shadow(color: .black.opacity(0.8), radius: 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(y: -9)
            }
        }
        .frame(width: ring, height: ring)
        .animation(.easeInOut(duration: 0.45), value: state.isPaused)
    }
}

/// 每偵測到一下揮拍就輕震一下。
private struct BeatHaptics: View {
    @ObservedObject var detector: BeatDetector

    var body: some View {
        Color.clear
            .sensoryFeedback(.impact(weight: .light), trigger: detector.beatCount)
            .accessibilityHidden(true)
    }
}
