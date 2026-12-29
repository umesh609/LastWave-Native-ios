import SwiftUI
import UniformTypeIdentifiers

// MARK: - EeveeSpotify Library

struct EeveeLibraryView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var segment: LibrarySegment = .favorites
    @State private var expandedPlaylistID: String?
    @State private var showPlaylistImporter = false
    @State private var showClearHistoryConfirm = false
    @State private var pendingDownloadRemoval: PlayableTrack?
    @State private var pendingPlaylistRemoval: SyncedPlaylist?

    private var colors: EeveeColors { EeveeColors(theme: theme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Text("Your Library")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(colors.primary)
                    Spacer()
                    Button {
                        showPlaylistImporter = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(colors.primary)
                            .frame(width: 44, height: 44)
                    }
                    .pressScaleFeedback(scale: 0.90)
                    .accessibilityLabel("Import playlist")
                }
                .padding(.top, 6)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(LibrarySegment.allCases) { seg in
                            let on = segment == seg
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { segment = seg }
                            } label: {
                                Text(seg.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(on ? .black : colors.primary)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 34)
                                    .background(on ? colors.spotifyGreen : colors.chip, in: Capsule())
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)

                pinnedHeaderRows

                segmentBody
            }
            .padding(.horizontal, 16)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: layout.metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .refreshable { await appModel.refreshLibrary() }
        .task(id: "eevee-lib-init") {
            if appModel.favorites.isEmpty && appModel.history.isEmpty && appModel.syncedPlaylists.isEmpty {
                await appModel.refreshLibrary()
            }
        }
        .fileImporter(
            isPresented: $showPlaylistImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText, .item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { @MainActor in await appModel.importPlaylistFiles(from: urls) }
            }
        }
        .confirmationDialog("Clear listening history?", isPresented: $showClearHistoryConfirm, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) { Task { @MainActor in await appModel.clearHistory() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove download?",
            isPresented: Binding(get: { pendingDownloadRemoval != nil }, set: { if !$0 { pendingDownloadRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove Download", role: .destructive) {
                let track = pendingDownloadRemoval
                pendingDownloadRemoval = nil
                if let track { Task { @MainActor in await appModel.removeDownload(track) } }
            }
            Button("Cancel", role: .cancel) { pendingDownloadRemoval = nil }
        }
        .confirmationDialog(
            "Delete playlist?",
            isPresented: Binding(get: { pendingPlaylistRemoval != nil }, set: { if !$0 { pendingPlaylistRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                let pl = pendingPlaylistRemoval
                pendingPlaylistRemoval = nil
                if let pl { Task { @MainActor in await appModel.removeSyncedPlaylist(id: pl.id) } }
            }
            Button("Cancel", role: .cancel) { pendingPlaylistRemoval = nil }
        }
    }

    private var pinnedHeaderRows: some View {
        VStack(spacing: 10) {
            Button {
                segment = .favorites
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        LinearGradient(colors: [Color(hex: 0x450AF5), Color(hex: 0xC4EFD9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Liked Songs")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(colors.primary)
                        Text("Playlist · \(appModel.favorites.count) songs")
                            .font(.caption)
                            .foregroundStyle(colors.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            Button {
                segment = .downloads
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        colors.spotifyGreen.opacity(0.22)
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(colors.spotifyGreen)
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Local Downloads")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(colors.primary)
                        Text("Offline · \(appModel.downloads.count) tracks")
                            .font(.caption)
                            .foregroundStyle(colors.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var segmentBody: some View {
        switch segment {
        case .favorites:
            trackList(appModel.favorites, source: "Liked Songs", emptySymbol: "heart", emptyTitle: "Songs you like appear here", emptyMsg: "Tap the heart button on any song.")
        case .downloads:
            trackList(appModel.downloads, source: "Downloads", emptySymbol: "arrow.down.circle", emptyTitle: "No downloaded songs", emptyMsg: "Download songs to listen offline.")
        case .history:
            VStack(alignment: .leading, spacing: 10) {
                if !appModel.history.isEmpty {
                    HStack {
                        Text("Recently played").font(.headline.weight(.bold)).foregroundStyle(colors.primary)
                        Spacer()
                        Button("Clear") { showClearHistoryConfirm = true }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(colors.secondary)
                    }
                }
                trackList(appModel.history, source: "History", emptySymbol: "clock", emptyTitle: "No listening history", emptyMsg: "Songs you play show up here.")
            }
        case .playlists:
            playlistsBody
        }
    }

    @ViewBuilder
    private func trackList(_ tracks: [PlayableTrack], source: String, emptySymbol: String, emptyTitle: String, emptyMsg: String) -> some View {
        if tracks.isEmpty {
            EmptyStateCard(symbol: emptySymbol, title: emptyTitle, message: emptyMsg)
        } else {
            LazyVStack(spacing: 6) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                    TrackRow(
                        track: track,
                        index: idx + 1,
                        isCurrent: isCurrent,
                        isPlaying: isCurrent && appModel.playback.state.isPlaying,
                        isFavorite: appModel.isFavorite(trackId: track.id),
                        onPlay: { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } },
                        onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } },
                        onMore: {
                            appModel.playback.enqueueNext(track)
                            appModel.showToast("Added to queue")
                        }
                    )
                    .contextMenu {
                        Button { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } } label: { Label("Play", systemImage: "play.fill") }
                        Button { appModel.playback.enqueueNext(track) } label: { Label("Add to queue", systemImage: "text.insert") }
                        if segment == .downloads {
                            Button(role: .destructive) { pendingDownloadRemoval = track } label: { Label("Remove download", systemImage: "trash") }
                        } else {
                            Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playlistsBody: some View {
        if appModel.syncedPlaylists.isEmpty {
            EmptyStateCard(symbol: "music.note.list", title: "No playlists yet", message: "Tap + to import an M3U or CSV file.")
        } else {
            VStack(spacing: 10) {
                ForEach(appModel.syncedPlaylists) { playlist in
                    let expanded = expandedPlaylistID == playlist.id
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            ArtworkImage(url: playlist.artworkUrl?.absoluteString, cornerRadius: 6, symbol: "music.note.list", size: 54)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.title).font(.subheadline.weight(.bold)).foregroundStyle(colors.primary).lineLimit(1)
                                Text("Playlist · \(playlist.trackCount) songs").font(.caption).foregroundStyle(colors.secondary)
                            }
                            Spacer()
                            Button {
                                Task { @MainActor in await appModel.playPlaylist(playlist) }
                            } label: {
                                Image(systemName: "play.fill")
                                    .foregroundStyle(.black)
                                    .frame(width: 40, height: 40)
                                    .background(colors.spotifyGreen, in: Circle())
                            }
                            .pressScaleFeedback(scale: 0.92)

                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { expandedPlaylistID = expanded ? nil : playlist.id }
                            } label: {
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .foregroundStyle(colors.secondary)
                                    .frame(width: 40, height: 40)
                            }
                        }

                        if expanded && !playlist.tracks.isEmpty {
                            VStack(spacing: 4) {
                                ForEach(Array(playlist.tracks.prefix(20).enumerated()), id: \.element.id) { idx, track in
                                    TrackRow(
                                        track: track,
                                        index: idx + 1,
                                        isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                        isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                        isFavorite: appModel.isFavorite(trackId: track.id),
                                        onPlay: { Task { @MainActor in await appModel.playPlaylist(playlist, startIndex: idx) } },
                                        onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } }
                                    )
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contextMenu {
                        Button { Task { @MainActor in await appModel.playPlaylist(playlist) } } label: { Label("Play", systemImage: "play.fill") }
                        Button(role: .destructive) { pendingPlaylistRemoval = playlist } label: { Label("Delete playlist", systemImage: "trash") }
                    }
                }
            }
        }
    }
}