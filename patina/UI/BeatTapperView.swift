import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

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
    /// 節目單上的片段，依作品分組。
    @State private var library: [(work: Work, pieces: [Piece])] = []
    /// 標好的片段，存在手機裡。
    @State private var saved: [String: Piece] = [:]
    @State private var saveError: String?
    /// 選到的片段原本的樣子；試聽會換掉 `audio` 裡的拍點，所以另外留一份。
    @State private var original: Piece?
    @State private var copied = false
    @FocusState private var padFocused: Bool

    var body: some View {
        VStack(spacing: 16) {
            piecePicker

            Text(beatsPerBar == 1 ? "跟著錄音，每小節第一拍「按下」一次，其他拍不用點。"
                                  : "跟著錄音，在每一拍「按下」。只點你實際要指揮的拍子。")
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
                Button("撤銷一拍") {
                    if !taps.isEmpty { taps.removeLast() }
                    if !isTapping { saveCurrent() }
                }
                .disabled(taps.isEmpty)
                Button("試聽") { showResult = true }
                    .disabled(cleanedBeats.count < 2 || isTapping)
            }
            .buttonStyle(.bordered)

            exportAllRow
        }
        .padding()
        .navigationTitle("拍點標記")
        .patinaToolSurface()
        .onAppear {
            loadLibrary()
            padFocused = true
        }
        .onDisappear {
            if isTapping {
                finishTapping()
                saveCurrent() // 離開畫面後 onChange 不一定會來，標到一半的也先存起來
            }
            audio.stop()
            audio.clicksEnabled = false
            audio.playbackRate = 1
        }
        .onChange(of: isTapping) { _, tapping in
            if !tapping { saveCurrent() }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if !playing && isTapping { isTapping = false } // 錄音播完自動結束
        }
        .sheet(isPresented: $showResult, onDismiss: {
            audio.stop()
            saveCurrent()
        }) { resultSheet }
    }

    // MARK: - 選片段

    private var allPieces: [Piece] { library.flatMap(\.pieces) }

    private var piecePicker: some View {
        Menu {
            ForEach(library, id: \.work.id) { group in
                Section(group.work.title) {
                    ForEach(group.pieces) { piece in
                        Button {
                            select(piece)
                        } label: {
                            if saved[piece.id] != nil {
                                Label(shortName(piece), systemImage: "checkmark")
                            } else {
                                Text(shortName(piece))
                            }
                        }
                    }
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(audio.piece.map(fullName) ?? "選一個片段").font(.headline)
                    Text("已標 \(saved.count)／\(allPieces.count) 段")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
            }
            .padding(12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
        }
        .disabled(isTapping)
    }

    private func shortName(_ piece: Piece) -> String {
        Repertoire.locate(piece.id)?.movementTitle ?? piece.title
    }

    private func fullName(_ piece: Piece) -> String {
        Repertoire.locate(piece.id).map { "\($0.work.title) · \($0.movementTitle)" } ?? piece.title
    }

    private func loadLibrary() {
        saved = TapStore.standard.load()
        if library.isEmpty {
            let pieces = Dictionary(PieceLibrary.loadAll().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            library = Repertoire.works.compactMap { work in
                let found = work.movements.flatMap(\.segments).compactMap { pieces[$0.pieceID] }
                    .filter { $0.id != ClickTrack.piece.id }
                return found.isEmpty ? nil : (work, found)
            }
        }
        // 測試台已經選好的就沿用（包含還沒有 json 的音檔）。
        if let current = audio.piece, current.id != ClickTrack.piece.id {
            select(allPieces.first { $0.id == current.id } ?? current)
        } else if let first = allPieces.first {
            select(first)
        }
    }

    private func select(_ piece: Piece) {
        audio.load(piece)
        original = piece
        let map = saved[piece.id]?.beatMap ?? piece.beatMap
        // 標過的接著用；沒標過的從空白開始，不拿初稿冒充你標的。
        taps = saved[piece.id]?.beatMap.beats ?? []
        shiftMs = 0
        beatsPerBar = piece.isPlaceholder ? 1 : map.beatsPerBar
        firstDownbeat = piece.isPlaceholder ? 0 : map.firstDownbeat
        padFocused = true
    }

    /// 標完就存，換片段或關掉 App 都還在。拍點太少時不存，舊的留著。
    private func saveCurrent() {
        guard !isTapping, cleanedBeats.count >= 2, let piece = exportPiece else { return }
        var next = saved
        next[piece.id] = piece
        do {
            try TapStore.standard.save(next)
            saved = next
            saveError = nil
        } catch {
            saveError = "存檔失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - 一次匯出

    private var exportAllRow: some View {
        VStack(spacing: 6) {
            if let saveError {
                Text(saveError).font(.footnote).foregroundStyle(.red)
            }
            if !saved.isEmpty {
                HStack(spacing: 12) {
                    ShareLink(item: URL.documentsDirectory.appending(path: TapStore.exportName)) {
                        Label("匯出全部（\(saved.count) 段）", systemImage: "square.and.arrow.up")
                    }
                    Button(copied ? "已複製" : "複製 JSON") { copyAll() }
                }
                .buttonStyle(.bordered)
                .disabled(isTapping)
            }
        }
        .onChange(of: saved) { copied = false }
    }

    private func copyAll() {
        guard let text = try? String(contentsOf: URL.documentsDirectory.appending(path: TapStore.exportName),
                                     encoding: .utf8) else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copied = true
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
        let first = min(firstDownbeat, max(beats.count - 1, 0))
        guard let base = original, !base.isPlaceholder else {
            return BeatMap(beats: beats, beatsPerBar: beatsPerBar, firstDownbeat: first)
        }
        return base.beatMap.retapped(beats: beats, beatsPerBar: beatsPerBar, firstDownbeat: first)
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
        guard var p = original else { return nil }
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
            .navigationTitle("試聽")
            .patinaToolSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showResult = false }
                }
            }
        }
    }
}
