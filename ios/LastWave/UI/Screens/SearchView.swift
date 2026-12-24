import SwiftUI

// MARK: - Search

struct SearchView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel

    private let suggestions = [
        "Lo-fi beats", "K-Pop", "Bollywood", "Jazz", "Phonk",
        "Synthwave", "Classical", "R&B", "Afrobeats", "Piano focus"
    ]

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header
                searchField
                if !appModel.hasSearched {
                    discoverContent
                } else {
                    resultsContent
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, metrics.miniPlayerHeight + 124)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Search")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.primaryText)
            Text("Songs, artists and albums from YouTube Music")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .padding(.top, 4)
    }

    private var searchField: some View {
        GlassSearchField(
            placeholder: "What do you want to listen to?",
            text: Binding(
                get: { appModel.searchQuery },
                set: { appModel.searchQuery = $0 }
            ),
            onSubmit: {
                Task { @MainActor in await appModel.submitSearch() }
            }
        )
    }

    // MARK: Discover (pre-search)

    private var discoverContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Explore", subtitle: "Tap a mood to search instantly")
            FlowLayout(spacing: 9) {
                ForEach(suggestions, id: \.self) { suggestion in
                    GlassChip(
                        title: suggestion,
                        systemImage: suggestionSymbol(suggestion),
                        isSelected: appModel.searchQuery == suggestion,
                        tint: theme.accent
                    ) {
                        Task { @MainActor in await appModel.search(suggestion: suggestion) }
                    }
                }
            }

            LiquidGlassCard(cornerRadius: 26, padding: 18, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkle.magnifyingglass")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.accent)
                        Text("Lossless Search")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                    }
                    Text("Every search resolves through YouTube Music, then streams the best available quality — from 320 kbps AAC up to 24-bit / 192 kHz FLAC when addons are enabled.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        StatusBadge(text: appModel.playback.preferredQuality.displayName, symbol: "waveform.badge.plus", tint: theme.accent)
                    }
                }
            }
        }
    }

    private func suggestionSymbol(_ text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("lo-fi") || lower.contains("piano") { return "moon.stars.fill" }
        if lower.contains("phonk") || lower.contains("synth") { return "bolt.fill" }
        if lower.contains("jazz") || lower.contains("r&b") { return "wineglass.fill" }
        if lower.contains("classical") { return "pianokeys" }
        if lower.contains("k-pop") { return "sparkles" }
        return "music.note"
    }

    // MARK: Results

    @ViewBuilder
    private var resultsContent: some View {
        if appModel.isSearching {
            VStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in
                    LoadingShimmerCard(height: 66)
                }
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    ProgressView().tint(theme.accent)
                    Text("Searching YouTube Music…")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.top, -26)
            }
            .padding(.top, 22)
        } else if let error = appModel.searchError, appModel.searchResults.isEmpty {
            ErrorBanner(message: error, retryTitle: "Try Again") {
                Task { @MainActor in await appModel.submitSearch() }
            }
        } else if appModel.searchResults.isEmpty {
            EmptyStateCard(
                symbol: "magnifyingglass",
                title: "No results",
                message: "Try a different spelling, an artist name, or one of the suggestions.",
                actionTitle: "Clear Search"
            ) {
                appModel.searchQuery = ""
                appModel.hasSearched = false
                appModel.searchResults = []
                appModel.searchError = nil
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Top Results")
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("\(appModel.searchResults.count) songs for “\(appModel.searchQuery)”")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { @MainActor in
                            let results = appModel.searchResults
                            guard !results.isEmpty else { return }
                            if !appModel.playback.state.queue.shuffleEnabled {
                                appModel.playback.toggleShuffle()
                            }
                            let start = Int.random(in: 0..<results.count)
                            await appModel.playback.play(tracks: results, startIndex: start, sourceLabel: "Search · \(appModel.searchQuery)")
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accentSecondary))
                }

                Button {
                    Task { @MainActor in
                        let results = appModel.searchResults
                        guard !results.isEmpty else { return }
                        await appModel.playback.play(tracks: results, startIndex: 0, sourceLabel: "Search · \(appModel.searchQuery)")
                    }
                } label: {
                    Label("Play All", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(ProminentGlassButtonStyle())

                LazyVStack(spacing: 8) {
                    ForEach(Array(appModel.searchResults.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: appModel.isFavorite(trackId: track.id),
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: appModel.searchResults, source: "Search · \(appModel.searchQuery)")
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
                    }
                }
            }
        }
    }
}
