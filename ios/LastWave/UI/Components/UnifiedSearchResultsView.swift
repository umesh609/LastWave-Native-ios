import SwiftUI

enum WavesSearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case songs
    case videos
    case artists
    case favorites
    case downloaded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .songs: return "Songs"
        case .videos: return "Videos"
        case .artists: return "Artists"
        case .favorites: return "Favorites"
        case .downloaded: return "Downloaded"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .songs: return "music.note"
        case .videos: return "play.rectangle.fill"
        case .artists: return "person.2.fill"
        case .favorites: return "heart.fill"
        case .downloaded: return "arrow.down.circle.fill"
        }
    }
}

struct SearchScopePillsBar: View {
    @Binding var selection: WavesSearchFilter
    var useSpotifyTint: Bool = false

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeFill: Color {
        useSpotifyTint ? EeveeColors(theme: theme).spotifyGreen : theme.accent
    }

    private var activeText: Color {
        useSpotifyTint ? EeveeColors(theme: theme).onSpotifyGreen : theme.accent.contrastingForeground
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(WavesSearchFilter.allCases) { item in
                    let isSelected = selection == item
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            selection = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(item.title)
                                .font(.system(.caption, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? activeText : theme.primaryText)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? activeFill : theme.subtleFill)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : theme.hairlineBorder, lineWidth: 0.6)
                        )
                        .frame(minHeight: 40)
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.95)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }
}

struct SearchVideosSection: View {
    @Binding var pendingDownloadRemoval: PlayableTrack?
    var useWavesConnectedRows: Bool = false

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if appModel.isSearchingVideos && appModel.videoSearchResults.isEmpty {
                VStack(spacing: 10) {
                    ForEach(0..<5, id: \.self) { _ in
                        LoadingShimmerCard(height: 64)
                    }
                }
            } else if let error = appModel.videoSearchError, appModel.videoSearchResults.isEmpty {
                ErrorBanner(
                    message: error,
                    title: "Couldn’t load videos",
                    systemImage: "wifi.slash",
                    retryTitle: "Retry"
                ) {
                    Task { @MainActor in
                        await appModel.searchVideos(query: appModel.searchQuery, force: true)
                    }
                }
            } else if appModel.videoSearchResults.isEmpty {
                EmptyStateCard(
                    symbol: "play.rectangle",
                    title: "No videos found",
                    message: "Try another title or artist keyword for music videos."
                )
            } else {
                let items = appModel.videoSearchResults
                VStack(spacing: useWavesConnectedRows ? WavesMetrics.connectedGap : 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                        let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                        let isFav = appModel.isFavorite(trackId: track.id)
                        let row = TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: isCurrent,
                            isPlaying: appModel.playback.state.isPlaying && isCurrent,
                            isFavorite: isFav,
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: items, source: "Videos · \(appModel.searchQuery)")
                                }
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
                            Button {
                                appModel.openArtist(for: track)
                            } label: {
                                Label("View Artist", systemImage: "person.crop.circle")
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

                        if useWavesConnectedRows {
                            row.wavesConnectedRow(index: index, count: items.count, isCurrent: isCurrent)
                        } else {
                            row
                        }
                    }
                }

                if appModel.videoSearchContinuation != nil {
                    HStack {
                        Spacer()
                        if appModel.isLoadingMoreVideos {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Loading more videos…")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .padding(.vertical, 12)
                        } else {
                            Button {
                                Task { @MainActor in await appModel.loadMoreVideos() }
                            } label: {
                                Label("Load More Videos", systemImage: "arrow.down.circle")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                        }
                        Spacer()
                    }
                    .padding(.top, 4)
                    .onAppear {
                        Task { @MainActor in await appModel.loadMoreVideos() }
                    }
                }
            }
        }
        .task(id: appModel.searchQuery) {
            await appModel.searchVideos(query: appModel.searchQuery)
        }
    }
}

struct SearchArtistsSection: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        if appModel.artistResults.isEmpty {
            EmptyStateCard(
                symbol: "person.2",
                title: "No matching artists",
                message: "Search for a band or solo artist name."
            )
        } else {
            LazyVStack(spacing: 8) {
                ForEach(appModel.artistResults) { artist in
                    Button {
                        appModel.openArtist(name: artist.name, browseId: artist.id, artworkUrl: artist.artworkUrl)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkImage(
                                url: artist.artworkUrl,
                                cornerRadius: 24,
                                symbol: "person.fill",
                                size: 48
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name)
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                if let sub = artist.subtitle, !sub.isEmpty {
                                    Text(sub)
                                        .font(.system(.caption))
                                        .foregroundStyle(theme.secondaryText)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 58)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.98)
                }
            }
        }
    }
}

enum SearchFilterHelpers {
    static func localFiltered(pool: [PlayableTrack], query: String) -> [PlayableTrack] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return pool }
        return pool.filter {
            $0.title.localizedCaseInsensitiveContains(q) ||
            $0.artist.localizedCaseInsensitiveContains(q) ||
            ($0.album?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }
}