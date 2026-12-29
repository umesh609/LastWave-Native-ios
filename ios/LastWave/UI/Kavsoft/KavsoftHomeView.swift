import SwiftUI

// MARK: - Kavsoft Home (Paging ScrollTransition Carousel + Glass Segmented Feed)

private enum KavHomeFeed: String, CaseIterable, Identifiable, Sendable {
    case forYou = "For You"
    case moods = "Moods"
    case recent = "Recent"

    var id: String { rawValue }
}

struct KavsoftHomeView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var feed: KavHomeFeed = .forYou

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header

                if !appModel.quickPicks.isEmpty {
                    featuredPagingCarousel
                }

                GlassSegmentedControl(
                    options: KavHomeFeed.allCases,
                    selection: $feed,
                    tint: theme.accent,
                    title: \.rawValue
                )

                if let error = appModel.homeError, appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty {
                    ErrorBanner(
                        message: error,
                        title: error.lowercased().contains("didn’t return") ? "No picks right now" : "Couldn’t reach YouTube Music",
                        systemImage: error.lowercased().contains("didn’t return") ? "music.note" : "wifi.slash",
                        retryTitle: "Retry"
                    ) {
                        Task { @MainActor in await appModel.loadHome(force: true) }
                    }
                }

                if appModel.isHomeLoading && appModel.quickPicks.isEmpty && appModel.moodRadios.isEmpty {
                    VStack(spacing: 12) {
                        LoadingShimmerCard(height: 170)
                        LoadingShimmerCard(height: 132)
                    }
                } else {
                    feedBody
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "kav-home-load") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await appModel.refreshArtworkColors(
                for: appModel.playback.state.currentTrack,
                fallback: theme.meshColors(alpha: 0.92)
            )
        }
        .onChange(of: appModel.playback.state.currentTrack?.id) { _, _ in
            Task { @MainActor in
                await appModel.refreshArtworkColors(
                    for: appModel.playback.state.currentTrack,
                    fallback: theme.meshColors(alpha: 0.92)
                )
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Listen Now")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("Curated mixes & Liquid Glass stage")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 8)
            Button {
                appModel.selectedTab = .settings
            } label: {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(theme.accentOnSurface)
                    .frame(width: 44, height: 44)
                    .realLiquidGlass(in: Circle(), tint: theme.accent, tintOpacity: 0.14, interactive: true, fallbackColor: theme.surface)
                    .contentShape(Circle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Open Settings")
        }
        .padding(.top, 4)
    }

    private var featuredPagingCarousel: some View {
        let cardWidth: CGFloat = layout.metrics.isTablet ? 280 : 236
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Spotlight", subtitle: "Swipe horizontally to preview")

            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(appModel.quickPicks.prefix(8)) { section in
                        spotlightCard(section, width: cardWidth)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(reduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.93))
                                    .opacity(phase.isIdentity ? 1.0 : 0.78)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func spotlightCard(_ section: BrowseSection, width: CGFloat) -> some View {
        Button {
            Task { @MainActor in await appModel.playSection(section) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                ArtworkImage(
                    url: section.items.first?.artworkUrl,
                    cornerRadius: 24,
                    symbol: "music.note.list",
                    size: width
                )
                .frame(width: width, height: width * 0.78)
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: .black.opacity(0.82), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text("\(section.items.count) tracks")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .realLiquidGlass(in: Circle(), variant: .clear, interactive: false, fallbackColor: Color.white.opacity(0.24))
                }
                .padding(14)
            }
            .frame(width: width, height: width * 0.78)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
            )
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityLabel("\(section.title), \(section.items.count) tracks")
    }

    @ViewBuilder
    private var feedBody: some View {
        switch feed {
        case .forYou:
            let featuredTracks = Array(appModel.quickPicks.flatMap(\.items).prefix(12))
            if featuredTracks.isEmpty {
                EmptyStateCard(
                    symbol: "music.note",
                    title: "Nothing here yet",
                    message: "Search for music or pull down to refresh.",
                    actionTitle: "Search"
                ) {
                    appModel.selectedTab = .search
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Quick Picks", subtitle: "Fresh tracks ready to queue")
                    LazyVStack(spacing: 8) {
                        ForEach(Array(featuredTracks.enumerated()), id: \.element.id) { index, track in
                            trackRow(track, index: index, list: featuredTracks, source: "Quick Picks")
                        }
                    }
                }
            }

        case .moods:
            if appModel.moodRadios.isEmpty {
                EmptyStateCard(
                    symbol: "waveform.circle",
                    title: "No mood stations",
                    message: "Pull down to reload moods and mixes.",
                    actionTitle: "Retry"
                ) {
                    Task { @MainActor in await appModel.loadHome(force: true) }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Moods & Genres", subtitle: "Tap a station to stream")
                    let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: layout.metrics.gridColumns)
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(Array(appModel.moodRadios.enumerated()), id: \.element.id) { idx, mood in
                            Button {
                                Task { @MainActor in await appModel.playSection(mood) }
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(LinearGradient(colors: [swatchColor(idx), swatchColor(idx + 2).opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(height: 108)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(mood.title)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        Text("\(mood.items.count) tracks")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.8))
                                    }
                                    .padding(12)
                                }
                            }
                            .pressScaleFeedback(scale: 0.96)
                        }
                    }
                }
            }

        case .recent:
            if appModel.history.isEmpty {
                EmptyStateCard(
                    symbol: "clock",
                    title: "No listening history",
                    message: "Songs you play will collect here for instant replay.",
                    actionTitle: "Explore Music"
                ) {
                    appModel.selectedTab = .search
                }
            } else {
                let items = Array(appModel.history.prefix(25))
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Recently Played", subtitle: "\(items.count) tracks")
                    LazyVStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                            trackRow(track, index: index, list: items, source: "Recent")
                        }
                    }
                }
            }
        }
    }

    private func trackRow(_ track: PlayableTrack, index: Int, list: [PlayableTrack], source: String) -> some View {
        TrackRow(
            track: track,
            index: index + 1,
            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
            isFavorite: appModel.isFavorite(trackId: track.id),
            onPlay: {
                Task { @MainActor in await appModel.play(track: track, in: list, source: source) }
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
        }
    }

    private func swatchColor(_ idx: Int) -> Color {
        let palette: [Color] = [
            Color(hex: 0x3A3668), Color(hex: 0x1D5C63), Color(hex: 0x6A3059),
            Color(hex: 0x2F4858), Color(hex: 0x5C4033), Color(hex: 0x274E42)
        ]
        return palette[idx % palette.count]
    }
}