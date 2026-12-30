import SwiftUI

struct ArtistDetailSheet: View {
    let initialRequest: ArtistNavigationRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme

    var body: some View {
        NavigationStack {
            ArtistDetailView(
                request: initialRequest,
                onClose: { dismiss() },
                onCloseSheet: { dismiss() }
            )
            .navigationDestination(for: ArtistRelease.self) { release in
                ArtistReleaseView(release: release, onCloseSheet: { dismiss() })
            }
            .navigationDestination(for: ArtistSummary.self) { related in
                ArtistDetailView(
                    request: ArtistNavigationRequest(
                        name: related.name,
                        browseId: related.id,
                        artworkUrl: related.artworkUrl
                    ),
                    onClose: nil,
                    onCloseSheet: { dismiss() }
                )
            }
        }
        .tint(theme.accentOnBackground)
    }
}

struct ArtistResultsStrip: View {
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(ThemeController.self) private var theme

    var body: some View {
        if !appModel.artistResults.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Artists")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(appModel.artistResults) { artist in
                            ArtistStripItem(artist: artist) {
                                appModel.openArtist(
                                    name: artist.name,
                                    browseId: artist.id,
                                    artworkUrl: artist.artworkUrl
                                )
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

private struct ArtistStripItem: View {
    let artist: ArtistSummary
    let onTap: () -> Void

    @Environment(ThemeController.self) private var theme

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ArtworkImage(url: artist.artworkUrl, cornerRadius: 36, symbol: "person.fill", size: 72)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.7))
                Text(artist.name)
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .frame(width: 86)
                if let subtitle = artist.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .frame(width: 86)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressScaleFeedback(scale: 0.95)
        .accessibilityLabel(artist.name)
    }
}

struct ArtistDetailView: View {
    let request: ArtistNavigationRequest
    var onClose: (() -> Void)? = nil
    var onCloseSheet: (() -> Void)? = nil

    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detail: ArtistDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showAllTopTracks = false
    @State private var isBioExpanded = false
    @State private var pendingDownloadRemoval: PlayableTrack?

    private var taskKey: String {
        "\(request.id)|\(request.browseId ?? "")|\(request.name)"
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                headerSection(metrics: metrics)
                contentBody(metrics: metrics)
            }
            .padding(.bottom, 36)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .modifier(ArtistNavigationChromeModifier(
            title: detail?.name ?? request.name,
            isRoot: onClose != nil,
            onCloseSheet: onCloseSheet
        ))
        .overlay(alignment: .topTrailing) {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 36))
                .padding(.top, 14)
                .padding(.trailing, metrics.screenPadding)
                .accessibilityLabel("Close artist page")
            }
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
        .task(id: taskKey) {
            await loadArtist()
        }
    }

    @ViewBuilder
    private func headerSection(metrics: DeviceLayoutMetrics) -> some View {
        let displayName = detail?.name ?? request.name
        let subscriberText = detail?.subscriberText
        let bannerUrl = detail?.bannerUrl
        let avatarUrl = detail?.artworkUrl ?? request.artworkUrl ?? bannerUrl

        if let bannerUrl, !bannerUrl.isEmpty {
            Color.clear
                .frame(height: 256)
                .overlay {
                    ArtworkImage(url: bannerUrl, cornerRadius: 0, symbol: "music.mic")
                }
                .overlay {
                    LinearGradient(
                        colors: [.clear, theme.background.opacity(0.68), theme.background],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .center, spacing: 12) {
                        if let avatarUrl, !avatarUrl.isEmpty, avatarUrl != bannerUrl {
                            ArtworkImage(url: avatarUrl, cornerRadius: 28, symbol: "person.fill", size: 56)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.8))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(displayName)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                            if let subscriberText, !subscriberText.isEmpty {
                                Text(subscriberText)
                                    .font(.system(.footnote, weight: .medium))
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, metrics.screenPadding)
                    .padding(.bottom, 10)
                }
                .clipped()
        } else {
            VStack(spacing: 12) {
                ArtworkImage(url: avatarUrl, cornerRadius: 56, symbol: "person.fill", size: 112)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.8))
                VStack(spacing: 4) {
                    Text(displayName)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if let subscriberText, !subscriberText.isEmpty {
                        Text(subscriberText)
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, onClose != nil ? 54 : 18)
            .padding(.bottom, 4)
            .background(
                LinearGradient(
                    colors: [theme.surface, theme.background],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    @ViewBuilder
    private func contentBody(metrics: DeviceLayoutMetrics) -> some View {
        if isLoading && detail == nil {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<5, id: \.self) { _ in
                    LoadingShimmerCard(height: 62)
                }
            }
            .padding(.horizontal, metrics.screenPadding)
        } else if let errorMessage, detail == nil {
            ErrorBanner(
                message: errorMessage,
                title: "Couldn’t load artist",
                systemImage: "wifi.slash",
                retryTitle: "Retry"
            ) {
                Task { @MainActor in await loadArtist() }
            }
            .padding(.horizontal, metrics.screenPadding)
        } else if let detail {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                if !detail.topTracks.isEmpty {
                    actionButtons(for: detail)
                        .padding(.horizontal, metrics.screenPadding)
                    topSongsSection(for: detail)
                        .padding(.horizontal, metrics.screenPadding)
                }

                if !detail.albums.isEmpty {
                    releaseShelf(title: "Albums", releases: detail.albums, padding: metrics.screenPadding)
                }

                if !detail.singles.isEmpty {
                    releaseShelf(title: "Singles & EPs", releases: detail.singles, padding: metrics.screenPadding)
                }

                if !detail.relatedArtists.isEmpty {
                    relatedArtistsShelf(artists: detail.relatedArtists, padding: metrics.screenPadding)
                }

                if let description = detail.description?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty {
                    aboutSection(description: description)
                        .padding(.horizontal, metrics.screenPadding)
                }

                if detail.topTracks.isEmpty && detail.albums.isEmpty && detail.singles.isEmpty && detail.relatedArtists.isEmpty {
                    EmptyStateCard(
                        symbol: "person.wave.2",
                        title: detail.name,
                        message: "No songs or releases were returned for this artist.",
                        actionTitle: "Retry"
                    ) {
                        Task { @MainActor in await loadArtist() }
                    }
                    .padding(.horizontal, metrics.screenPadding)
                }
            }
        }
    }

    private func actionButtons(for detail: ArtistDetail) -> some View {
        HStack(spacing: 12) {
            Button {
                Task { @MainActor in
                    await appModel.play(tracks: detail.topTracks, startIndex: 0, source: detail.name)
                }
            } label: {
                Label("Play", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))

            Button {
                Task { @MainActor in
                    guard !detail.topTracks.isEmpty else { return }
                    if !appModel.playback.state.queue.shuffleEnabled {
                        appModel.playback.toggleShuffle()
                    }
                    let start = Int.random(in: 0..<detail.topTracks.count)
                    await appModel.play(tracks: detail.topTracks, startIndex: start, source: detail.name)
                }
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
        }
    }

    private func topSongsSection(for detail: ArtistDetail) -> some View {
        let visibleCount = showAllTopTracks ? detail.topTracks.count : min(detail.topTracks.count, 5)
        let displayed = Array(detail.topTracks.prefix(visibleCount))
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Top Songs",
                actionTitle: detail.topTracks.count > 5
                    ? (showAllTopTracks ? "Show Less" : "See All (\(detail.topTracks.count))")
                    : nil
            ) {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                    showAllTopTracks.toggle()
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(displayed.enumerated()), id: \.element.id) { idx, track in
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
                            Task { @MainActor in
                                await appModel.play(track: track, in: detail.topTracks, source: detail.name)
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
                            Task { @MainActor in
                                await appModel.play(track: track, in: detail.topTracks, source: detail.name)
                            }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                        }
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
                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                        } label: {
                            Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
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

                    if idx < displayed.count - 1 {
                        Divider()
                            .background(theme.hairline)
                            .padding(.leading, 58)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                    )
            )
        }
    }

    private func releaseShelf(title: String, releases: [ArtistRelease], padding: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
                .padding(.horizontal, padding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(releases) { release in
                        NavigationLink(value: release) {
                            ArtistReleaseCard(release: release)
                        }
                        .buttonStyle(.plain)
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
                .padding(.horizontal, padding)
                .padding(.vertical, 2)
            }
        }
    }

    private func relatedArtistsShelf(artists: [ArtistSummary], padding: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Fans Also Like")
                .padding(.horizontal, padding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(artists) { artist in
                        NavigationLink(value: artist) {
                            VStack(spacing: 6) {
                                ArtworkImage(url: artist.artworkUrl, cornerRadius: 46, symbol: "person.fill", size: 92)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.7))
                                Text(artist.name)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 96)
                                if let subtitle = artist.subtitle, !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.system(.caption2))
                                        .foregroundStyle(theme.secondaryText)
                                        .lineLimit(1)
                                        .frame(width: 96)
                                }
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pressScaleFeedback(scale: 0.95)
                    }
                }
                .padding(.horizontal, padding)
                .padding(.vertical, 2)
            }
        }
    }

    private func aboutSection(description: String) -> some View {
        let needsToggle = description.count > 160 || description.contains("\n")
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "About")
            VStack(alignment: .leading, spacing: 8) {
                Text(description)
                    .font(.system(.subheadline))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(isBioExpanded ? nil : 4)
                    .fixedSize(horizontal: false, vertical: true)
                if needsToggle {
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            isBioExpanded.toggle()
                        }
                    } label: {
                        Text(isBioExpanded ? "Less" : "More")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(theme.accentOnSurface)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                    )
            )
        }
    }

    private func loadArtist() async {
        isLoading = true
        errorMessage = nil
        do {
            let loaded: ArtistDetail
            if let browseId = request.browseId, !browseId.isEmpty {
                loaded = try await appModel.innerTube.fetchArtistDetail(browseId: browseId)
            } else {
                loaded = try await appModel.innerTube.fetchArtistDetail(name: request.name)
            }
            detail = loaded
            isLoading = false
        } catch {
            if error is CancellationError { return }
            if case LastWaveError.cancelled = error { return }
            if detail == nil {
                errorMessage = artistFriendlyErrorMessage(for: error)
            }
            isLoading = false
        }
    }
}

private struct ArtistNavigationChromeModifier: ViewModifier {
    let title: String
    let isRoot: Bool
    var onCloseSheet: (() -> Void)?

    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        if isRoot {
            content
                .toolbar(.hidden, for: .navigationBar)
        } else {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let onCloseSheet {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(action: onCloseSheet) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(theme.primaryText)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Close artist page")
                        }
                    }
                }
        }
    }
}

private struct ArtistReleaseCard: View {
    let release: ArtistRelease

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkImage(url: release.artworkUrl, cornerRadius: 12, symbol: "square.stack.fill", size: 148)
            Text(release.title)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 148, alignment: .leading)
            let meta = [release.isSingle ? "Single" : "Album", release.year ?? release.subtitle]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            if !meta.isEmpty {
                Text(meta)
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .frame(width: 148, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
    }
}

struct ArtistReleaseView: View {
    let release: ArtistRelease
    var onCloseSheet: (() -> Void)? = nil

    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @State private var tracks: [PlayableTrack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var pendingDownloadRemoval: PlayableTrack?

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                VStack(spacing: 12) {
                    ArtworkImage(url: release.artworkUrl, cornerRadius: 16, symbol: "square.stack.fill", size: 168)
                    VStack(spacing: 4) {
                        Text(release.title)
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .multilineTextAlignment(.center)
                        let meta = [release.isSingle ? "Single / EP" : "Album", release.year, release.subtitle]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.system(.footnote, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            Task { @MainActor in
                                await appModel.play(tracks: tracks, startIndex: 0, source: release.title)
                            }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                        .disabled(tracks.isEmpty)

                        Button {
                            Task { @MainActor in
                                guard !tracks.isEmpty else { return }
                                if !appModel.playback.state.queue.shuffleEnabled {
                                    appModel.playback.toggleShuffle()
                                }
                                let start = Int.random(in: 0..<tracks.count)
                                await appModel.play(tracks: tracks, startIndex: start, source: release.title)
                            }
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
                        .disabled(tracks.isEmpty)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)

                if isLoading && tracks.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(0..<6, id: \.self) { _ in
                            LoadingShimmerCard(height: 60)
                        }
                    }
                } else if let errorMessage, tracks.isEmpty {
                    ErrorBanner(
                        message: errorMessage,
                        title: "Couldn’t load release",
                        systemImage: "wifi.slash",
                        retryTitle: "Retry"
                    ) {
                        Task { @MainActor in await loadTracks() }
                    }
                } else if tracks.isEmpty {
                    EmptyStateCard(
                        symbol: "music.note.list",
                        title: "No tracks found",
                        message: "This release did not return playable tracks.",
                        actionTitle: "Retry"
                    ) {
                        Task { @MainActor in await loadTracks() }
                    }
                } else {
                    VStack(spacing: 0) {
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
                                    Task { @MainActor in
                                        await appModel.play(track: track, in: tracks, source: release.title)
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
                                    Task { @MainActor in
                                        await appModel.play(track: track, in: tracks, source: release.title)
                                    }
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                }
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
                                    Task { @MainActor in await appModel.toggleFavorite(for: track) }
                                } label: {
                                    Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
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

                            if idx < tracks.count - 1 {
                                Divider()
                                    .background(theme.hairline)
                                    .padding(.leading, 58)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                            )
                    )
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 16)
            .padding(.bottom, 36)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .navigationTitle(release.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onCloseSheet {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onCloseSheet) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close artist page")
                }
            }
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
        .task(id: release.id) {
            await loadTracks()
        }
    }

    private func loadTracks() async {
        isLoading = true
        errorMessage = nil
        do {
            tracks = try await appModel.innerTube.fetchReleaseTracks(browseId: release.id)
            isLoading = false
        } catch {
            if error is CancellationError { return }
            if case LastWaveError.cancelled = error { return }
            if tracks.isEmpty {
                errorMessage = artistFriendlyErrorMessage(for: error)
            }
            isLoading = false
        }
    }
}

private func artistFriendlyErrorMessage(for error: Error) -> String {
    if case LastWaveError.httpError(let code, _) = error {
        return "YouTube Music returned an error (HTTP \(code)). Try again in a moment."
    }
    if case LastWaveError.unauthorized = error {
        return "Your saved YouTube Music sign-in expired. Refreshing or signing in again may help."
    }
    if case LastWaveError.networkFailure(let detail) = error {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Check your internet connection and try again." : trimmed
    }
    return error.localizedDescription
}