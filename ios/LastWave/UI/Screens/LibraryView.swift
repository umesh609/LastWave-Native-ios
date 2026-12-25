import SwiftUI
import UniformTypeIdentifiers

// MARK: - Library

enum LibrarySegment: String, CaseIterable, Identifiable {
    case favorites
    case downloads
    case history
    case playlists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .favorites: return "Favorites"
        case .downloads: return "Downloads"
        case .history: return "History"
        case .playlists: return "Playlists"
        }
    }

    var symbol: String {
        switch self {
        case .favorites: return "heart.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .history: return "clock.fill"
        case .playlists: return "music.note.list"
        }
    }
}

struct LibraryView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var segment: LibrarySegment = .favorites
    @State private var expandedPlaylistID: String?
    @State private var fullyExpandedPlaylistIDs: Set<String> = []
    @State private var showClearHistoryConfirm = false
    @State private var pendingDownloadRemoval: PlayableTrack?
    @State private var showPlaylistImporter = false
    @State private var pendingPlaylistRemoval: SyncedPlaylist?

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header
                segmentPicker
                content
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomClearance + 12)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await appModel.refreshLibrary() }
        .task(id: "library-refresh") {
            if appModel.favorites.isEmpty && appModel.history.isEmpty && appModel.syncedPlaylists.isEmpty {
                await appModel.refreshLibrary()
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
            Text("Your favorites and offline downloads are kept.")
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
        } message: {
            if let track = pendingDownloadRemoval {
                Text("“\(track.title)” will be removed from this iPhone. You can download it again anytime.")
            }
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
                let playlist = pendingPlaylistRemoval
                pendingPlaylistRemoval = nil
                if let playlist {
                    Task { @MainActor in await appModel.removeSyncedPlaylist(id: playlist.id) }
                }
            }
            Button("Cancel", role: .cancel) { pendingPlaylistRemoval = nil }
        } message: {
            if let playlist = pendingPlaylistRemoval {
                Text("“\(playlist.title)” will be removed from your library. Offline downloads and favorites are kept.")
            }
        }
        .fileImporter(
            isPresented: $showPlaylistImporter,
            allowedContentTypes: playlistImportContentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { @MainActor in
                    await appModel.importPlaylistFiles(from: urls)
                }
            case .failure(let error):
                let message = error.localizedDescription
                Task { @MainActor in
                    appModel.showToast("Import failed: \(message)")
                }
            }
        }
    }

    private var playlistImportContentTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText]
        if let m3u = UTType(filenameExtension: "m3u") { types.append(m3u) }
        if let m3u8 = UTType(filenameExtension: "m3u8") { types.append(m3u8) }
        return types
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Library")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(theme.primaryText)
                Text("\(appModel.favorites.count) favorites · \(appModel.downloads.count) offline · \(appModel.syncedPlaylists.count) playlists")
                    .font(.system(.caption, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                Task { @MainActor in await appModel.refreshLibrary() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(!reduceMotion && appModel.isLoadingLibrary ? 360 : 0))
                    .animation(!reduceMotion && appModel.isLoadingLibrary ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: appModel.isLoadingLibrary)
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 42))
            .disabled(appModel.isLoadingLibrary)
            .accessibilityLabel("Refresh library")
        }
        .padding(.top, 4)
    }

    // MARK: Segment Picker

    private var segmentPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(LibrarySegment.allCases) { item in
                    ChoiceChip(
                        title: item.title,
                        systemImage: item.symbol,
                        isSelected: segment == item,
                        tint: theme.accent
                    ) {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            segment = item
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch segment {
        case .favorites:
            favoritesContent
        case .downloads:
            downloadsContent
        case .history:
            historyContent
        case .playlists:
            playlistsContent
        }
    }

    // MARK: Favorites

    @ViewBuilder
    private var favoritesContent: some View {
        if appModel.favorites.isEmpty {
            EmptyStateCard(
                symbol: "heart",
                title: "No favorites yet",
                message: "Tap the heart on any song to keep it here — synced with Spotify liked songs when connected.",
                actionTitle: "Find Music"
            ) {
                appModel.selectedTab = .search
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in await appModel.playFavorites() }
                    } label: {
                        Label("Play Favorites", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(ProminentButtonStyle())

                    Button {
                        let start = appModel.favorites.indices.randomElement() ?? 0
                        Task { @MainActor in
                            if !appModel.playback.state.queue.shuffleEnabled {
                                appModel.playback.toggleShuffle()
                            }
                            await appModel.play(tracks: appModel.favorites, startIndex: start, source: "Favorites")
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
                }

                LazyVStack(spacing: 8) {
                    ForEach(Array(appModel.favorites.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: true,
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: appModel.favorites, source: "Favorites")
                                }
                            },
                            onFavorite: {
                                Task { @MainActor in await appModel.toggleFavorite(for: track) }
                            },
                            onMore: {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            }
                        )
                        .contextMenu {
                            Button {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            } label: {
                                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                appModel.playback.enqueueEnd(track)
                                appModel.showToast("Added “\(track.title)” to queue")
                            } label: {
                                Label("Add to Queue", systemImage: "text.badge.plus")
                            }
                            if appModel.downloads.contains(where: { $0.id == track.id }) {
                                Button(role: .destructive) {
                                    pendingDownloadRemoval = track
                                } label: {
                                    Label("Remove Download", systemImage: "trash")
                                }
                            } else {
                                Button {
                                    appModel.downloadTrack(track)
                                } label: {
                                    Label("Download for Offline", systemImage: "arrow.down.circle")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Downloads

    @ViewBuilder
    private var downloadsContent: some View {
        if appModel.downloads.isEmpty {
            EmptyStateCard(
                symbol: "arrow.down.circle",
                title: "No offline tracks",
                message: "Offline downloads saved to your device appear here and play instantly — even in airplane mode.",
                actionTitle: "Browse Addons"
            ) {
                appModel.selectedTab = .settings
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatusBadge(text: "\(appModel.downloads.count) offline · FLAC/AAC", symbol: "checkmark.circle.fill", tint: .green)
                    Spacer()
                    Button {
                        Task { @MainActor in
                            guard !appModel.downloads.isEmpty else { return }
                            await appModel.play(tracks: appModel.downloads, startIndex: 0, source: "Downloads")
                        }
                    } label: {
                        Label("Play All", systemImage: "play.fill")
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                }
                LazyVStack(spacing: 8) {
                    ForEach(Array(appModel.downloads.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: appModel.isFavorite(trackId: track.id),
                            trailingText: "Offline",
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: appModel.downloads, source: "Downloads")
                                }
                            },
                            onFavorite: {
                                Task { @MainActor in await appModel.toggleFavorite(for: track) }
                            },
                            onMore: {
                                pendingDownloadRemoval = track
                            }
                        )
                        .contextMenu {
                            Button {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            } label: {
                                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                appModel.playback.enqueueEnd(track)
                                appModel.showToast("Added “\(track.title)” to queue")
                            } label: {
                                Label("Add to Queue", systemImage: "text.badge.plus")
                            }
                            Button(role: .destructive) {
                                pendingDownloadRemoval = track
                            } label: {
                                Label("Remove Download", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: History

    @ViewBuilder
    private var historyContent: some View {
        if appModel.history.isEmpty {
            EmptyStateCard(
                symbol: "clock",
                title: "No listening history",
                message: "Tracks you play appear here so you can jump back into any session."
            )
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusBadge(text: "\(appModel.history.count) recent", symbol: "clock.fill", tint: theme.accent)
                    Spacer()
                    Button {
                        showClearHistoryConfirm = true
                    } label: {
                        Label("Clear History", systemImage: "trash")
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: .orange))
                }
                LazyVStack(spacing: 8) {
                    ForEach(Array(appModel.history.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: appModel.isFavorite(trackId: track.id),
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: appModel.history, source: "History")
                                }
                            },
                            onFavorite: {
                                Task { @MainActor in await appModel.toggleFavorite(for: track) }
                            },
                            onMore: {
                                appModel.playback.enqueueEnd(track)
                                appModel.showToast("Added “\(track.title)” to queue")
                            }
                        )
                        .contextMenu {
                            Button {
                                appModel.playback.enqueueNext(track)
                                appModel.showToast("Added “\(track.title)” to play next")
                            } label: {
                                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                appModel.playback.enqueueEnd(track)
                                appModel.showToast("Added “\(track.title)” to queue")
                            } label: {
                                Label("Add to Queue", systemImage: "text.badge.plus")
                            }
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

    // MARK: Playlists

    @ViewBuilder
    private var playlistsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                StatusBadge(
                    text: "\(appModel.syncedPlaylists.count) playlists",
                    symbol: "music.note.list",
                    tint: theme.accent
                )
                Spacer(minLength: 8)
                Button {
                    showPlaylistImporter = true
                } label: {
                    Label("Import File", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                .accessibilityHint("Imports an M3U, M3U8 or CSV playlist file")
            }

            if appModel.syncedPlaylists.isEmpty {
                EmptyStateCard(
                    symbol: "music.note.list",
                    title: "No playlists yet",
                    message: "Import an M3U, M3U8 or CSV file above, connect Spotify or YouTube Music in Accounts, or bring playlists over from Apple Music.",
                    actionTitle: "Open Accounts"
                ) {
                    appModel.selectedTab = .settings
                }
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(appModel.syncedPlaylists) { playlist in
                        playlistCard(playlist)
                    }
                }
            }
        }
    }

    private func playlistCard(_ playlist: SyncedPlaylist) -> some View {
        let expanded = expandedPlaylistID == playlist.id
        let showsAll = fullyExpandedPlaylistIDs.contains(playlist.id)
        let visibleTracks = showsAll ? playlist.tracks : Array(playlist.tracks.prefix(25))
        let tint: Color = playlist.id.hasPrefix("file:")
            ? theme.accent
            : (playlist.provider == .spotify ? Color.green : (playlist.provider == .youtubeMusic ? Color.red : theme.accent))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ArtworkImage(url: playlist.artworkUrl?.absoluteString, cornerRadius: 16, symbol: "music.note.list", size: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.title)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                    Text("\(playlist.trackCount) tracks · \(playlistSourceLabel(playlist))")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    if let desc = playlist.description, !desc.isEmpty {
                        Text(desc)
                            .font(.system(.caption2))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Button {
                    guard !playlist.tracks.isEmpty else {
                        appModel.showToast("This playlist has no tracks yet")
                        return
                    }
                    Task { @MainActor in await appModel.playPlaylist(playlist) }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tint.contrastingForeground)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Play playlist \(playlist.title)")

                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        expandedPlaylistID = expanded ? nil : playlist.id
                    }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel(expanded ? "Collapse playlist" : "Expand playlist")
            }

            if expanded {
                if playlist.tracks.isEmpty {
                    Text("Tracks are synced when you refresh this playlist from Accounts.")
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: index + 1,
                                isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                isFavorite: appModel.isFavorite(trackId: track.id),
                                onPlay: {
                                    Task { @MainActor in await appModel.playPlaylist(playlist, startIndex: index) }
                                },
                                onFavorite: {
                                    Task { @MainActor in await appModel.toggleFavorite(for: track) }
                                },
                                onMore: {
                                    appModel.playback.enqueueNext(track)
                                    appModel.showToast("Added “\(track.title)” to play next")
                                }
                            )
                        }
                        if playlist.tracks.count > 25 {
                            Button {
                                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                    if showsAll {
                                        fullyExpandedPlaylistIDs.remove(playlist.id)
                                    } else {
                                        fullyExpandedPlaylistIDs.insert(playlist.id)
                                    }
                                }
                            } label: {
                                Text(showsAll ? "Show Fewer Tracks" : "Show All \(playlist.tracks.count) Tracks")
                                    .font(.system(.caption, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(theme.accentOnSurface)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .pressScaleFeedback(scale: 0.96)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(14)
        .cardSurface(cornerRadius: 26, tint: tint, intensity: 0.7, elevation: 0.8)
        .contextMenu {
            Button {
                guard !playlist.tracks.isEmpty else {
                    appModel.showToast("This playlist has no tracks yet")
                    return
                }
                Task { @MainActor in await appModel.playPlaylist(playlist) }
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            Button(role: .destructive) {
                pendingPlaylistRemoval = playlist
            } label: {
                Label("Remove Playlist", systemImage: "trash")
            }
        }
    }

    private func playlistSourceLabel(_ playlist: SyncedPlaylist) -> String {
        if playlist.id.hasPrefix("desktop:") {
            return "LastWave Desktop"
        }
        if playlist.id.hasPrefix("file:") {
            return "Imported File"
        }
        return providerLabel(playlist.provider)
    }

    private func providerLabel(_ provider: AuthProvider) -> String {
        switch provider {
        case .spotify: return "Spotify"
        case .youtubeMusic: return "YouTube Music"
        case .appleMusic: return "Apple Music"
        case .lastFm: return "Apple Music / Imported"
        }
    }
}
