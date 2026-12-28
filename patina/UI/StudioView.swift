import SwiftUI
import UniformTypeIdentifiers

struct StudioView: View {
    @EnvironmentObject var app: AppModel
    @State private var isImporting = false
    @State private var importProgress = false
    @State private var selectedTrack: StudioTrack?
    @State private var showDeleteConfirmation = false
    @State private var trackToDelete: String?

    #if DEBUG
    @State private var debugSampleTriggered = false
    #endif

    private var audioTypes: [UTType] {
        ["m4a", "mp3", "wav", "aif", "aiff", "caf"].compactMap {
            UTType(filenameExtension: $0)
        }
    }

    private var deleteTitle: String {
        guard let id = trackToDelete,
              let track = app.studioTracks.first(where: { $0.id == id }) else {
            return "Delete track?"
        }
        return "Delete \"\(track.title)\"?"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EbonyBackground()

                ScrollView {
                    VStack(spacing: 24) {
                        // --- Header ---
                        HStack {
                            Text("Studio")
                                .pageTitle()
                            Spacer()
                            Button {
                                isImporting = true
                            } label: {
                                Label("Add music", systemImage: "plus")
                                    .font(.subheadline)
                                    .foregroundStyle(Palette.horsehair)
                            }
                            .buttonStyle(.bordered)
                            .tint(Palette.frog)
                        }
                        .padding(.horizontal)

                        if app.studioTracks.isEmpty {
                            emptyState
                        } else {
                            trackList
                        }
                    }
                    .padding(.vertical)
                }
            }
            .toolbar(.hidden)
            .disabled(importProgress)
            .onAppear {
                #if DEBUG
                if DebugScreen.current == .studioEditor, !debugSampleTriggered {
                    if let sample = app.studioTracks.first(where: { $0.id == DebugScreen.studioSampleID }) {
                        selectedTrack = sample
                    }
                    debugSampleTriggered = true
                }
                #endif
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: audioTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first, !importProgress else { return }
                    importProgress = true
                    Task { @MainActor in
                        defer { importProgress = false }
                        do {
                            let track = try await app.importStudioAudio(from: url)
                            if app.studioError == nil {
                                selectedTrack = track
                            }
                        } catch {
                            app.studioError = "Could not import this audio file. \(error.localizedDescription)"
                        }
                    }
                case .failure(let error):
                    let nsError = error as NSError
                    if error is CancellationError ||
                        (nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError) {
                        return
                    }
                    app.studioError = "Could not open this file. \(error.localizedDescription)"
                }
            }
            .overlay {
                if importProgress {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                        ProgressView("Importing audio...")
                            .padding()
                            .background(Palette.frog)
                            .cornerRadius(12)
                            .lacquerCard()
                    }
                }
            }
            .sheet(item: $selectedTrack) { track in
                NavigationStack {
                    StudioEditorView(track: track, audio: app.audio)
                }
                .environmentObject(app)
            }
            .alert("Studio", isPresented: Binding(
                get: { app.studioError != nil && selectedTrack == nil && !showDeleteConfirmation },
                set: { shown in
                    if !shown { app.studioError = nil }
                }
            )) {
                Button("OK", role: .cancel) { app.studioError = nil }
            } message: {
                Text(app.studioError ?? "Unable to complete this action.")
            }
            .confirmationDialog(
                deleteTitle,
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    guard let id = trackToDelete else { return }
                    trackToDelete = nil
                    showDeleteConfirmation = false
                    do {
                        try app.deleteStudioTrack(id: id)
                    } catch {
                        app.studioError = "Could not delete this track. \(error.localizedDescription)"
                    }
                }
                Button("Cancel", role: .cancel) {
                    trackToDelete = nil
                }
            } message: {
                Text("This will remove the audio file and beats from your device. Performance records will be kept.")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform")
                .font(.system(size: 64))
                .foregroundStyle(Palette.gold)
                .padding(.top, 60)

            VStack(spacing: 8) {
                Text("Make any recording yours.")
                    .font(.headline)
                    .foregroundStyle(Palette.horsehair)
                
                Text("Add a track, tap along, then conduct it.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.oldIvory)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)
        }
        .frame(maxWidth: .infinity)
    }

    private var trackList: some View {
        LazyVStack(spacing: 16) {
            let sortedTracks: [StudioTrack] = {
                #if DEBUG
                if DebugScreen.current == .studio || DebugScreen.current == .studioEditor {
                    let sample = app.studioTracks.first(where: { $0.id == DebugScreen.studioSampleID })
                    let others = app.studioTracks.filter { $0.id != DebugScreen.studioSampleID }
                    return (sample != nil ? [sample!] : []) + others
                } else {
                    return app.studioTracks
                }
                #else
                return app.studioTracks
                #endif
            }()

            ForEach(sortedTracks) { track in
                trackCard(track: track)
            }
        }
        .padding(.horizontal)
    }

    private func trackCard(track: StudioTrack) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.pingFang(size: 18, weight: .medium, relativeTo: .body))
                        .foregroundStyle(Palette.horsehair)
                    if !track.composer.isEmpty {
                        Text(track.composer)
                            .font(.caption)
                            .foregroundStyle(Palette.oldIvory)
                    }
                }
                Spacer()
                Menu {
                    Button(role: .destructive) {
                        trackToDelete = track.id
                        showDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Palette.oldIvory)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Track options")
            }
            HStack(spacing: 10) {
                Text(ClipInfo.clock(track.duration))
                    .monospacedDigit()
                
                if track.isReady {
                    Text("Ready")
                        .foregroundStyle(Palette.gold)
                    if let map = track.beatMap {
                        Text("\(map.beats.count) beats")
                    }
                    if track.hasSavedDraft {
                        Text("Draft saved")
                            .foregroundStyle(Palette.gold)
                    }
                } else {
                    Text(track.hasSavedDraft ? "Draft saved" : "Needs beats")
                        .foregroundStyle(Palette.gold)
                }
            }
            .font(.caption)
            .foregroundStyle(Palette.oldIvory)
            HStack(spacing: 12) {
                Button(track.isReady ? "Edit beats" : (track.hasSavedDraft ? "Continue editing" : "Tap beats")) {
                    selectedTrack = track
                }
                .buttonStyle(.bordered)
                if track.isReady {
                    Button("Conduct") {
                        app.conductStudioTrack(id: track.id)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .tint(Palette.gold)
        }
        .padding(16)
        .lacquerCard()
    }
}
