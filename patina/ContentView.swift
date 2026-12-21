import SwiftUI
import SwiftData

/// 正式流程：選曲 → 場地 → 指揮台 → 收拍或曲終。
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
        NavigationStack(path: $app.path) {
            HomeView(zoom: zoom)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .hall(let pieceID):
                        HallView(pieceID: pieceID)
                            .zoomTransition(id: Repertoire.locate(pieceID)?.work.id ?? pieceID, in: zoom)
                    case .podium(let pieceID):
                        PodiumView(pieceID: pieceID, audio: app.audio)
                    case .downbeatGame:
                        DownbeatGameView(audio: app.audio, pieces: app.gamePieces)
                    }
                }
        }
        .environmentObject(app)
        .task { Archive.migrateRenamedPieces(in: modelContext) }
        .tint(Palette.horsehair)
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ContentView()
}
