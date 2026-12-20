import SwiftUI
import SwiftData

extension View {
    /// 指揮台用：把這次演出錄下來。右上角 REC 開著才在曲終自動存進檔案館；
    /// 關著的話曲終畫面上方會有「Keep in Archive」可以補存。破個人紀錄時浮出提示。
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
    /// 開著才在曲終自動存進檔案館。關著時還是會在記憶體裡記（動畫回放要用），只是不存。
    @AppStorage("recordsToArchive") private var armed = false
    @State private var newRecord = false
    /// 這次曲終的演出已經存了。
    @State private var saved = false

    func body(content: Content) -> some View {
        content
            .environmentObject(recorder)
            .overlay(alignment: .topTrailing) {
                if conductor.finale == nil {
                    RecordToggle(isOn: $armed, isLive: armed && recorder.current != nil)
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
                        if saved {
                            SavedBadge()
                        } else {
                            Button { save() } label: {
                                Label("Keep in Archive", systemImage: "tray.and.arrow.down")
                                    .font(.callout)
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(GlassCapsuleStyle(minHeight: 40))
                        }
                    }
                }
                // 貼齊安全區上緣，避開曲終的 Bravo 光環。
                .padding(.top, 0)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            .animation(.spring(duration: 0.6), value: newRecord)
            .animation(.easeInOut(duration: 0.3), value: saved)
            .animation(.easeInOut(duration: 0.3), value: conductor.finale == nil)
            .onAppear {
                recorder.onFinish = { _ in
                    if armed { save() }
                }
                recorder.attach(to: conductor, pieceID: pieceID)
            }
            .onDisappear { recorder.detach() }
            .onChange(of: conductor.finale == nil) { _, cleared in
                if cleared {
                    newRecord = false
                    saved = false
                }
            }
    }

    private func save() {
        guard !saved, let log = recorder.lastFinished else { return }
        saved = true
        newRecord = Archive.save(log, venue: app.venue, in: context)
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
        .onChange(of: isLive) { _, live in
            guard live, !reduceMotion else { pulse = false; return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

private struct SavedBadge: View {
    var body: some View {
        Label("Kept in Archive", systemImage: "checkmark")
            .font(.callout)
            .foregroundStyle(Palette.horsehair)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .glassSurface(Capsule())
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
