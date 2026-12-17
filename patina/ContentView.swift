import SwiftUI

/// 正式流程：選曲 → 場地 → 指揮台 → 收拍或曲終。
/// 開發工具（測試台、拍點標記、揮拍測試）收在首頁設定的「開發者」區。
struct ContentView: View {
    @StateObject private var app = AppModel()
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $app.path) {
            HomeView(zoom: zoom)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .hall(let pieceID):
                        HallView(pieceID: pieceID)
                            .zoomTransition(id: Repertoire.locate(pieceID)?.work.id ?? pieceID, in: zoom)
                    case .podium(let pieceID):
                        PodiumView(pieceID: pieceID, audio: app.audio)
                    }
                }
        }
        .environmentObject(app)
        .tint(Palette.horsehair)
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ContentView()
}
