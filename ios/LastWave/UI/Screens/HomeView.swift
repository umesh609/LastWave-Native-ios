import SwiftUI


enum HomeCategoryFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case music = "Music"
    case podcasts = "Podcasts"
    case workout = "Workout"
    case relax = "Relax"

    var id: String { rawValue }
}

struct QuickAccessTileItem: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let kind: QuickKind

    enum QuickKind: Sendable {
        case likedSongs
        case likedYT
        case discover
        case downloads
        case recent
    }
}

@MainActor
enum HomeFeedLogic {
    static func filteredPicks(_ base: [BrowseSection], filter: HomeCategoryFilter) -> [BrowseSection] {
        switch filter {
        case .all, .music:
            return base
        case .podcasts:
            return base.filter {
                $0.title.localizedCaseInsensitiveContains("podcast")
                    || $0.title.localizedCaseInsensitiveContains("talk")
                    || $0.title.localizedCaseInsensitiveContains("episode")
            }
        case .workout:
            let hits = base.filter {
                $0.title.localizedCaseInsensitiveContains("workout")
                    || $0.title.localizedCaseInsensitiveContains("energy")
                    || $0.title.localizedCaseInsensitiveContains("gym")
                    || $0.title.localizedCaseInsensitiveContains("party")
                    || $0.title.localizedCaseInsensitiveContains("upbeat")
            }
            return hits.isEmpty ? base : hits
        case .relax:
            let hits = base.filter {
                $0.title.localizedCaseInsensitiveContains("relax")
                    || $0.title.localizedCaseInsensitiveContains("chill")
                    || $0.title.localizedCaseInsensitiveContains("focus")
                    || $0.title.localizedCaseInsensitiveContains("sleep")
                    || $0.title.localizedCaseInsensitiveContains("acoustic")
            }
            return hits.isEmpty ? base : hits
        }
    }

    static func filteredMoods(_ base: [BrowseSection], filter: HomeCategoryFilter) -> [BrowseSection] {
        switch filter {
        case .workout:
            let hits = base.filter {
                $0.title.localizedCaseInsensitiveContains("workout")
                    || $0.title.localizedCaseInsensitiveContains("energy")
                    || $0.title.localizedCaseInsensitiveContains("party")
                    || $0.title.localizedCaseInsensitiveContains("dance")
            }
            return hits.isEmpty ? base : hits
        case .relax:
            let hits = base.filter {
                $0.title.localizedCaseInsensitiveContains("relax")
                    || $0.title.localizedCaseInsensitiveContains("chill")
                    || $0.title.localizedCaseInsensitiveContains("focus")
                    || $0.title.localizedCaseInsensitiveContains("sleep")
            }
            return hits.isEmpty ? base : hits
        default:
            return base
        }
    }

    static func quickAccessItems(theme: ThemeController, appModel: LastWaveAppModel) -> [QuickAccessTileItem] {
        var list: [QuickAccessTileItem] = [
            QuickAccessTileItem(
                id: "liked-songs",
                title: "Liked Songs",
                subtitle: appModel.favorites.isEmpty ? "Your collection" : "Your collection · \(appModel.favorites.count)",
                symbol: "heart.fill",
                tint: theme.accent,
                kind: .likedSongs
            ),
            QuickAccessTileItem(
                id: "liked-yt",
                title: "Liked on YT",
                subtitle: appModel.playback.authState.youtubeAccount == nil ? "Sync YouTube" : "Your collection",
                symbol: "hand.thumbsup.fill",
                tint: theme.accent.mixed(with: theme.accentSecondary, fraction: 0.45),
                kind: .likedYT
            ),
            QuickAccessTileItem(
                id: "discover",
                title: "Discover",
                subtitle: "Made for you",
                symbol: "safari.fill",
                tint: theme.palette.tertiary.mixed(with: theme.accentSecondary, fraction: 0.35),
                kind: .discover
            )
        ]
        if !appModel.downloads.isEmpty {
            list.append(
                QuickAccessTileItem(
                    id: "downloads",
                    title: "Downloads",
                    subtitle: "Offline · \(appModel.downloads.count)",
                    symbol: "arrow.down.circle.fill",
                    tint: theme.accentSecondary,
                    kind: .downloads
                )
            )
        }
        if !appModel.history.isEmpty {
            list.append(
                QuickAccessTileItem(
                    id: "recent",
                    title: "Recently Played",
                    subtitle: "Jump back in",
                    symbol: "clock.arrow.circlepath",
                    tint: theme.palette.colors.last ?? theme.accent,
                    kind: .recent
                )
            )
        }
        return list
    }

    static func startInfiniteRadio(appModel: LastWaveAppModel) async {
        var pool: [PlayableTrack] = []
        if let current = appModel.playback.state.currentTrack { pool.append(current) }
        for section in appModel.quickPicks { pool.append(contentsOf: section.items) }
        if pool.isEmpty {
            pool.append(contentsOf: appModel.favorites)
            pool.append(contentsOf: appModel.history)
        }
        var seen = Set<String>()
        var unique: [PlayableTrack] = []
        for track in pool where seen.insert(track.id).inserted {
            unique.append(track)
        }
        guard !unique.isEmpty else {
            appModel.selectedTab = .search
            appModel.showToast("Search for a song to start Infinite Radio")
            return
        }
        await appModel.play(tracks: unique.shuffled(), startIndex: 0, source: "Infinite Radio")
    }

    static func handleQuickAccess(_ kind: QuickAccessTileItem.QuickKind, appModel: LastWaveAppModel) async {
        switch kind {
        case .likedSongs:
            if appModel.favorites.isEmpty {
                appModel.selectedTab = .library
                appModel.showToast("Tap the heart on songs to build Liked Songs")
            } else {
                await appModel.playFavorites(startIndex: 0)
            }
        case .likedYT:
            if let playlist = appModel.syncedPlaylists.first(where: { $0.provider == .youtubeMusic && !$0.tracks.isEmpty }) ?? appModel.syncedPlaylists.first(where: { !$0.tracks.isEmpty }) {
                await appModel.playPlaylist(playlist, startIndex: 0)
            } else if let pick = appModel.quickPicks.first {
                await appModel.playSection(pick)
            } else {
                appModel.selectedTab = .settings
                appModel.showToast("Sign in to YouTube Music to sync likes")
            }
        case .discover:
            let pool = (appModel.quickPicks + appModel.moodRadios).flatMap(\.items)
            if let first = pool.first {
                let shuffled = pool.shuffled()
                await appModel.play(track: shuffled.first ?? first, in: shuffled, source: "Discover")
            } else {
                appModel.selectedTab = .search
            }
        case .downloads:
            if let first = appModel.downloads.first {
                await appModel.play(track: first, in: appModel.downloads, source: "Downloads")
            }
        case .recent:
            if let first = appModel.history.first {
                await appModel.play(track: first, in: appModel.history, source: "Recently Played")
            }
        }
    }

    static var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }

    static var formattedDateLine: String {
        Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased()
    }

    static func moodSymbol(_ index: Int) -> String {
        let symbols = ["music.note", "guitars.fill", "headphones", "waveform", "figure.run", "moon.stars.fill"]
        return symbols[index % symbols.count]
    }
}

struct LastWaveHomeHeader: View {
    var usesGlass: Bool = false

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                waveformMark
                Text("LastWave")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.primaryText)
            }

            Spacer(minLength: 8)

            headerButtons
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var headerButtons: some View {
        if usesGlass {
            RealGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    searchButton
                    accountButton
                }
            }
        } else {
            HStack(spacing: 10) {
                searchButton
                accountButton
            }
        }
    }

    private var searchButton: some View {
        Button {
            appModel.selectedTab = .search
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .frame(width: 40, height: 40)
                .modifier(HomeCircleChromeModifier(usesGlass: usesGlass, tint: nil))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .pressScaleFeedback(scale: 0.92)
        .accessibilityLabel("Search")
    }

    private var accountButton: some View {
        Button {
            appModel.selectedTab = .settings
        } label: {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(theme.accentOnSurface)
                .frame(width: 40, height: 40)
                .modifier(HomeCircleChromeModifier(usesGlass: usesGlass, tint: theme.accent))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .pressScaleFeedback(scale: 0.92)
        .accessibilityLabel("Account and Settings")
        .contextMenu {
            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    theme.cyclePalette()
                }
                appModel.showToast("Theme · \(theme.palette.name)")
            } label: {
                Label("Cycle Theme Palette", systemImage: "paintpalette")
            }
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    theme.autoAlbumArtColor.toggle()
                }
            } label: {
                Label(theme.autoAlbumArtColor ? "Disable Album Art Color" : "Match Album Art Color", systemImage: "paintpalette.fill")
            }
        }
    }

    private var waveformMark: some View {
        let heights: [CGFloat] = [10, 18, 13, 21]
        return HStack(spacing: 2.5) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, h in
                Capsule(style: .continuous)
                    .fill(theme.primaryText)
                    .frame(width: 3.5, height: h)
            }
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }
}

private struct HomeCircleChromeModifier: ViewModifier {
    let usesGlass: Bool
    let tint: Color?
    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        if usesGlass {
            content.realLiquidGlass(in: Circle(), tint: tint, tintOpacity: tint == nil ? 0.0 : 0.16, interactive: true, fallbackColor: theme.surface)
        } else {
            content
                .background(Circle().fill(theme.subtleFill))
                .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.5))
        }
    }
}

struct HomeFilterPillsRow: View {
    @Binding var selection: HomeCategoryFilter
    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(HomeCategoryFilter.allCases) { item in
                    let isSelected = selection == item
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            selection = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.system(.subheadline, weight: isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? theme.accent.contrastingForeground : theme.primaryText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? theme.accent : theme.subtleFill)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(isSelected ? Color.clear : theme.hairlineBorder, lineWidth: 0.6)
                            )
                            .frame(minHeight: 44)
                            .contentShape(Capsule(style: .continuous))
                    }
                    .pressScaleFeedback(scale: 0.95)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }
}

struct HomeEditorialGreeting: View {
    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(HomeFeedLogic.greeting)
                .font(.system(size: 31, weight: .bold))
                .foregroundStyle(theme.primaryText)
            Text(HomeFeedLogic.formattedDateLine)
                .font(.system(size: 11, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(theme.secondaryText)
        }
    }
}

struct HomeInfiniteRadioCard: View {
    @Binding var playPulse: Int

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let seedTrack = appModel.playback.state.currentTrack
            ?? appModel.quickPicks.first?.items.first
            ?? appModel.favorites.first
            ?? appModel.history.first

        ZStack(alignment: .trailing) {
            heroGradient

            if let artwork = seedTrack?.artworkUrl {
                ArtworkImage(url: artwork, cornerRadius: 0, symbol: "waveform", size: 190)
                    .frame(width: 190, height: 190)
                    .blur(radius: 6)
                    .opacity(theme.isDark ? 0.24 : 0.16)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white.opacity(0.6), location: 0.55),
                                .init(color: .white, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "infinity")
                            .font(.system(size: 10, weight: .heavy))
                        Text("MADE FOR YOU")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(0.8)
                    }
                    .foregroundStyle(theme.accentOnSurface)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(theme.accent.opacity(theme.isDark ? 0.22 : 0.16)))

                    Spacer(minLength: 4)

                    if let active = appModel.playback.state.currentTrack {
                        Button {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                appModel.isNowPlayingPresented = true
                            }
                        } label: {
                            HStack(spacing: 5) {
                                PlayingBarsView(isAnimating: appModel.playback.state.isPlaying, color: theme.accentOnSurface, barCount: 3)
                                Text(active.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(theme.surface.opacity(0.82)))
                            .frame(maxWidth: 150)
                        }
                        .pressScaleFeedback(scale: 0.95)
                        .accessibilityLabel("Open Now Playing: \(active.title)")
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Infinite Radio")
                        .font(.system(.title2, weight: .heavy))
                        .foregroundStyle(theme.primaryText)
                    Text("An endless station shaped by your listening")
                        .font(.system(.subheadline, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    playPulse += 1
                    Task { @MainActor in await HomeFeedLogic.startInfiniteRadio(appModel: appModel) }
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.accent.contrastingForeground)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 11)
                        .background(Capsule(style: .continuous).fill(theme.accent))
                        .frame(minHeight: 44)
                        .contentShape(Capsule(style: .continuous))
                }
                .pressScaleFeedback(scale: 0.94)
                .accessibilityLabel("Play Infinite Radio")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(theme.accent.opacity(theme.isDark ? 0.24 : 0.18), lineWidth: 0.8)
        )
    }

    private var heroGradient: LinearGradient {
        if theme.isDark {
            let top = theme.accent.mixed(with: theme.surface, fraction: 0.44)
            let mid = theme.accentSecondary.mixed(with: theme.surface, fraction: 0.62)
            return LinearGradient(colors: [top, mid, theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            let top = theme.accent.mixed(with: .white, fraction: 0.68)
            let mid = theme.accentSecondary.mixed(with: .white, fraction: 0.80)
            return LinearGradient(colors: [top, mid, theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct HomeQuickAccessSection: View {
    @Binding var playPulse: Int
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        let items = HomeFeedLogic.quickAccessItems(theme: theme, appModel: appModel)
        VStack(alignment: .leading, spacing: 12) {
            Text("Quick access")
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(theme.primaryText)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        tileView(item)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func tileView(_ item: QuickAccessTileItem) -> some View {
        let side: CGFloat = layout.metrics.isTablet ? 162 : 144
        let topColor = item.tint.mixed(with: .white, fraction: 0.22)
        let bottomColor = item.tint.mixed(with: .black, fraction: 0.34)
        return Button {
            playPulse += 1
            Task { @MainActor in await HomeFeedLogic.handleQuickAccess(item.kind, appModel: appModel) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [topColor, item.tint, bottomColor], startPoint: .topLeading, endPoint: .bottomTrailing)

                VStack {
                    Spacer(minLength: 10)
                    Image(systemName: item.symbol)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.20), radius: 8, y: 4)
                    Spacer(minLength: 38)
                }
                .frame(maxWidth: .infinity)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.45),
                        .init(color: .black.opacity(0.45), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.system(.caption2, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                }
                .padding(12)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.7)
            )
        }
        .pressScaleFeedback(scale: 0.95)
        .accessibilityLabel("\(item.title), \(item.subtitle)")
    }
}

struct HomeMoodQuickChipsRow: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        let fallbackChips = ["Rock", "Indie", "Pop", "Electronic", "Lo-fi"]
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !appModel.moodRadios.isEmpty {
                    ForEach(Array(appModel.moodRadios.prefix(8).enumerated()), id: \.element.id) { idx, mood in
                        chipButton(title: mood.title, index: idx) {
                            Task { @MainActor in await appModel.playSection(mood) }
                        }
                    }
                } else {
                    ForEach(Array(fallbackChips.enumerated()), id: \.offset) { idx, chip in
                        chipButton(title: chip, index: idx) {
                            Task { @MainActor in
                                appModel.selectedTab = .search
                                await appModel.search(suggestion: chip)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func chipButton(title: String, index: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: HomeFeedLogic.moodSymbol(index))
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(.caption, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.primaryText)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Capsule(style: .continuous).fill(theme.subtleFill))
            .overlay(Capsule(style: .continuous).strokeBorder(theme.hairlineBorder, lineWidth: 0.5))
            .frame(minHeight: 44)
            .contentShape(Capsule(style: .continuous))
        }
        .pressScaleFeedback(scale: 0.95)
    }
}
struct HomeView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedFilter: HomeCategoryFilter = .all
    @State private var playPulse = 0

    var body: some View {
        let metrics = layout.metrics
        let picks = HomeFeedLogic.filteredPicks(appModel.quickPicks, filter: selectedFilter)
        let moods = HomeFeedLogic.filteredMoods(appModel.moodRadios, filter: selectedFilter)

        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                LastWaveHomeHeader(usesGlass: false)
                HomeFilterPillsRow(selection: $selectedFilter)
                HomeEditorialGreeting()
                HomeInfiniteRadioCard(playPulse: $playPulse)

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
                            LoadingShimmerCard(height: 146)
                            LoadingShimmerCard(height: 146)
                        }
                    }
                }

                HomeQuickAccessSection(playPulse: $playPulse)
                HomeMoodQuickChipsRow()
                discoverSection(picks: picks)

                if !moods.isEmpty && selectedFilter != .podcasts {
                    moodStationsSection(moods: moods)
                }

                if !appModel.history.isEmpty && (selectedFilter == .all || selectedFilter == .music) {
                    recentSection
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 20)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge(.bottom)
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "home-initial") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await appModel.refreshArtworkColors(for: appModel.playback.state.currentTrack, fallback: theme.meshColors(alpha: 0.9))
        }
        .onChange(of: appModel.playback.state.currentTrack?.id) { _, _ in
            Task { @MainActor in
                await appModel.refreshArtworkColors(for: appModel.playback.state.currentTrack, fallback: theme.meshColors(alpha: 0.9))
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
    }

    private func discoverSection(picks: [BrowseSection]) -> some View {
        let handpickedTracks = Array(picks.flatMap(\.items).prefix(8))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedFilter == .podcasts ? "Podcasts" : "Discover")
                        .font(.system(.title3, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text(selectedFilter == .podcasts ? "Spoken shows & audio episodes" : "Handpicked tracks matched to your taste")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 8)
                Button {
                    if selectedFilter == .podcasts {
                        appModel.selectedTab = .search
                        Task { @MainActor in await appModel.search(suggestion: "Podcasts") }
                    } else if let random = picks.randomElement() {
                        Task { @MainActor in await appModel.playSection(random) }
                    } else {
                        appModel.selectedTab = .search
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.subtleFill))
                        .overlay(Circle().strokeBorder(theme.hairlineBorder, lineWidth: 0.5))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.92)
                .accessibilityLabel("Explore Discover")
            }

            if selectedFilter == .podcasts && picks.isEmpty {
                EmptyStateCard(
                    symbol: "mic.fill",
                    title: "Browse Podcasts",
                    message: "Search shows, tech talks, and long-form episodes on YouTube Music.",
                    actionTitle: "Search Podcasts"
                ) {
                    appModel.selectedTab = .search
                    Task { @MainActor in await appModel.search(suggestion: "Podcasts") }
                }
            } else if !picks.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(picks) { section in
                            discoverMixCard(section)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                if !handpickedTracks.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(handpickedTracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: index + 1,
                                isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                isFavorite: appModel.isFavorite(trackId: track.id),
                                onPlay: {
                                    Task { @MainActor in await appModel.play(track: track, in: handpickedTracks, source: "Discover") }
                                },
                                onFavorite: {
                                    Task { @MainActor in await appModel.toggleFavorite(for: track) }
                                }
                            )
                            if index < handpickedTracks.count - 1 {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                }
            } else if !appModel.isHomeLoading && appModel.homeError == nil {
                EmptyStateCard(
                    symbol: "music.note.list",
                    title: "Nothing here yet",
                    message: "Search for a song or connect an account to shape your Discover mixes.",
                    actionTitle: "Search"
                ) {
                    appModel.selectedTab = .search
                }
            }
        }
    }

    private func discoverMixCard(_ section: BrowseSection) -> some View {
        let side: CGFloat = layout.metrics.isTablet ? 136 : 118
        return Button {
            Task { @MainActor in await appModel.playSection(section) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkImage(
                        url: section.items.first?.artworkUrl,
                        cornerRadius: 16,
                        symbol: "music.note.list",
                        size: side
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                    )

                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.black.opacity(0.62)))
                        .padding(8)
                }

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
        .pressScaleFeedback(scale: 0.96)
        .accessibilityLabel("\(section.title), \(section.items.count) tracks")
    }

    private func moodStationsSection(moods: [BrowseSection]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Moods & Genres", subtitle: "Stations tuned for the moment")
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(Array(moods.enumerated()), id: \.element.id) { index, mood in
                        moodCard(mood, index: index)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func moodCard(_ mood: BrowseSection, index: Int) -> some View {
        let swatches: [Color] = [
            Color(hex: 0x2F4858), Color(hex: 0x4A3F55), Color(hex: 0x2E5339),
            Color(hex: 0x6B4423), Color(hex: 0x5C3141), Color(hex: 0x354F52)
        ]
        let bg = swatches[index % swatches.count]
        return Button {
            Task { @MainActor in await appModel.playSection(mood) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: HomeFeedLogic.moodSymbol(index))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.84))
                Spacer(minLength: 0)
                Text(mood.title)
                    .font(.system(.headline, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(mood.items.count) songs")
                    .font(.system(.caption))
                    .foregroundStyle(.white.opacity(0.74))
            }
            .padding(14)
            .frame(width: 150, height: 112, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(bg))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityLabel("\(mood.title) station, \(mood.items.count) songs")
    }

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
                        Divider().padding(.leading, 62)
                    }
                }
            }
        }
    }
}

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
