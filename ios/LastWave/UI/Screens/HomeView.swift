import SwiftUI

// MARK: - Home

struct HomeView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var playPulse = 0
    @State private var skipPulse = 0
    @State private var canvasPulse = 0

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header
                heroCard
                pillsRow

                if let error = appModel.homeError, appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty {
                    ErrorBanner(message: error, retryTitle: "Retry") {
                        Task { @MainActor in await appModel.loadHome(force: true) }
                    }
                }

                if appModel.isHomeLoading && appModel.quickPicks.isEmpty && appModel.moodRadios.isEmpty {
                    VStack(spacing: 14) {
                        LoadingShimmerCard(height: 150)
                        HStack(spacing: 14) {
                            LoadingShimmerCard(height: 172)
                            LoadingShimmerCard(height: 172)
                        }
                    }
                }

                if !appModel.quickPicks.isEmpty {
                    quickPicksSection
                }

                if !appModel.moodRadios.isEmpty {
                    moodSection
                }

                if !appModel.history.isEmpty {
                    recentSection
                }

                if appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty, !appModel.isHomeLoading, appModel.homeError == nil {
                    EmptyStateCard(
                        symbol: "sparkles",
                        title: "Nothing here yet",
                        message: "Search for a song or connect YouTube Music to get personalized Quick Picks and Mood radios.",
                        actionTitle: "Explore Search"
                    ) {
                        appModel.selectedTab = .search
                    }
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomClearance + 12)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "home-initial") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await refreshBackdrop()
        }
        .onChange(of: appModel.playback.state.currentTrack?.id) { _, _ in
            Task { @MainActor in await refreshBackdrop() }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }

    private func refreshBackdrop() async {
        let fallback = theme.meshColors(alpha: 0.9)
        await appModel.refreshArtworkColors(for: appModel.playback.state.currentTrack, fallback: fallback)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting)
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(theme.accentOnBackground)
                    .textCase(.uppercase)
                Text("LastWave")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(theme.primaryText)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    theme.cyclePalette()
                }
                appModel.showToast("Palette · \(theme.palette.name)")
            } label: {
                Image(systemName: "paintpalette.fill")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 42, tint: theme.accent))
            .accessibilityLabel("Cycle color palette, current \(theme.palette.name)")

            Button {
                appModel.selectedTab = .settings
            } label: {
                Image(systemName: "person.crop.circle.fill")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 42, tint: theme.accentSecondary))
            .accessibilityLabel("Open settings and accounts")
        }
        .padding(.top, 4)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Late night session"
        }
    }

    // MARK: Hero

    @ViewBuilder
    private var heroCard: some View {
        if let track = appModel.playback.state.currentTrack {
            nowPlayingHero(track)
        } else {
            startHero
        }
    }

    private func nowPlayingHero(_ track: PlayableTrack) -> some View {
        let state = appModel.playback.state
        let artSize = min(layout.metrics.heroArtworkSize, 132)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkImage(url: track.artworkUrl, cornerRadius: 20, symbol: "music.note", size: artSize)
                    if state.isPlaying {
                        PlayingBarsView(isAnimating: true, color: .white, barCount: 4)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.45)))
                            .padding(6)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(state.isPlaying ? "NOW PLAYING" : (state.isBuffering ? "BUFFERING" : "PAUSED"))
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(theme.accentOnSurface)
                        if let badge = state.playingQualityTier?.displayName {
                            Text("· \(shortQuality(badge))")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    Text(track.title)
                        .font(.system(.title3, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                    Text(track.artist)
                        .font(.system(.subheadline, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    HStack(spacing: 10) {
                        Button {
                            playPulse += 1
                            Task { @MainActor in await appModel.playback.togglePlayPause() }
                        } label: {
                            ZStack {
                                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(theme.accent.contrastingForeground)
                                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                    .opacity(state.isBuffering ? 0.22 : 1.0)
                                if state.isBuffering {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(theme.accent.contrastingForeground)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel(state.isPlaying ? "Pause" : "Play")

                        Button {
                            skipPulse += 1
                            Task { @MainActor in await appModel.playback.skipNext() }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surfaceTint))
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("Next track")

                        Spacer(minLength: 0)

                        Button {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                appModel.isNowPlayingPresented = true
                            }
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surfaceTint))
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("Expand now playing")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: max(artSize, 118))

            VStack(spacing: 6) {
                GeometryReader { proxy in
                    let total = max(state.durationMs, 1)
                    let fraction = min(max(CGFloat(state.positionMs) / CGFloat(total), 0), 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.hairline).frame(height: 4)
                        Capsule()
                            .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, proxy.size.width * fraction), height: 4)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(height: 6)
                HStack {
                    Text(formatTime(state.positionMs))
                    Spacer()
                    Text(state.durationMs > 0 ? formatTime(state.durationMs) : "--:--")
                }
                .font(.system(.caption2, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 30, tint: theme.accent, animated: true, elevation: 1.1)
        .onTapGesture {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                appModel.isNowPlayingPresented = true
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var startHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Lossless Hi-Fi")
                        .font(.system(.title2, weight: .heavy))
                        .foregroundStyle(theme.primaryText)
                    Text("Lossless FLAC up to 24-bit / 192 kHz, Canvas visuals, live haptics and synced lyrics.")
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 54, height: 54)
                    Image(systemName: "waveform.path")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(theme.accent.contrastingForeground)
                }
            }
            HStack(spacing: 10) {
                Button {
                    if let first = appModel.quickPicks.first {
                        Task { @MainActor in await appModel.playSection(first) }
                    } else {
                        appModel.selectedTab = .search
                    }
                } label: {
                    Label("Start Listening", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(ProminentButtonStyle())

                Button {
                    appModel.selectedTab = .search
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
            }
        }
        .padding(18)
        .cardSurface(cornerRadius: 30, tint: theme.accent, animated: true, elevation: 1.1)
    }

    // MARK: Quick Status Pills

    private var pillsRow: some View {
        let haptics = appModel.playback.hapticsEngine.state.config.enabled
        let addons = appModel.playback.addonsState.raceModeEnabled
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ChoiceChip(
                    title: appModel.playback.addonsState.raceModeEnabled ? "Hi-Res Race" : "Hi-Res Off",
                    systemImage: "waveform.badge.plus",
                    isSelected: addons,
                    tint: theme.accent
                ) {
                    appModel.selectedTab = .settings
                }
                ChoiceChip(
                    title: haptics ? "Haptics On" : "Haptics Off",
                    systemImage: "waveform.path.ecg",
                    isSelected: haptics,
                    tint: theme.accentSecondary
                ) {
                    Task { @MainActor in appModel.playback.hapticsEngine.toggle() }
                    appModel.showToast(haptics ? "Music Haptics off" : "Music Haptics on")
                }
                ChoiceChip(
                    title: appModel.playback.canvasState.isEnabled ? "Canvas On" : "Canvas Off",
                    systemImage: "sparkles.rectangle.stack",
                    isSelected: appModel.playback.canvasState.isEnabled,
                    tint: theme.accent
                ) {
                    canvasPulse += 1
                    appModel.toggleCanvas()
                }
                ChoiceChip(
                    title: appModel.playback.addonsState.sponsorBlockEnabled ? "SponsorBlock" : "SB Off",
                    systemImage: "forward.end.fill",
                    isSelected: appModel.playback.addonsState.sponsorBlockEnabled,
                    tint: theme.palette.tertiary
                ) {
                    appModel.playback.addonsState.sponsorBlockEnabled.toggle()
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Quick Picks

    private var quickPicksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Quick Picks", subtitle: "Fresh mixes picked for you", actionTitle: "Shuffle") {
                guard let random = appModel.quickPicks.randomElement() else { return }
                if !appModel.playback.state.queue.shuffleEnabled {
                    appModel.playback.toggleShuffle()
                }
                Task { @MainActor in await appModel.playSection(random) }
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(appModel.quickPicks) { section in
                        quickPickCard(section)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func quickPickCard(_ section: BrowseSection) -> some View {
        let columns = 2
        let side: CGFloat = layout.metrics.isTablet ? 124 : 108
        return Button {
            Task { @MainActor in await appModel.playSection(section) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(side / 2 - 2), spacing: 3), count: columns), spacing: 3) {
                    ForEach(Array(section.items.prefix(4).enumerated()), id: \.offset) { _, track in
                        ArtworkImage(url: track.artworkUrl, cornerRadius: 2, symbol: "music.note")
                            .frame(width: side / 2 - 2, height: side / 2 - 2)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.7)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(section.items.count) tracks")
                        .font(.system(.caption2, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .frame(width: side + 8, alignment: .leading)
            .padding(10)
            .cardSurface(cornerRadius: 24, tint: theme.accent, intensity: 0.7, elevation: 0.7)
        }
        .pressScaleFeedback(scale: 0.97)
        .accessibilityLabel("\(section.title), \(section.items.count) tracks. Tap to play.")
    }

    // MARK: Moods

    private var moodSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Moods & Genres", subtitle: "Pick a feeling")
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(Array(appModel.moodRadios.enumerated()), id: \.element.id) { index, mood in
                        moodCard(mood, index: index)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func moodCard(_ mood: BrowseSection, index: Int) -> some View {
        let palette = theme.palette.colors
        let c1 = palette[index % palette.count]
        let c2 = palette[(index + 1) % palette.count]
        let c3 = palette[(index + 2) % palette.count]
        return Button {
            Task { @MainActor in await appModel.playSection(mood) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: [c1.opacity(0.92), c2.opacity(0.8), c3.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 78, height: 78)
                    .blur(radius: 8)
                    .offset(x: 92, y: -36)
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: moodSymbol(index))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 0)
                    Text(mood.title)
                        .font(.system(.subheadline, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(mood.items.count) songs")
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                }
                .padding(14)
            }
            .frame(width: 148, height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
            )
            .shadow(color: c1.opacity(0.32), radius: 14, x: 0, y: 8)
        }
        .pressScaleFeedback(scale: 0.97)
        .accessibilityLabel("\(mood.title) radio, \(mood.items.count) songs")
    }

    private func moodSymbol(_ index: Int) -> String {
        let symbols = ["moon.stars.fill", "sun.max.fill", "bolt.fill", "heart.fill", "cloud.rain.fill", "flame.fill", "leaf.fill", "sparkles"]
        return symbols[index % symbols.count]
    }

    // MARK: Recently Played

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recently Played", subtitle: "Jump back in", actionTitle: "Library") {
                appModel.selectedTab = .library
            }
            VStack(spacing: 8) {
                ForEach(Array(appModel.history.prefix(5).enumerated()), id: \.element.id) { index, track in
                    TrackRow(
                        track: track,
                        index: index + 1,
                        isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                        isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                        isFavorite: appModel.isFavorite(trackId: track.id),
                        onPlay: {
                            Task { @MainActor in await appModel.play(track: track, in: appModel.history, source: "Recently Played") }
                        },
                        onFavorite: {
                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                        }
                    )
                }
            }
        }
    }
}

// MARK: - Helpers

func formatTime(_ ms: Int64) -> String {
    let total = max(0, Int(ms / 1000))
    let minutes = total / 60
    let seconds = total % 60
    return String(format: "%d:%02d", minutes, seconds)
}

private func shortQuality(_ badge: String) -> String {
    if badge.contains("192") { return "24-bit/192 Hi-Res" }
    if badge.contains("96") { return "24-bit/96 Hi-Res" }
    if badge.contains("Lossless") { return "CD Lossless" }
    return badge
}

// MARK: - Track Row

struct TrackRow: View {
    let track: PlayableTrack
    var index: Int? = nil
    var isCurrent: Bool = false
    var isPlaying: Bool = false
    var isFavorite: Bool = false
    var trailingText: String? = nil
    var onPlay: () -> Void
    var onFavorite: (() -> Void)? = nil
    var onMore: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 11) {
            Button(action: onPlay) {
                HStack(spacing: 11) {
                    ZStack {
                        ArtworkImage(url: track.artworkUrl, cornerRadius: 12, symbol: "music.note", size: 50)
                        if isCurrent && isPlaying {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.black.opacity(0.4))
                                .frame(width: 50, height: 50)
                            PlayingBarsView(isAnimating: true, color: .white, barCount: 3)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(isCurrent ? theme.accentOnSurface : theme.primaryText)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            if track.isExplicit {
                                Text("E")
                                    .font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(theme.secondaryText)
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 3).fill(theme.surfaceTint))
                            }
                            Text(track.artist)
                                .font(.system(.caption, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                    if let trailingText {
                        Text(trailingText)
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    } else if let duration = track.durationMs, duration > 0 {
                        Text(formatTime(duration))
                            .font(.system(.caption2, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(track.title) by \(track.artist)")

            if let onFavorite {
                Button(action: onFavorite) {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isFavorite ? Color.pink : theme.secondaryText)
                        .symbolEffect(.bounce, value: reduceMotion ? false : isFavorite)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.88)
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
            }

            if let onMore {
                Button(action: onMore) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("More options")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(isCurrent ? theme.accent.opacity(0.14) : theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(isCurrent ? theme.accent.opacity(0.4) : theme.hairlineBorder, lineWidth: 0.7)
                )
        )
    }
}
