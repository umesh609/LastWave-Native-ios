import SwiftUI
import UniformTypeIdentifiers


struct WavesLibraryView: View {
    enum SortOrder: String, CaseIterable, Identifiable {
        case added = "Added Order"
        case title = "Title"
        case artist = "Artist"
        var id: String { rawValue }
    }

    var onOpenStats: () -> Void

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var segment: LibrarySegment = .favorites
    @State private var sortOrder: SortOrder = .added
    @State private var expandedPlaylistID: String?
    @State private var showPlaylistImporter = false
    @State private var showTakeoutImporter = false
    @State private var showClearHistoryConfirm = false
    @State private var pendingDownloadRemoval: PlayableTrack?
    @State private var pendingPlaylistRemoval: SyncedPlaylist?

    private var colors: WavesColors { WavesColors(theme: theme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WavesMetrics.sectionGap) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Library")
                        .wavesFont(.display)
                        .foregroundStyle(colors.primary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onOpenStats) {
                        Label("Stats", systemImage: "chart.bar.fill")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: false))
                }

                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in await appModel.shuffleAllLibrary() }
                    } label: {
                        Label("Shuffle Library", systemImage: "shuffle")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: true, fillsWidth: true))

                    Button {
                        showTakeoutImporter = true
                    } label: {
                        Label("Takeout JSON", systemImage: "tray.and.arrow.down")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: false, fillsWidth: false))
                }

                tilesSection

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        WavesSegments(options: LibrarySegment.allCases, selection: $segment, title: { $0.title })

                        Menu {
                            ForEach(SortOrder.allCases) { order in
                                Button {
                                    sortOrder = order
                                } label: {
                                    if sortOrder == order {
                                        Label(order.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(order.rawValue)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(colors.primary)
                                .frame(width: 44, height: 44)
                                .background(colors.control, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Sort order: \(sortOrder.rawValue)")
                    }

                    segmentContent
                }
            }
            .padding(.horizontal, WavesMetrics.margin)
            .padding(.top, WavesMetrics.gridGap)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: WavesMetrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .googleTakeoutImporter(isPresented: $showTakeoutImporter)
        .refreshable { await appModel.refreshLibrary() }
        .task(id: "waves-lib-init") {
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


    private var tilesSection: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
        return VStack(spacing: 12) {
            wideTile(
                "Liked Songs",
                symbol: "heart.fill",
                detail: "\(appModel.favorites.count) songs",
                tracks: appModel.favorites
            ) {
                segment = .favorites
            }

            LazyVGrid(columns: cols, spacing: 12) {
                compactTile("Downloads", symbol: "arrow.down", count: appModel.downloads.count) { segment = .downloads }
                compactTile("History", symbol: "clock.fill", count: appModel.history.count) { segment = .history }
                compactTile("Playlists", symbol: "square.stack.fill", count: appModel.syncedPlaylists.count) { segment = .playlists }
                compactTile("Queued", symbol: "list.bullet", count: appModel.playback.state.queue.items.count) {
                    appModel.isNowPlayingPresented = true
                }
            }
        }
    }

    private func wideTile(_ title: String, symbol: String, detail: String, tracks: [PlayableTrack], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    tileSymbol(symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).wavesFont(.title).foregroundStyle(colors.primary)
                        Text(detail).font(.subheadline).foregroundStyle(colors.secondary)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: -32) {
                    ForEach(Array(tracks.prefix(3).enumerated()), id: \.element.id) { idx, track in
                        ArtworkImage(url: track.artworkUrl, cornerRadius: 16, symbol: "music.note", size: 68)
                            .shadow(color: .black.opacity(0.22), radius: 6)
                            .zIndex(Double(-idx))
                    }
                }
            }
            .wavesCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    private func compactTile(_ title: String, symbol: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    tileSymbol(symbol)
                    Spacer(minLength: 0)
                    Text("\(count)").wavesFont(.number).foregroundStyle(colors.primary)
                }
                Text(title).wavesFont(.section).foregroundStyle(colors.primary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .wavesCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    private func tileSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.headline)
            .foregroundStyle(colors.primary)
            .frame(width: WavesMetrics.minTapTarget, height: WavesMetrics.minTapTarget)
            .background(
                colors.control,
                in: RoundedRectangle(cornerRadius: WavesMetrics.artworkRadius(for: WavesMetrics.minTapTarget), style: .continuous)
            )
    }


    @ViewBuilder
    private var segmentContent: some View {
        switch segment {
        case .favorites:
            trackGroup(sorted(appModel.favorites), source: "Liked Songs", emptySymbol: "heart", emptyTitle: "No Liked Songs", emptyDetail: "Like a song to save it here.")
        case .downloads:
            trackGroup(sorted(appModel.downloads), source: "Downloads", emptySymbol: "arrow.down.circle", emptyTitle: "No Downloads", emptyDetail: "Download songs for offline playback.")
        case .history:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        showTakeoutImporter = true
                    } label: {
                        Label("Import Google Takeout", systemImage: "tray.and.arrow.down")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: false, fillsWidth: false))
                    Spacer()
                    if !appModel.history.isEmpty {
                        Button("Clear", role: .destructive) { showClearHistoryConfirm = true }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(minHeight: 44)
                    }
                }
                trackGroup(sorted(appModel.history), source: "History", emptySymbol: "clock", emptyTitle: "No History Yet", emptyDetail: "Songs you play or import from Google Takeout watch-history.json appear here.")
            }
        case .playlists:
            playlistsSection
        }
    }

    private func sorted(_ tracks: [PlayableTrack]) -> [PlayableTrack] {
        switch sortOrder {
        case .added: return tracks
        case .title: return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist: return tracks.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        }
    }

    @ViewBuilder
    private func trackGroup(_ tracks: [PlayableTrack], source: String, emptySymbol: String, emptyTitle: String, emptyDetail: String) -> some View {
        if tracks.isEmpty {
            EmptyStateCard(symbol: emptySymbol, title: emptyTitle, message: emptyDetail)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in await appModel.play(tracks: tracks, startIndex: 0, source: source) }
                    } label: {
                        Label("Play", systemImage: "play.fill")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: true, fillsWidth: true))

                    Button {
                        let idx = Int.random(in: 0..<tracks.count)
                        Task { @MainActor in await appModel.play(tracks: tracks, startIndex: idx, source: source) }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .buttonStyle(WavesPillStyle(isProminent: false, fillsWidth: true))
                }

                VStack(spacing: WavesMetrics.connectedGap) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                        let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                        let isFav = appModel.isFavorite(trackId: track.id)
                        TrackRow(
                            track: track,
                            index: idx + 1,
                            isCurrent: isCurrent,
                            isPlaying: isCurrent && appModel.playback.state.isPlaying,
                            isFavorite: isFav,
                            trailingText: segment == .history ? LibraryHistoryFormatting.trailingLabel(for: track, records: appModel.takeoutHistory) : nil,
                            onPlay: { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } },
                            onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } },
                            onMore: {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            }
                        )
                        .wavesConnectedRow(index: idx, count: tracks.count, isCurrent: isCurrent)
                        .contextMenu {
                            Button { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } } label: { Label("Play", systemImage: "play.fill") }
                            Button { appModel.playback.enqueueNext(track) } label: { Label("Play Next", systemImage: "text.insert") }
                            if segment == .downloads {
                                Button(role: .destructive) { pendingDownloadRemoval = track } label: { Label("Remove Download", systemImage: "trash") }
                            } else {
                                Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                            }
                        }
                    }
                }
            }
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                showPlaylistImporter = true
            } label: {
                Label("Import Playlist File", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(WavesPillStyle(isProminent: false, fillsWidth: true))

            if appModel.syncedPlaylists.isEmpty {
                EmptyStateCard(symbol: "music.note.list", title: "No Playlists Yet", message: "Import M3U/CSV playlists or connect Spotify & YouTube Music in Settings.")
            } else {
                VStack(spacing: WavesMetrics.connectedGap) {
                    let list = appModel.syncedPlaylists
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, playlist in
                        let isExpanded = expandedPlaylistID == playlist.id
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                ArtworkImage(url: playlist.artworkUrl?.absoluteString, cornerRadius: 12, symbol: "music.note.list", size: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.title).wavesFont(.section).foregroundStyle(colors.primary).lineLimit(1)
                                    Text("\(playlist.trackCount) songs").font(.caption).foregroundStyle(colors.secondary)
                                }
                                Spacer()
                                Button {
                                    Task { @MainActor in await appModel.playPlaylist(playlist) }
                                } label: {
                                    Image(systemName: "play.fill")
                                }
                                .buttonStyle(WavesCircleStyle(side: 40, isProminent: true))

                                Button {
                                    withAnimation(reduceMotion ? nil : .snappy) {
                                        expandedPlaylistID = isExpanded ? nil : playlist.id
                                    }
                                } label: {
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                }
                                .buttonStyle(WavesCircleStyle(side: 40))
                            }
                            if isExpanded && !playlist.tracks.isEmpty {
                                VStack(spacing: 4) {
                                    ForEach(Array(playlist.tracks.prefix(20).enumerated()), id: \.element.id) { tIdx, track in
                                        TrackRow(
                                            track: track,
                                            index: tIdx + 1,
                                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                            isFavorite: appModel.isFavorite(trackId: track.id),
                                            onPlay: { Task { @MainActor in await appModel.playPlaylist(playlist, startIndex: tIdx) } },
                                            onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } }
                                        )
                                    }
                                }
                            }
                        }
                        .wavesConnectedRow(index: idx, count: list.count)
                        .contextMenu {
                            Button { Task { @MainActor in await appModel.playPlaylist(playlist) } } label: { Label("Play", systemImage: "play.fill") }
                            Button(role: .destructive) { pendingPlaylistRemoval = playlist } label: { Label("Delete Playlist", systemImage: "trash") }
                        }
                    }
                }
            }
        }
    }
}