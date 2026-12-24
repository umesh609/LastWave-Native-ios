import SwiftUI

// MARK: - Synced Lyrics View

/// Glowing millisecond-synced lyrics with word-level karaoke, romanization, translation, and line seeking.
struct LyricsView: View {
    var isExpanded: Bool = false
    var onToggleExpand: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var selectedLineForCard: LyricLine?

    private var lyricsState: LyricsState {
        appModel.playback.lyricsState
    }

    private var currentPositionMs: Int64 {
        appModel.playback.state.positionMs
    }

    var body: some View {
        VStack(spacing: 12) {
            headerBar

            if lyricsState.isLoading {
                loadingView
            } else if let result = lyricsState.current, !result.lines.isEmpty {
                lyricsList(result: result)
            } else {
                emptyLyricsView
            }
        }
        .padding(.vertical, 12)
    }

    // MARK: Header Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            Label(
                lyricsState.current?.providerName ?? "Synced Lyrics",
                systemImage: "quote.bubble.fill"
            )
            .font(.system(.footnote, design: .rounded, weight: .bold))
            .foregroundStyle(theme.primaryText)

            if let syncType = lyricsState.current?.syncType {
                StatusBadge(
                    text: syncType == .wordSynced ? "Word-Synced" : (syncType == .lineSynced ? "Line-Synced" : "Plain"),
                    symbol: syncType == .wordSynced ? "sparkles" : "lines.measurement.horizontal",
                    tint: theme.accent
                )
            }

            Spacer()

            // Romanization Toggle
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                    lyricsState.showRomanization.toggle()
                }
            } label: {
                Text("Romaji")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: lyricsState.showRomanization ? theme.accent : nil, prominent: lyricsState.showRomanization))

            // Translation Menu
            Menu {
                Button("Original (Off)") {
                    Task { await appModel.translateLyrics(to: nil) }
                }
                Divider()
                Button("English (en)") { Task { await appModel.translateLyrics(to: "en") } }
                Button("Spanish (es)") { Task { await appModel.translateLyrics(to: "es") } }
                Button("Hindi (hi)") { Task { await appModel.translateLyrics(to: "hi") } }
                Button("Japanese (ja)") { Task { await appModel.translateLyrics(to: "ja") } }
                Button("Korean (ko)") { Task { await appModel.translateLyrics(to: "ko") } }
                Button("Chinese (zh)") { Task { await appModel.translateLyrics(to: "zh-CN") } }
                Button("Tamil (ta)") { Task { await appModel.translateLyrics(to: "ta") } }
                Button("Telugu (te)") { Task { await appModel.translateLyrics(to: "te") } }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "translate")
                        .font(.system(size: 11, weight: .bold))
                    Text(lyricsState.translationLanguage?.uppercased() ?? "Translate")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: lyricsState.translationLanguage != nil ? theme.accent : nil, prominent: lyricsState.translationLanguage != nil))

            if let onToggleExpand {
                Button {
                    onToggleExpand()
                } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 32, tint: theme.accent))
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Lyrics Scroll List

    private func lyricsList(result: LyricsResult) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(result.lines.enumerated()), id: \.element.id) { index, line in
                        let isActive = lyricsState.activeLineIndex == index

                        LineRow(
                            line: line,
                            isActive: isActive,
                            syncType: result.syncType,
                            showRomanization: lyricsState.showRomanization,
                            currentPositionMs: currentPositionMs,
                            onTap: {
                                Task { @MainActor in
                                    await appModel.playback.seek(toMs: line.startMs)
                                }
                            }
                        )
                        .id(index)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollIndicators(.hidden)
            .onChange(of: lyricsState.activeLineIndex) { _, nextIndex in
                guard let nextIndex else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                    proxy.scrollTo(nextIndex, anchor: .center)
                }
            }
        }
    }

    // MARK: Empty & Loading States

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(theme.accent)
                .scaleEffect(1.2)
            Text("Fetching synced lyrics…")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private var emptyLyricsView: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(theme.accent.opacity(0.7))
            Text("No Synced Lyrics Available")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(theme.primaryText)
            Text("Search or install a lyrics addon to resolve synced words.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 180)
    }
}

// MARK: - Line Row

private struct LineRow: View {
    let line: LyricLine
    let isActive: Bool
    let syncType: LyricsSyncType
    let showRomanization: Bool
    let currentPositionMs: Int64
    let onTap: () -> Void

    @Environment(ThemeController.self) private var theme

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                // Main Lyric Line / Word Karaoke
                if syncType == .wordSynced && !line.syllables.isEmpty {
                    wordSyncedLine
                } else {
                    plainLine
                }

                // Romanized Text Row
                if showRomanization, let romaji = line.romanizedText, !romaji.isEmpty {
                    Text(romaji)
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(isActive ? theme.accent.opacity(0.9) : theme.secondaryText.opacity(0.8))
                }

                // Translated Text Row
                if let translated = line.translatedText, !translated.isEmpty {
                    Text(translated)
                        .font(.system(.subheadline, design: .rounded, weight: .regular))
                        .foregroundStyle(isActive ? Color.white.opacity(0.85) : theme.secondaryText.opacity(0.7))
                        .italic()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isActive ? 1.03 : 1.0)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: isActive)
    }

    private var plainLine: some View {
        Text(line.text)
            .font(.system(isActive ? .title2 : .title3, design: .rounded, weight: isActive ? .bold : .semibold))
            .foregroundStyle(isActive ? Color.white : theme.secondaryText.opacity(0.65))
            .shadow(color: isActive ? theme.accent.opacity(0.75) : .clear, radius: 12)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var wordSyncedLine: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive)) { _ in
            FlowLayout(spacing: 4) {
                ForEach(Array(line.syllables.enumerated()), id: \.offset) { _, syllable in
                    let isWordActive = currentPositionMs >= syllable.startMs && currentPositionMs <= syllable.endMs
                    let isWordPast = currentPositionMs > syllable.endMs

                    Text(syllable.text)
                        .font(.system(isActive ? .title2 : .title3, design: .rounded, weight: (isActive || isWordActive) ? .bold : .semibold))
                        .foregroundStyle(
                            isWordActive ? Color.white : (isWordPast ? Color.white.opacity(0.85) : theme.secondaryText.opacity(0.5))
                        )
                        .shadow(color: isWordActive ? theme.accent.opacity(0.9) : .clear, radius: 8)
                }
            }
        }
    }
}
