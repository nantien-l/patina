import SwiftUI

/// 拍點標記工具：一邊聽錄音一邊點螢幕，記下每一拍的時間，最後匯出成 `<id>.beats.json`。
///
/// 小技巧：
/// - 用 0.75x 慢速標記比較準。記下的是「錄音的第幾秒」，所以慢放不影響結果。
/// - 手指「按下」的瞬間就算一拍（不是放開時），延遲比一般按鈕小。
/// - 標完開提示音試聽，若嗶聲整體偏早或偏晚，用「整體平移」修正。
struct BeatTapperView: View {
    @ObservedObject var audio: AudioManager

    @State private var taps: [Double] = []
    @State private var isTapping = false
    @State private var tapRate: Float = 0.75
    @State private var beatsPerBar = 4
    @State private var firstDownbeat = 0
    @State private var shiftMs: Double = 0
    @State private var isTouching = false
    @State private var lastTapFlash = 0.0
    /// 倒數結束、音樂開始的真實時刻。
    @State private var countdownEnd = 0.0
    @State private var showResult = false
    @FocusState private var padFocused: Bool

    var body: some View {
        VStack(spacing: 16) {
            Text("跟著錄音，在每一拍「按下」。只點你實際要指揮的拍子。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Picker("標記速度", selection: $tapRate) {
                Text("0.5x").tag(Float(0.5))
                Text("0.75x").tag(Float(0.75))
                Text("原速").tag(Float(1.0))
            }
            .pickerStyle(.segmented)
            .disabled(isTapping)

            tapPad

            HStack(spacing: 12) {
                if isTapping {
                    Button("停止") { finishTapping() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(taps.isEmpty ? "開始標記" : "重新標記") { startTapping() }
                        .buttonStyle(.borderedProminent)
                }
                Button("撤銷一拍") { if !taps.isEmpty { taps.removeLast() } }
                    .disabled(taps.isEmpty)
                Button("試聽與匯出") { showResult = true }
                    .disabled(cleanedBeats.count < 2 || isTapping)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .navigationTitle("拍點標記")
        .patinaToolSurface()
        .onAppear {
            if let map = audio.beatMap, audio.piece?.isPlaceholder == false {
                beatsPerBar = map.beatsPerBar
                firstDownbeat = map.firstDownbeat
            }
            padFocused = true
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if !playing && isTapping { isTapping = false } // 錄音播完自動結束
        }
        .sheet(isPresented: $showResult) { resultSheet }
    }

    // MARK: - 點擊區

    private var tapPad: some View {
        TimelineView(.animation) { _ in
            let now = AudioManager.now()
            let glow = max(0, 1 - (now - lastTapFlash) / 0.25)
            RoundedRectangle(cornerRadius: 28)
                .fill(Color.accentColor.opacity(0.12 + 0.5 * glow))
                .overlay {
                    VStack(spacing: 6) {
                        if isTapping && now < countdownEnd {
                            // 倒數：數字變成 1 之後，下一刻音樂就進來
                            Text("\(Int((countdownEnd - now).rounded(.up)))")
                                .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                            Text("準備，音樂即將開始").foregroundStyle(.secondary)
                        } else {
                            Text("\(taps.count)")
                                .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                            Text(isTapping ? "點這裡，或按空白鍵" : "按「開始標記」")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isTouching else { return }
                    isTouching = true
                    recordTap()
                }
                .onEnded { _ in isTouching = false }
        )
        .focusable()
        .focused($padFocused)
        .onKeyPress(.space, phases: .down) { _ in
            recordTap()
            return .handled
        }
    }

    private func startTapping() {
        taps = []
        shiftMs = 0
        audio.clicksEnabled = false
        audio.playbackRate = tapRate
        // 倒數 3 秒後音樂才開始，開頭第一拍就來得及點。
        countdownEnd = AudioManager.now() + 3
        audio.play(fromSourceTime: 0, soundingAt: countdownEnd)
        isTapping = true
        padFocused = true
    }

    private func finishTapping() {
        audio.stop()
        isTapping = false
    }

    private func recordTap() {
        // 倒數最後 0.3 秒內的點擊也收（第一拍可能點得稍早），太早的忽略。
        guard isTapping, AudioManager.now() > countdownEnd - 0.3,
              let t = audio.audibleSourceTime else { return }
        taps.append(t)
        lastTapFlash = AudioManager.now()
    }

    // MARK: - 結果

    /// 排序、去掉手抖連點（80 ms 內）、套用整體平移、四捨五入到毫秒。
    private var cleanedBeats: [Double] {
        var result: [Double] = []
        for t in taps.sorted() where result.last.map({ t - $0 > 0.08 }) ?? true {
            result.append(t)
        }
        return result.map { max(0, (($0 + shiftMs / 1000) * 1000).rounded() / 1000) }
    }

    private var resultMap: BeatMap {
        let beats = cleanedBeats
        return BeatMap(beats: beats, beatsPerBar: beatsPerBar,
                       firstDownbeat: min(firstDownbeat, max(beats.count - 1, 0)))
    }

    /// 和附近的拍距差超過 30% 的拍，可能是漏點或多點。
    private var suspiciousBeats: [Int] {
        let b = cleanedBeats
        guard b.count >= 4 else { return [] }
        let gaps = zip(b.dropFirst(), b).map { $0 - $1 }
        return gaps.indices.compactMap { i in
            let neighbours = (max(i - 2, 0)...min(i + 2, gaps.count - 1)).filter { $0 != i }.map { gaps[$0] }
            let average = neighbours.reduce(0, +) / Double(neighbours.count)
            return abs(gaps[i] / average - 1) > 0.3 ? i + 1 : nil
        }
    }

    private var exportPiece: Piece? {
        guard var p = audio.piece else { return nil }
        if p.isPlaceholder { p.title = p.id } // 去掉「尚未標拍點」字樣
        p.beatMap = resultMap
        p.isPlaceholder = false
        return p
    }

    private var exportURL: URL? {
        guard let p = exportPiece else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(p.id).beats.json")
        do {
            try p.jsonString().write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private var resultSheet: some View {
        NavigationStack {
            Form {
                Section("拍號") {
                    Stepper("一小節 \(beatsPerBar) 拍", value: $beatsPerBar, in: 1...12)
                    Stepper("第一個小節第 1 拍是第 \(firstDownbeat) 下", value: $firstDownbeat,
                            in: 0...max(cleanedBeats.count - 1, 0))
                }
                Section {
                    Text("整體平移 \(Int(shiftMs)) ms")
                    Slider(value: $shiftMs, in: -120...120, step: 5)
                    Button("開提示音試聽") {
                        audio.replaceBeatMap(resultMap)
                        audio.playbackRate = 1
                        audio.clicksEnabled = true
                        audio.play(fromSourceTime: 0)
                    }
                    Button("停止試聽") { audio.stop() }
                } header: {
                    Text("試聽")
                } footer: {
                    Text("嗶聲偏晚就往左拉，偏早往右拉。試聽後回到測試台，用的就是這份新拍點。")
                }
                Section("檢查") {
                    Text("共 \(cleanedBeats.count) 拍，前後約 \(cleanedBeats.last ?? 0, specifier: "%.1f") 秒")
                    if suspiciousBeats.isEmpty {
                        Text("沒有發現明顯漏點或多點").foregroundStyle(.secondary)
                    } else {
                        Text("這幾拍的拍距和附近差很多，可能漏點或多點：\(suspiciousBeats.prefix(8).map(String.init).joined(separator: "、"))")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    if let url = exportURL {
                        ShareLink(item: url) { Label("分享 \(url.lastPathComponent)", systemImage: "square.and.arrow.up") }
                    }
                    if let p = exportPiece {
                        DisclosureGroup("JSON 內容") {
                            Text(p.jsonString())
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                } header: {
                    Text("匯出")
                } footer: {
                    Text("用 AirDrop 傳到 Mac，放進 patina 資料夾、和音檔放一起。")
                }
            }
            .navigationTitle("試聽與匯出")
            .patinaToolSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showResult = false }
                }
            }
        }
    }
}
