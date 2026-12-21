import SwiftUI

/// 設定：起奏方式、跟著我變速、場地、致謝；首頁進來的才有「開發者」工具。
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var showsDeveloper: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Count-in", selection: $app.countInBeats) {
                        Text("None").tag(0)
                        Text("1").tag(1)
                        Text("2").tag(2)
                    }
                    Toggle("Tempo Follow", isOn: $app.followsTempo)
                    Toggle("Dynamics", isOn: $app.followsDynamics)
                    Toggle("Concerto Mode", isOn: $app.concertoMode)
                } header: {
                    Text("Conducting")
                } footer: {
                    Text("In concertos the soloist keeps their own tempo. Only the orchestra follows you, so stay with the soloist.")
                }
                .listRowBackground(Palette.frog)

                Section("Venue") {
                    Picker("Venue", selection: $app.venue) {
                        ForEach(Venue.allCases) { venue in
                            Text(venue.name).tag(venue)
                        }
                    }
                }
                .listRowBackground(Palette.frog)

                Section {
                    LabeledContent("Performer", value: Repertoire.ntuso)
                    LabeledContent("Work", value: "Dvořák Symphony No. 9")
                } header: {
                    Text("Performance Info")
                }
                .listRowBackground(Palette.frog)

                if showsDeveloper {
                    Section {
                        NavigationLink("Player Test") { PlayerTestView() }
                        NavigationLink("Beat Tapper") { BeatTapperView(audio: app.audio) }
                        NavigationLink("Gesture Test") { GestureTestView(audio: app.audio) }
                    } header: {
                        Text("Developer")
                    }
                    .listRowBackground(Palette.frog)
                }
            }
            .scrollContentBackground(.hidden)
            .background(EbonyBackground())
            .navigationTitle("Settings")
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.pingFang(size: 17, weight: .regular, relativeTo: .headline))
                        .tracking(1.2)
                        .foregroundStyle(Palette.horsehair)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Palette.gold)
        .preferredColorScheme(.dark)
    }
}
