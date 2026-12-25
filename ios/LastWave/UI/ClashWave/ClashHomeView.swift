import SwiftUI

// MARK: - Home View (Wave Signature)

struct ClashHomeView: View {
    var onOpenStats: () -> Void

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showEqualizerSheet = false
    @State private var playPulse = 0
    @State private var skipPulse = 0
    @State private var canvasPulse = 0

    private var tokens: WaveColors {
        WaveColors(theme: theme)
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                greetingHeader
                quickAccessGrid

                if let track = appModel.playback.state.currentTrack {
                    activeHeroCard(track)
                }

                statsTeaserCard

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
                        LoadingShimmerCard(height: 128)
                        LoadingShimmerCard(height: 200)
                    }
                }

                if !appModel.quickPicks.isEmpty {
                    quickPicksShelves
                }

                if !appModel.moodRadios.isEmpty {
                    moodShelves
                }

                if !appModel.history.isEmpty {
                    recentHistorySection
                }

                if appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty, !appModel.isHomeLoading, appModel.homeError == nil {
                    EmptyStateCard(
                        symbol: "music.note.list",
                        title: "Nothing here yet",
                        message: "Search for a song or connect YouTube Music to load personalized mixes.",
                        actionTitle: "Open Search"
                    ) {
                        appModel.selectedTab = .search
                    }
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "clash-home-load") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await refreshArtworkColors()
        }
        .onChange(of: appModel.playback.state.currentTrack?.id) { _, _ in
            Task { @MainActor in await refreshArtworkColors() }
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }

    // MARK: Greeting Header

    private var greetingHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greetingText)
                    .waveFont(.rowSubtitle)
                    .foregroundStyle(tokens.secondary)
                Text("LastWave")
                    .waveFont(.displayHero)
                    .foregroundStyle(tokens.primary)
            }

            Spacer(minLength: 8)

            Button(action: onOpenStats) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 16, weight: .semibold))
            }
            .buttonStyle(WaveCircleStyle(side: 42))
            .accessibilityLabel("Listening Stats")

            Button {
                showEqualizerSheet = true
            } label: {
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 16, weight: .semibold))
            }
            .buttonStyle(WaveCircleStyle(side: 42))
            .accessibilityLabel("Audio Studio and Equalizer")

            Button {
                appModel.selectedTab = .settings
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
            }
            .buttonStyle(WaveCircleStyle(side: 42))
            .accessibilityLabel("Settings")
        }
        .padding(.top, 4)
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Listening late"
        }
    }

    // MARK: Quick Access Grid

    private var quickAccessGrid: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: max(2, min(4, layout.metrics.gridColumns)))
        return LazyVGrid(columns: cols, spacing: 8) {
            quickTile(
                title: "Liked Songs",
                subtitle: "\(appModel.favorites.count) tracks",
                symbol: "heart.fill",
                tint: .pink
            ) {
                if !appModel.favorites.isEmpty {
                    Task { @MainActor in await appModel.playFavorites() }
                } else {
                    appModel.selectedTab = .library
                }
            }

            quickTile(
                title: "Downloads",
                subtitle: "\(appModel.downloads.count) offline",
                symbol: "arrow.down.circle.fill",
                tint: .green
            ) {
                if let first = appModel.downloads.first {
                    Task { @MainActor in await appModel.play(track: first, in: appModel.downloads, source: "Downloads") }
                } else {
                    appModel.selectedTab = .library
                }
            }

            quickTile(
                title: "Recent Mix",
                subtitle: appModel.history.isEmpty ? "Explore" : "\(appModel.history.count) played",
                symbol: "clock.arrow.circlepath",
                tint: tokens.accent
            ) {
                if let first = appModel.history.first {
                    Task { @MainActor in await appModel.play(track: first, in: appModel.history, source: "History") }
                } else if let section = appModel.quickPicks.first {
                    Task { @MainActor in await appModel.playSection(section) }
                }
            }

            quickTile(
                title: "Quick Picks",
                subtitle: appModel.quickPicks.isEmpty ? "Tap to load" : "\(appModel.quickPicks.first?.items.count ?? 0) tracks",
                symbol: "music.note.list",
                tint: tokens.accent
            ) {
                if let section = appModel.quickPicks.first {
                    Task { @MainActor in await appModel.playSection(section) }
                } else {
                    Task { @MainActor in await appModel.loadHome(force: true) }
                }
            }
        }
    }

    private func quickTile(title: String, subtitle: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.16)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .waveFont(.cardTitle)
                        .foregroundStyle(tokens.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .waveFont(.rowSubtitle)
                        .foregroundStyle(tokens.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(tokens.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(tokens.hairline, lineWidth: 0.7)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .pressScaleFeedback(scale: 0.97)
    }

    // MARK: Active Hero Card

    private func activeHeroCard(_ track: PlayableTrack) -> some View {
        let state = appModel.playback.state
        let artSize = min(layout.metrics.heroArtworkSize, 118)
        let canvasOn = appModel.playback.canvasState.isEnabled

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkImage(
                        url: track.artworkUrl,
                        cornerRadius: WaveMetrics.artworkRadius(for: artSize),
                        symbol: "music.note",
                        size: artSize
                    )
                    if state.isPlaying {
                        PlayingBarsView(isAnimating: true, color: .white, barCount: 4)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(6)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(state.isPlaying ? "NOW PLAYING" : (state.isBuffering ? "BUFFERING" : "PAUSED"))
                            .waveFont(.badge)
                            .foregroundStyle(tokens.accentText)
                        if let tier = state.playingQualityTier {
                            Text("· \(shortTierLabel(tier))")
                                .waveFont(.badge)
                                .foregroundStyle(tokens.secondary)
                        }
                    }

                    Text(track.title)
                        .waveFont(.sectionTitle)
                        .foregroundStyle(tokens.primary)
                        .lineLimit(2)

                    Text(track.artist)
                        .waveFont(.rowSubtitle)
                        .foregroundStyle(tokens.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    HStack(spacing: 8) {
                        Button {
                            playPulse += 1
                            Task { @MainActor in await appModel.playback.togglePlayPause() }
                        } label: {
                            ZStack {
                                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .opacity(state.isBuffering ? 0.22 : 1.0)
                                if state.isBuffering {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(tokens.onAccent)
                                }
                            }
                        }
                        .buttonStyle(WaveCircleStyle(side: 44, isProminent: true))
                        .accessibilityLabel(state.isPlaying ? "Pause" : "Play")

                        Button {
                            skipPulse += 1
                            Task { @MainActor in await appModel.playback.skipNext() }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .buttonStyle(WaveCircleStyle(side: 44))
                        .accessibilityLabel("Next track")

                        Button {
                            canvasPulse += 1
                            appModel.toggleCanvas()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: canvasOn ? "play.rectangle.fill" : "play.rectangle")
                                Text("Canvas")
                            }
                        }
                        .buttonStyle(WaveChipStyle(isSelected: canvasOn))
                        .accessibilityLabel(canvasOn ? "Canvas video on" : "Canvas video off")
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    appModel.isNowPlayingPresented = true
                }
            }
        }
        .waveCard(padding: 16, radius: WaveMetrics.cardRadius, tint: tokens.accent)
    }

    // MARK: Stats Teaser

    private var statsTeaserCard: some View {
        let minutes = appModel.history.reduce(0) { partial, track in
            partial + Int(max(track.durationMs ?? 195_000, 30_000) / 60_000)
        }
        return Button(action: onOpenStats) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tokens.accentText)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tokens.accent.opacity(0.16)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(appModel.history.isEmpty ? "Listening Overview" : "\(minutes) min in recent history")
                        .waveFont(.cardTitle)
                        .foregroundStyle(tokens.primary)
                    Text("\(appModel.favorites.count) favorites · \(appModel.downloads.count) offline · Tap for breakdown")
                        .waveFont(.rowSubtitle)
                        .foregroundStyle(tokens.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tokens.secondary)
            }
            .waveCard(padding: 14, radius: WaveMetrics.groupRadius)
        }
        .pressScaleFeedback(scale: 0.98)
        .accessibilityLabel("Open listening stats")
    }

    // MARK: Quick Picks & Moods

    private var quickPicksShelves: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(appModel.quickPicks.prefix(3))) { section in
                VStack(alignment: .leading, spacing: 10) {
                    WaveSectionTitle(
                        title: section.title,
                        actionTitle: "Play All"
                    ) {
                        Task { @MainActor in await appModel.playSection(section) }
                    }

                    let previewTracks = Array(section.items.prefix(5))
                    VStack(spacing: WaveMetrics.rowGap) {
                        ForEach(Array(previewTracks.enumerated()), id: \.element.id) { idx, track in
                            connectedTrackRow(track: track, index: idx, total: previewTracks.count) {
                                Task { @MainActor in await appModel.playSection(section, startIndex: idx) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var moodShelves: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(appModel.moodRadios.prefix(3))) { section in
                VStack(alignment: .leading, spacing: 10) {
                    WaveSectionTitle(title: section.title)
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Array(section.items.prefix(10).enumerated()), id: \.element.id) { idx, track in
                                Button {
                                    Task { @MainActor in await appModel.playSection(section, startIndex: idx) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ArtworkImage(url: track.artworkUrl, cornerRadius: 20, symbol: "waveform", size: 138)
                                        Text(track.title)
                                            .waveFont(.cardTitle)
                                            .foregroundStyle(tokens.primary)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .waveFont(.rowSubtitle)
                                            .foregroundStyle(tokens.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 138, alignment: .leading)
                                    .waveCard(padding: 10, radius: 24)
                                }
                                .pressScaleFeedback(scale: 0.96)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    private var recentHistorySection: some View {
        let items = Array(appModel.history.prefix(6))
        return VStack(alignment: .leading, spacing: 10) {
            WaveSectionTitle(title: "Recently Played") {
                appModel.selectedTab = .library
            }
            VStack(spacing: WaveMetrics.rowGap) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, track in
                    connectedTrackRow(track: track, index: idx, total: items.count) {
                        Task { @MainActor in await appModel.play(track: track, in: appModel.history, source: "Recent") }
                    }
                }
            }
        }
    }

    private func connectedTrackRow(track: PlayableTrack, index: Int, total: Int, onPlay: @escaping () -> Void) -> some View {
        let isCurrent = appModel.playback.state.currentTrack?.id == track.id
        let isPlaying = isCurrent && appModel.playback.state.isPlaying
        let isFav = appModel.isFavorite(trackId: track.id)

        return TrackRow(
            track: track,
            index: index + 1,
            isCurrent: isCurrent,
            isPlaying: isPlaying,
            isFavorite: isFav,
            onPlay: onPlay,
            onFavorite: {
                Task { @MainActor in await appModel.toggleFavorite(for: track) }
            },
            onMore: {
                appModel.playback.enqueueNext(track)
                appModel.showToast("Added “\(track.title)” to play next")
            }
        )
        .waveConnectedRow(
            index: index,
            count: total,
            horizontalPadding: 10,
            verticalPadding: 6,
            isHighlighted: isCurrent
        )
        .contextMenu {
            Button {
                onPlay()
            } label: {
                Label("Play Now", systemImage: "play.fill")
            }
            Button {
                appModel.playback.enqueueNext(track)
                appModel.showToast("Playing next")
            } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            Button {
                appModel.playback.enqueueEnd(track)
                appModel.showToast("Added to Queue")
            } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
            Button {
                Task { @MainActor in await appModel.toggleFavorite(for: track) }
            } label: {
                Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
            }
            Button {
                appModel.downloadTrack(track)
            } label: {
                Label("Download", systemImage: "arrow.down.circle")
            }
        }
    }

    private func refreshArtworkColors() async {
        await appModel.refreshArtworkColors(
            for: appModel.playback.state.currentTrack,
            fallback: theme.meshColors(alpha: 0.95)
        )
    }

    private func shortTierLabel(_ tier: AudioQualityTier) -> String {
        switch tier {
        case .youtube: return "YT"
        case .dataSaver: return "96K"
        case .mp3_320: return "320K"
        case .cdLossless: return "CD"
        case .hiRes96: return "24/96"
        case .maxHiRes192: return "192K"
        case .dolbyAtmos: return "ATMOS"
        }
    }
}