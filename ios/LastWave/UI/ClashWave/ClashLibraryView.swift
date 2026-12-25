import SwiftUI
import UniformTypeIdentifiers

// MARK: - Library View (Wave Signature)

struct ClashLibraryView: View {
    enum SortMode: String, CaseIterable, Identifiable {
        case recent = "Added Order"
        case title = "Title"
        case artist = "Artist"
        var id: String { rawValue }
    }

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var segment: LibrarySegment = .favorites
    @State private var sortMode: SortMode = .recent
    @State private var expandedPlaylistID: String?
    @State private var showPlaylistImporter = false
    @State private var showClearHistoryConfirm = false
    @State private var pendingDownloadRemoval: PlayableTrack?
    @State private var pendingPlaylistRemoval: SyncedPlaylist?

    private var tokens: WaveColors {
        WaveColors(theme: theme)
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                summaryTiles
                controlsRow
                segmentContent
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            await appModel.refreshLibrary()
        }
        .task(id: "clash-library-refresh") {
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
        .confirmationDialog(
            "Clear listening history?",
            isPresented: $showClearHistoryConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                Task { @MainActor in await appModel.clearHistory() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Favorites and offline downloads remain intact.")
        }
        .confirmationDialog(
            "Remove download?",
            isPresented: Binding(
                get: { pendingDownloadRemoval != nil },
                set: { if !$0 { pendingDownloadRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Download", role: .destructive) {
                let track = pendingDownloadRemoval
                pendingDownloadRemoval = nil
                if let track {
                    Task { @MainActor in await appModel.removeDownload(track) }
                }
            }
            Button("Cancel", role: .cancel) { pendingDownloadRemoval = nil }
        }
        .confirmationDialog(
            "Remove playlist?",
            isPresented: Binding(
                get: { pendingPlaylistRemoval != nil },
                set: { if !$0 { pendingPlaylistRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Playlist", role: .destructive) {
                let pl = pendingPlaylistRemoval
                pendingPlaylistRemoval = nil
                if let pl {
                    Task { @MainActor in await appModel.removeSyncedPlaylist(id: pl.id) }
                }
            }
            Button("Cancel", role: .cancel) { pendingPlaylistRemoval = nil }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Library")
                    .waveFont(.displayHero)
                    .foregroundStyle(tokens.primary)
                Text("Favorites, offline music & synced playlists")
                    .waveFont(.rowSubtitle)
                    .foregroundStyle(tokens.secondary)
            }
            Spacer()
            Button {
                showPlaylistImporter = true
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(WavePillStyle(isProminent: false))
        }
        .padding(.top, 4)
    }

    private var summaryTiles: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: max(2, min(4, layout.metrics.gridColumns)))
        return LazyVGrid(columns: cols, spacing: 10) {
            tile(segmentOption: .favorites, count: appModel.favorites.count, tint: .pink)
            tile(segmentOption: .downloads, count: appModel.downloads.count, tint: .green)
            tile(segmentOption: .history, count: appModel.history.count, tint: tokens.accent)
            tile(segmentOption: .playlists, count: appModel.syncedPlaylists.count, tint: Color(hex: 0x5E5CE6))
        }
    }

    private func tile(segmentOption: LibrarySegment, count: Int, tint: Color) -> some View {
        let active = segment == segmentOption
        return Button {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                segment = segmentOption
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: segmentOption.symbol)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(active ? tokens.onAccent : tint)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(active ? tint : tint.opacity(0.16)))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tokens.secondary)
                }
                Text("\(count)")
                    .waveFont(.statValue)
                    .foregroundStyle(tokens.primary)
                Text(segmentOption.title)
                    .waveFont(.cardTitle)
                    .foregroundStyle(tokens.secondary)
            }
            .waveCard(padding: 14, radius: WaveMetrics.groupRadius, tint: active ? tint : nil)
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var controlsRow: some View {
        HStack(spacing: 10) {
            WaveSegments(
                options: LibrarySegment.allCases,
                selection: $segment,
                label: { $0.title }
            )

            Menu {
                ForEach(SortMode.allCases) { mode in
                    Button {
                        sortMode = mode
                    } label: {
                        if sortMode == mode {
                            Label(mode.rawValue, systemImage: "checkmark")
                        } else {
                            Text(mode.rawValue)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(tokens.primary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(tokens.control))
                    .overlay(Circle().strokeBorder(tokens.hairline, lineWidth: 0.75))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sort order: \(sortMode.rawValue)")
        }
    }

    @ViewBuilder
    private var segmentContent: some View {
        switch segment {
        case .favorites:
            trackCollectionSection(
                tracks: sorted(appModel.favorites),
                source: "Favorites",
                emptySymbol: "heart",
                emptyTitle: "No Favorites Yet",
                emptyMessage: "Tap the heart on any song to save it here."
            )
        case .downloads:
            trackCollectionSection(
                tracks: sorted(appModel.downloads),
                source: "Downloads",
                emptySymbol: "arrow.down.circle",
                emptyTitle: "No Offline Tracks",
                emptyMessage: "Download songs or playlists for offline Hi-Res playback."
            )
        case .history:
            VStack(alignment: .leading, spacing: 10) {
                if !appModel.history.isEmpty {
                    WaveSectionTitle(title: "Listening History", actionTitle: "Clear") {
                        showClearHistoryConfirm = true
                    }
                }
                trackCollectionSection(
                    tracks: sorted(appModel.history),
                    source: "History",
                    emptySymbol: "clock",
                    emptyTitle: "Nothing Played Yet",
                    emptyMessage: "Songs you play will show up here chronologically."
                )
            }
        case .playlists:
            playlistsSection
        }
    }

    private func sorted(_ tracks: [PlayableTrack]) -> [PlayableTrack] {
        switch sortMode {
        case .recent:
            return tracks
        case .title:
            return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return tracks.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        }
    }

    @ViewBuilder
    private func trackCollectionSection(
        tracks: [PlayableTrack],
        source: String,
        emptySymbol: String,
        emptyTitle: String,
        emptyMessage: String
    ) -> some View {
        if tracks.isEmpty {
            EmptyStateCard(symbol: emptySymbol, title: emptyTitle, message: emptyMessage)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        Task { @MainActor in await appModel.play(tracks: tracks, startIndex: 0, source: source) }
                    } label: {
                        Label("Play All (\(tracks.count))", systemImage: "play.fill")
                    }
                    .buttonStyle(WavePillStyle(isProminent: true))

                    Spacer()
                }

                VStack(spacing: WaveMetrics.rowGap) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                        let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                        let isPlaying = isCurrent && appModel.playback.state.isPlaying
                        let isFav = appModel.isFavorite(trackId: track.id)

                        TrackRow(
                            track: track,
                            index: idx + 1,
                            isCurrent: isCurrent,
                            isPlaying: isPlaying,
                            isFavorite: isFav,
                            onPlay: {
                                Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) }
                            },
                            onFavorite: {
                                Task { @MainActor in await appModel.toggleFavorite(for: track) }
                            },
                            onMore: {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            }
                        )
                        .waveConnectedRow(
                            index: idx,
                            count: tracks.count,
                            horizontalPadding: 10,
                            verticalPadding: 6,
                            isHighlighted: isCurrent
                        )
                        .contextMenu {
                            Button {
                                Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) }
                            } label: {
                                Label("Play Now", systemImage: "play.fill")
                            }
                            Button {
                                appModel.playback.enqueueNext(track)
                            } label: {
                                Label("Play Next", systemImage: "text.insert")
                            }
                            if segment == .downloads {
                                Button(role: .destructive) {
                                    pendingDownloadRemoval = track
                                } label: {
                                    Label("Remove Download", systemImage: "trash")
                                }
                            } else {
                                Button {
                                    appModel.downloadTrack(track)
                                } label: {
                                    Label("Download", systemImage: "arrow.down.circle")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playlistsSection: some View {
        if appModel.syncedPlaylists.isEmpty {
            EmptyStateCard(
                symbol: "music.note.list",
                title: "No Playlists Yet",
                message: "Import M3U/CSV playlists or connect Spotify & YouTube Music in Settings.",
                actionTitle: "Import File"
            ) {
                showPlaylistImporter = true
            }
        } else {
            VStack(spacing: WaveMetrics.rowGap) {
                let playlists = appModel.syncedPlaylists
                ForEach(Array(playlists.enumerated()), id: \.element.id) { idx, playlist in
                    let isExpanded = expandedPlaylistID == playlist.id
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            ArtworkImage(url: playlist.artworkUrl?.absoluteString, cornerRadius: 14, symbol: "music.note.list", size: 54)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.title)
                                    .waveFont(.cardTitle)
                                    .foregroundStyle(tokens.primary)
                                    .lineLimit(1)
                                Text("\(playlist.trackCount) tracks")
                                    .waveFont(.rowSubtitle)
                                    .foregroundStyle(tokens.secondary)
                            }
                            Spacer(minLength: 6)
                            Button {
                                Task { @MainActor in await appModel.playPlaylist(playlist) }
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .buttonStyle(WaveCircleStyle(side: 40, isProminent: true))

                            Button {
                                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                    expandedPlaylistID = isExpanded ? nil : playlist.id
                                }
                            } label: {
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .buttonStyle(WaveCircleStyle(side: 40))
                        }

                        if isExpanded && !playlist.tracks.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(Array(playlist.tracks.prefix(20).enumerated()), id: \.element.id) { tIdx, track in
                                    TrackRow(
                                        track: track,
                                        index: tIdx + 1,
                                        isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                        isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                        isFavorite: appModel.isFavorite(trackId: track.id),
                                        onPlay: {
                                            Task { @MainActor in await appModel.playPlaylist(playlist, startIndex: tIdx) }
                                        },
                                        onFavorite: {
                                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                                        }
                                    )
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .waveConnectedRow(index: idx, count: playlists.count)
                    .contextMenu {
                        Button {
                            Task { @MainActor in await appModel.playPlaylist(playlist) }
                        } label: {
                            Label("Play Playlist", systemImage: "play.fill")
                        }
                        Button(role: .destructive) {
                            pendingPlaylistRemoval = playlist
                        } label: {
                            Label("Delete Playlist", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }
}