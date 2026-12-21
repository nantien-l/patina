import SwiftUI
import AVFoundation
import Combine

extension View {
    /// 進指揮台時手機音量偏低，就輕輕提醒一下調大；調大了或幾秒後自己消失。
    func volumeHint() -> some View { modifier(VolumeHint()) }
}

private struct VolumeHint: ViewModifier {
    @StateObject private var watcher = OutputVolumeWatcher()
    @State private var visible = false
    /// 音量低於這個（系統音量 0–1）就提醒。
    private let threshold: Float = 0.5

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if visible {
                    Label("Turn up the volume to hear the orchestra", systemImage: "speaker.wave.2")
                        .font(.callout)
                        .foregroundStyle(Palette.horsehair)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .glassSurface(Capsule())
                        .padding(.bottom, 140)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: visible)
            .task {
                guard watcher.volume < threshold else { return }
                visible = true
                try? await Task.sleep(for: .seconds(5))
                visible = false
            }
            .onChange(of: watcher.volume) { _, volume in
                if volume >= threshold { visible = false }
            }
    }
}

/// 系統輸出音量（按手機側邊音量鍵會變）。
private final class OutputVolumeWatcher: ObservableObject {
    @Published private(set) var volume: Float = 1
    private var observation: NSKeyValueObservation?

    init() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        volume = session.outputVolume
        observation = Self.observe(session) { [weak self] value in
            Task { @MainActor [weak self] in self?.volume = value }
        }
        #endif
    }

    #if os(iOS)
    /// KVO 的回呼可能在背景執行緒：閉包刻意不屬於主執行緒，拿到值再丟回主執行緒。
    nonisolated private static func observe(_ session: AVAudioSession,
                                            _ changed: @escaping @Sendable (Float) -> Void) -> NSKeyValueObservation {
        session.observe(\.outputVolume, options: [.new]) { _, change in
            if let value = change.newValue { changed(value) }
        }
    }
    #endif
}
