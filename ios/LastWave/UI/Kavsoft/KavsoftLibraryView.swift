import SwiftUI
import UniformTypeIdentifiers

// MARK: - Kavsoft Library (Draggable Glass Segmented Lens + Visual Playlist Grid)

struct KavsoftLibraryView: View {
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

    private var importTypes: [UTType] {
        var list: [UTType] = [.commaSeparatedText, .plainText]
        if let m3u = UTType(filenameExtension: "m3u") { list.append(m3u) }
        if let m3u8 = UTType(filenameExtension: "m3u8") { list.append(m3u8) }
        return list
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header

                GlassSegmentedControl(
                    options: LibrarySegment.allCases,
                    selection: $segment,
                    tint: theme.accent,
                    title: \.title,
                    symbol: \.symbol
                )

                segmentBody
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .refreshable { await appModel.refreshLibrary() }
        .task(id: "kav-lib-init") {
            if appModel.favorites.isEmpty && appModel.history.isEmpty && appModel.syncedPlaylists.isEmpty {
                await appModel.refreshLibrary()
            }
        }
        .fileImporter(
            isPresented: $showPlaylistImporter,
            allowedContentTypes: importTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { @MainActor in await appModel.importPlaylistFiles(from: urls) }
            }
        }
        .confirmationDialog("Clear listening history?", isPresented: $showClearHistoryConfirm, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) {
                Task { @MainActor in await appModel.clearHistory() }
            }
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
            "Remove playlist?",
            isPresented: Binding(get: { pendingPlaylistRemoval != nil }, set: { if !$0 { pendingPlaylistRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove Playlist", role: .destructive) {
                let playlist = pendingPlaylistRemoval
                pendingPlaylistRemoval = nil
                if let playlist { Task { @MainActor in await appModel.removeSyncedPlaylist(id: playlist.id) } }
            }
            Button("Cancel", role: .cancel) { pendingPlaylistRemoval = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Library")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("\(appModel.favorites.count) favorites · \(appModel.downloads.count) offline · \(appModel.syncedPlaylists.count) playlists")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 8)
            Button {
                Task { @MainActor in await appModel.refreshLibrary() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accentOnSurface)
                    .frame(width: 44, height: 44)
                    .realLiquidGlass(in: Circle(), tint: theme.accent, tintOpacity: 0.14, interactive: true, fallbackColor: theme.surface)
                    .contentShape(Circle())
            }
            .pressScaleFeedback(scale: 0.92)
            .disabled(appModel.isLoadingLibrary)
            .accessibilityLabel("Refresh library")
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var segmentBody: some View {
        switch segment {
        case .favorites:
            trackListSection(
                tracks: appModel.favorites,
                source: "Favorites",
                emptySymbol: "heart",
                emptyTitle: "No favorites yet",
                emptyMsg: "Tap the heart on any song to collect favorites here."
            )
        case .downloads:
            trackListSection(
                tracks: appModel.downloads,
                source: "Downloads",
                emptySymbol: "arrow.down.circle",
                emptyTitle: "No offline tracks",
                emptyMsg: "Download tracks from Search or Now Playing for offline playback."
            )
        case .history:
            VStack(alignment: .leading, spacing: 12) {
                if !appModel.history.isEmpty {
                    HStack {
                        Spacer()
                        Button("Clear History", role: .destructive) {
                            showClearHistoryConfirm = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(minHeight: 44)
                    }
                }
                trackListSection(
                    tracks: appModel.history,
                    source: "History",
                    emptySymbol: "clock",
                    emptyTitle: "No history yet",
                    emptyMsg: "Songs you play will show up here automatically."
                )
            }
        case .playlists:
            playlistsSection
        }
    }

    @ViewBuilder
    private func trackListSection(
        tracks: [PlayableTrack],
        source: String,
        emptySymbol: String,
        emptyTitle: String,
        emptyMsg: String
    ) -> some View {
        if tracks.isEmpty {
            EmptyStateCard(
                symbol: emptySymbol,
                title: emptyTitle,
                message: emptyMsg,
                actionTitle: "Explore Music"
            ) {
                appModel.selectedTab = .search
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in await appModel.play(tracks: tracks, startIndex: 0, source: source) }
                    } label: {
                        Label("Play All", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(ProminentButtonStyle())

                    Button {
                        let idx = tracks.indices.randomElement() ?? 0
                        Task { @MainActor in
                            if !appModel.playback.state.queue.shuffleEnabled {
                                appModel.playback.toggleShuffle()
                            }
                            await appModel.play(tracks: tracks, startIndex: idx, source: source)
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
                }

                LazyVStack(spacing: 8) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: appModel.isFavorite(trackId: track.id),
                            onPlay: {
                                Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) }
                            },
                            onFavorite: {
                                Task { @MainActor in await appModel.toggleFavorite(for: track) }
                            },
                            onMore: {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("“\(track.title)” plays next")
                            }
                        )
                        .contextMenu {
                            Button {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("“\(track.title)” plays next")
                            } label: {
                                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                appModel.playback.enqueueEnd(track)
                                appModel.showToast("Added “\(track.title)” to queue")
                            } label: {
                                Label("Add to Queue", systemImage: "text.badge.plus")
                            }
                            if segment == .downloads {
                                Button(role: .destructive) {
                                    pendingDownloadRemoval = track
                                } label: {
                                    Label("Remove Download", systemImage: "trash")
                                }
                            } else if segment == .history {
                                Button(role: .destructive) {
                                    Task { @MainActor in await appModel.removeFromHistory(track) }
                                } label: {
                                    Label("Remove from History", systemImage: "clock.badge.xmark")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StatusBadge(text: "\(appModel.syncedPlaylists.count) playlists", symbol: "music.note.list", tint: theme.accent)
                Spacer()
                Button {
                    showPlaylistImporter = true
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
            }

            if appModel.syncedPlaylists.isEmpty {
                EmptyStateCard(
                    symbol: "music.note.list",
                    title: "No playlists yet",
                    message: "Import M3U/CSV playlists or connect Spotify & YouTube Music in Settings.",
                    actionTitle: "Import Playlist"
                ) {
                    showPlaylistImporter = true
                }
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(appModel.syncedPlaylists) { playlist in
                        let expanded = expandedPlaylistID == playlist.id
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                ArtworkImage(url: playlist.artworkUrl?.absoluteString, cornerRadius: 14, symbol: "music.note.list", size: 58)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(2)
                                    Text("\(playlist.trackCount) tracks")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(theme.secondaryText)
                                }
                                Spacer(minLength: 4)
                                Button {
                                    Task { @MainActor in await appModel.playPlaylist(playlist) }
                                } label: {
                                    Image(systemName: "play.fill")
                                }
                                .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                                .accessibilityLabel("Play \(playlist.title)")
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                    expandedPlaylistID = expanded ? nil : playlist.id
                                }
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    pendingPlaylistRemoval = playlist
                                } label: {
                                    Label("Remove Playlist", systemImage: "trash")
                                }
                            }

                            if expanded {
                                ForEach(Array(playlist.tracks.prefix(20).enumerated()), id: \.element.id) { idx, track in
                                    TrackRow(
                                        track: track,
                                        index: idx + 1,
                                        isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                        isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                        isFavorite: appModel.isFavorite(trackId: track.id),
                                        onPlay: {
                                            Task { @MainActor in await appModel.play(track: track, in: playlist.tracks, source: playlist.title) }
                                        },
                                        onFavorite: {
                                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                                        },
                                        onMore: {
                                            appModel.playback.enqueueNext(track)
                                            appModel.showToast("“\(track.title)” plays next")
                                        }
                                    )
                                }
                            }
                        }
                        .padding(14)
                        .cardSurface(cornerRadius: LastWaveRadius.card, tint: theme.accent, intensity: 0.45)
                    }
                }
            }
        }
    }
}