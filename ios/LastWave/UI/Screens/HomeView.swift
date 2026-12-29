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
                        symbol: "music.note.list",
                        title: "Nothing here yet",
                        message: "Search for a song or connect YouTube Music to load mixes and recent listening.",
                        actionTitle: "Search"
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
        .softScrollEdge()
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
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(greeting)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Text("LastWave")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(theme.primaryText)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    theme.cyclePalette()
                }
                appModel.showToast("Theme · \(theme.palette.name)")
            } label: {
                Image(systemName: "paintpalette")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(theme.subtleFill))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Cycle color palette, current \(theme.palette.name)")

            Button {
                appModel.selectedTab = .settings
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(theme.subtleFill))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.92)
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
        default: return "Listening late"
        }
    }

    // MARK: Hero

    @ViewBuilder
    private var heroCard: some View {
        if let track = appModel.playback.state.currentTrack {
            nowPlayingHero(track)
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
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(theme.accent))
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
                            .fill(theme.accent)
                            .frame(width: max(3, proxy.size.width * fraction), height: 3)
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
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                )
        )
        .onTapGesture {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                appModel.isNowPlayingPresented = true
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Quick Status Pills

    private var pillsRow: some View {
        let haptics = appModel.playback.hapticsEngine.state.config.enabled
        let lossless = appModel.playback.addonsState.raceModeEnabled
        let canvas = appModel.playback.canvasState.isEnabled
        let skipIntros = appModel.playback.addonsState.sponsorBlockEnabled
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ChoiceChip(
                    title: "Lossless",
                    systemImage: "waveform",
                    isSelected: lossless,
                    tint: theme.accent
                ) {
                    appModel.selectedTab = .settings
                }
                ChoiceChip(
                    title: "Haptics",
                    systemImage: "iphone.radiowaves.left.and.right",
                    isSelected: haptics,
                    tint: theme.accent
                ) {
                    Task { @MainActor in appModel.playback.hapticsEngine.toggle() }
                    appModel.showToast(haptics ? "Music Haptics off" : "Music Haptics on")
                }
                ChoiceChip(
                    title: "Canvas",
                    systemImage: "play.rectangle.on.rectangle",
                    isSelected: canvas,
                    tint: theme.accent
                ) {
                    canvasPulse += 1
                    appModel.toggleCanvas()
                }
                ChoiceChip(
                    title: "Skip intros",
                    systemImage: "forward.end",
                    isSelected: skipIntros,
                    tint: theme.accent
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
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(section.items.count) tracks")
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .frame(width: side, alignment: .leading)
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
        let swatches: [Color] = [
            Color(hex: 0x2F4858),
            Color(hex: 0x4A3F55),
            Color(hex: 0x2E5339),
            Color(hex: 0x6B4423),
            Color(hex: 0x5C3141),
            Color(hex: 0x354F52)
        ]
        let bg = swatches[index % swatches.count]
        return Button {
            Task { @MainActor in await appModel.playSection(mood) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: moodSymbol(index))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 0)
                Text(mood.title)
                    .font(.system(.headline, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(mood.items.count) songs")
                    .font(.system(.caption))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(14)
            .frame(width: 148, height: 112, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(bg)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .pressScaleFeedback(scale: 0.97)
        .accessibilityLabel("\(mood.title) radio, \(mood.items.count) songs")
    }

    private func moodSymbol(_ index: Int) -> String {
        let symbols = ["moon.stars", "headphones", "figure.run", "sun.max", "music.note", "bed.double"]
        return symbols[index % symbols.count]
    }

    // MARK: Recently Played

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recently Played", subtitle: "Jump back in", actionTitle: "Library") {
                appModel.selectedTab = .library
            }
            let recent = Array(appModel.history.prefix(5))
            VStack(spacing: 0) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, track in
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
                    if index < recent.count - 1 {
                        Divider()
                            .padding(.leading, 62)
                    }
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
                        ArtworkImage(url: track.artworkUrl, cornerRadius: 8, symbol: "music.note", size: 48)
                        if isCurrent && isPlaying {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.black.opacity(0.42))
                                .frame(width: 48, height: 48)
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
        .padding(.horizontal, isCurrent ? 8 : 2)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCurrent ? theme.subtleFill : Color.clear)
        )
    }
}
