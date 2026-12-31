import SwiftUI


struct WavesHomeView: View {
    var onOpenStats: () -> Void

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var scheme

    @State private var playPulse = 0

    private var colors: WavesColors { WavesColors(theme: theme) }

    private var infiniteSeeds: [PlayableTrack] {
        var seen: Set<String> = []
        var seeds: [PlayableTrack] = []
        let pool = appModel.favorites + appModel.history + (appModel.quickPicks.first?.items ?? [])
        for track in pool where seeds.count < 3 {
            if seen.insert(track.id).inserted { seeds.append(track) }
        }
        return seeds
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: WavesMetrics.sectionGap) {
                greetingHeader
                    .padding(.horizontal, WavesMetrics.margin)

                if !infiniteSeeds.isEmpty {
                    infiniteRadioCard(seeds: infiniteSeeds)
                        .padding(.horizontal, WavesMetrics.margin)
                }

                QuickDialSection(playPulse: $playPulse, horizontalInset: WavesMetrics.margin)

                quickAccessSection

                if let error = appModel.homeError, appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty {
                    ErrorBanner(
                        message: error,
                        title: error.lowercased().contains("didn’t return") ? "No picks right now" : "Couldn’t reach YouTube Music",
                        systemImage: error.lowercased().contains("didn’t return") ? "music.note" : "wifi.slash",
                        retryTitle: "Retry"
                    ) {
                        Task { @MainActor in await appModel.loadHome(force: true) }
                    }
                    .padding(.horizontal, WavesMetrics.margin)
                }

                if appModel.isHomeLoading && appModel.quickPicks.isEmpty && appModel.moodRadios.isEmpty {
                    VStack(spacing: 14) {
                        LoadingShimmerCard(height: 170)
                        LoadingShimmerCard(height: 160)
                    }
                    .padding(.horizontal, WavesMetrics.margin)
                }

                ForEach(Array(appModel.quickPicks.prefix(3))) { section in
                    connectedSongsShelf(section)
                }

                if appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty, !appModel.isHomeLoading, appModel.homeError == nil {
                    EmptyStateCard(
                        symbol: "music.note.house",
                        title: "Nothing Here Yet",
                        message: "Pull down to refresh or search for music.",
                        actionTitle: "Search"
                    ) {
                        appModel.selectedTab = .search
                    }
                    .padding(.horizontal, WavesMetrics.margin)
                }
            }
            .padding(.top, WavesMetrics.gridGap)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: WavesMetrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "waves-home-init") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await appModel.refreshArtworkColors(
                for: appModel.playback.state.currentTrack ?? infiniteSeeds.first,
                fallback: theme.meshColors(alpha: 0.95)
            )
        }
    }


    private var greetingHeader: some View {
        TimelineView(.everyMinute) { ctx in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greetingText(for: ctx.date))
                        .wavesFont(.display)
                        .foregroundStyle(colors.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                    Text(ctx.date, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline)
                        .foregroundStyle(colors.secondary)
                }
                Spacer(minLength: 8)
                RealGlassContainer {
                    HStack(spacing: 8) {
                        Button(action: onOpenStats) {
                            Image(systemName: "chart.bar.fill")
                        }
                        .buttonStyle(WavesCircleStyle(isGlass: true))
                        .accessibilityLabel("Listening Stats")

                        Button {
                            appModel.selectedTab = .settings
                        } label: {
                            Image(systemName: "gearshape.fill")
                        }
                        .buttonStyle(WavesCircleStyle(isGlass: true))
                        .accessibilityLabel("Settings")
                    }
                }
            }
        }
    }

    private func greetingText(for date: Date) -> String {
        let base: String
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: base = "Good morning"
        case 12..<17: base = "Good afternoon"
        default: base = "Good evening"
        }
        let name = appModel.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? base : "\(base), \(name)"
    }


    private func infiniteRadioCard(seeds: [PlayableTrack]) -> some View {
        let palette = WavesArtworkColors(meshColors: appModel.artworkMeshColors).poster
        let first = seeds[0]
        let startsText = "Starts with \(first.title)"

        return Button {
            Task { @MainActor in await appModel.play(track: first, in: seeds + (appModel.quickPicks.first?.items ?? []), source: "Infinite Radio") }
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                coverFan(tracks: seeds)
                    .frame(maxWidth: .infinity)
                HStack(spacing: WavesMetrics.gridGap) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Infinite Radio")
                            .wavesFont(.display)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        Text(startsText)
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 56, height: 56)
                        .background(Color.white, in: Circle())
                }
            }
            .padding(WavesMetrics.margin)
            .background(
                RoundedRectangle(cornerRadius: WavesMetrics.cardRadius, style: .continuous)
                    .fill(LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: WavesMetrics.cardRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
            )
        }
        .pressScaleFeedback(scale: 0.98)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Play Infinite Radio")
        .accessibilityValue(startsText)
    }

    private func coverFan(tracks: [PlayableTrack]) -> some View {
        let angles: [Double] = [-10, 0, 10]
        return HStack(spacing: -26) {
            ForEach(Array(tracks.prefix(3).enumerated()), id: \.element.id) { idx, track in
                ArtworkImage(url: track.artworkUrl, cornerRadius: 16, symbol: "music.note", size: 78)
                    .rotationEffect(.degrees(angles[min(idx, 2)]))
                    .shadow(color: .black.opacity(0.35), radius: 10, x: 0, y: 6)
                    .zIndex(idx == 1 ? 2 : 1)
            }
        }
        .padding(.vertical, 6)
    }


    private var quickAccessSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            WavesSectionTitle(title: "Quick Access")
                .padding(.horizontal, WavesMetrics.margin)

            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    quickTile("Liked Songs", "heart.fill", .pink, "\(appModel.favorites.count) songs") {
                        if !appModel.favorites.isEmpty {
                            Task { @MainActor in await appModel.playFavorites() }
                        } else {
                            appModel.selectedTab = .library
                        }
                    }
                    quickTile("Downloads", "arrow.down.circle.fill", .teal, "\(appModel.downloads.count) offline") {
                        if let first = appModel.downloads.first {
                            Task { @MainActor in await appModel.play(track: first, in: appModel.downloads, source: "Downloads") }
                        } else {
                            appModel.selectedTab = .library
                        }
                    }
                    quickTile("History", "clock.fill", .indigo, "\(appModel.history.count) plays") {
                        if let first = appModel.history.first {
                            Task { @MainActor in await appModel.play(track: first, in: appModel.history, source: "History") }
                        } else {
                            appModel.selectedTab = .library
                        }
                    }
                    quickTile("Playlists", "square.stack.fill", .blue, "\(appModel.syncedPlaylists.count) saved") {
                        appModel.selectedTab = .library
                    }
                }
                .padding(.horizontal, WavesMetrics.margin)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func quickTile(_ title: String, _ symbol: String, _ color: Color, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                WavesQuietField(color: color)
                    .frame(height: 76)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(colors.primary)
                            .accessibilityHidden(true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: WavesMetrics.cardRadius - 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(colors.primary)
                    Text(detail).font(.footnote).foregroundStyle(colors.secondary)
                }
                .lineLimit(1)
                .padding([.horizontal, .bottom], 4)
            }
            .wavesCard(padding: 10)
            .frame(width: 136)
        }
        .buttonStyle(.plain)
    }


    private func connectedSongsShelf(_ section: BrowseSection) -> some View {
        let items = Array(section.items.prefix(8))
        let colCount = max(1, (items.count + 3) / 4)
        return VStack(alignment: .leading, spacing: 12) {
            WavesSectionTitle(title: section.title, actionTitle: "Play All") {
                Task { @MainActor in await appModel.playSection(section) }
            }
            .padding(.horizontal, WavesMetrics.margin)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(0..<colCount, id: \.self) { colIdx in
                        let start = colIdx * 4
                        let end = min(start + 4, items.count)
                        let slice = Array(items[start..<end])
                        VStack(spacing: WavesMetrics.connectedGap) {
                            ForEach(Array(slice.enumerated()), id: \.element.id) { localIdx, track in
                                let globalIdx = start + localIdx
                                let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                                TrackRow(
                                    track: track,
                                    index: globalIdx + 1,
                                    isCurrent: isCurrent,
                                    isPlaying: isCurrent && appModel.playback.state.isPlaying,
                                    isFavorite: appModel.isFavorite(trackId: track.id),
                                    onPlay: { Task { @MainActor in await appModel.playSection(section, startIndex: globalIdx) } },
                                    onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } },
                                    onMore: {
                                        appModel.playback.enqueueNext(track)
                                        appModel.showToast("Added “\(track.title)” to play next")
                                    }
                                )
                                .wavesConnectedRow(index: localIdx, count: slice.count, isCurrent: isCurrent)
                            }
                        }
                        .frame(width: sizeClass == .regular ? 360 : 326)
                    }
                }
                .padding(.horizontal, WavesMetrics.margin)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func cardsShelf(_ section: BrowseSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WavesSectionTitle(title: section.title)
                .padding(.horizontal, WavesMetrics.margin)

            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(Array(section.items.prefix(12).enumerated()), id: \.element.id) { idx, track in
                        Button {
                            Task { @MainActor in await appModel.playSection(section, startIndex: idx) }
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ArtworkImage(
                                    url: track.artworkUrl,
                                    cornerRadius: WavesMetrics.artworkRadius(for: WavesMetrics.cardArtwork),
                                    symbol: "music.note",
                                    size: WavesMetrics.cardArtwork
                                )
                                HStack(spacing: 4) {
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(colors.primary)
                                        .lineLimit(1)
                                    if track.isExplicit {
                                        ExplicitBadge()
                                    }
                                }
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(colors.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: WavesMetrics.cardArtwork, alignment: .leading)
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
                .padding(.horizontal, WavesMetrics.margin)
            }
            .scrollIndicators(.hidden)
        }
    }
}