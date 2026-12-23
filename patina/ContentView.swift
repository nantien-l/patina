import SwiftUI
import SwiftData

/// 四個分頁：指揮（選曲 → 場地 → 指揮台 → 收拍或曲終）、「抓第一拍」小遊戲、個人工作室（匯入與點拍），和檔案館（過去的演出與錄影）。
/// 開發工具（測試台、拍點標記、揮拍測試）收在首頁設定的「開發者」區。
struct ContentView: View {
    @StateObject private var app = AppModel()
    @Namespace private var zoom
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        #if DEBUG
        if DebugScreen.current == .finale {
            FinaleView(record: PerformanceRecord(averageBPM: 132, averageOffset: 0.04, duration: 83),
                       workTitle: "New World", movementTitle: "4th Movement",
                       performer: Repertoire.ntuso, onAgain: {}, onChangePiece: {})
                .background(EbonyBackground())
                .preferredColorScheme(.dark)
        } else if DebugScreen.current == .concertoFinale {
            FinaleView(record: PerformanceRecord(averageBPM: 74, averageOffset: 0.06, duration: 61,
                                                 ensemble: .demo),
                       workTitle: "Rach 2", movementTitle: "1st Movement · Opening",
                       performer: "Chun-Chieh Yen, piano\n\(Repertoire.ntuso)", soloist: "Piano",
                       onAgain: {}, onChangePiece: {})
                .background(EbonyBackground())
                .preferredColorScheme(.dark)
        } else if DebugScreen.current == .tapper {
            NavigationStack { BeatTapperView(audio: app.audio) }
                .preferredColorScheme(.dark)
        } else {
            main
        }
        #else
        main
        #endif
    }

    private var main: some View {
        TabView(selection: $app.selectedTab) {
            conduct
                .tabItem { Label("Conduct", systemImage: "wand.and.stars") }
                .tag(AppTab.conduct)
            DownbeatTab()
                .tabItem { Label("Downbeat", systemImage: "metronome") }
                .tag(AppTab.downbeat)
            StudioView()
                .tabItem { Label("Studio", systemImage: "waveform.badge.plus") }
                .tag(AppTab.studio)
            ArchiveView()
                .tabItem { Label("Archive", systemImage: "film.stack") }
                .tag(AppTab.archive)
        }
        // 各分頁共用播放器，切換分頁時停止播放。
        // 指揮台、場地和遊戲畫面都藏起分頁列，所以只會從首頁或選曲換分頁。
        .onChange(of: app.selectedTab) { _, _ in app.audio.resetPosition() }
        .environmentObject(app)
        .task {
            Archive.migrateRenamedPieces(in: modelContext)
            Archive.recomputeScoresIfNeeded(in: modelContext)
        }
        .tint(Palette.horsehair)
        .preferredColorScheme(.dark)
    }

    private var conduct: some View {
        NavigationStack(path: $app.path) {
            HomeView(zoom: zoom)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .hall(let pieceID):
                        HallView(pieceID: pieceID)
                            .zoomTransition(id: Repertoire.locate(pieceID)?.work.id ?? pieceID, in: zoom)
                            .hidesTabBar()
                    case .podium(let pieceID):
                        PodiumView(pieceID: pieceID, audio: app.audio)
                            .hidesTabBar()
                    }
                }
        }
    }
}

private extension View {
    /// 演出中的畫面不要分頁列。
    @ViewBuilder
    func hidesTabBar() -> some View {
        #if os(iOS)
        self.toolbar(.hidden, for: .tabBar)
        #else
        self
        #endif
    }
}

#Preview {
    ContentView()
}
