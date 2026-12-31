import SwiftUI
import UIKit


struct LyricsView: View {
    var isExpanded: Bool = false
    var onToggleExpand: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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


    private var headerBar: some View {
        let syncType = lyricsState.current?.syncType
        let syncIcon: String = {
            switch syncType {
            case .wordSynced: return "waveform"
            case .lineSynced: return "quote.bubble.fill"
            case .plain: return "text.alignleft"
            case nil: return "quote.bubble.fill"
            }
        }()
        let syncLabel: String = {
            switch syncType {
            case .wordSynced: return "Word-Synced"
            case .lineSynced: return "Line-Synced"
            case .plain: return "Plain Lyrics"
            case nil: return "Synced Lyrics"
            }
        }()
        let isTranslated = lyricsState.translationLanguage != nil

        return HStack(spacing: 6) {
            Label(
                lyricsState.current?.providerName ?? "Synced Lyrics",
                systemImage: syncIcon
            )
            .font(.system(.subheadline, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                    lyricsState.showRomanization.toggle()
                }
            } label: {
                Image(systemName: lyricsState.showRomanization ? "character.book.closed.fill" : "character.book.closed")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(lyricsState.showRomanization ? theme.accent.contrastingForeground : theme.primaryText)
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(lyricsState.showRomanization ? theme.accent : theme.subtleFill)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(lyricsState.showRomanization ? Color.clear : theme.hairlineBorder, lineWidth: 0.7)
                    )
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Circle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Romanized Lyrics")
            .accessibilityValue(lyricsState.showRomanization ? "On" : "Off")
            .accessibilityAddTraits(lyricsState.showRomanization ? .isSelected : [])

            Menu {
                Section(syncLabel) {
                    Button("Original (Off)") {
                        Task { await appModel.translateLyrics(to: nil) }
                    }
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
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "translate")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isTranslated ? theme.accent.contrastingForeground : theme.primaryText)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(isTranslated ? theme.accent : theme.subtleFill)
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(isTranslated ? Color.clear : theme.hairlineBorder, lineWidth: 0.7)
                        )

                    if isTranslated {
                        Circle()
                            .fill(theme.accentSecondary)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(theme.surface, lineWidth: 1.5))
                            .offset(x: -1, y: 1)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel("Translate Lyrics")
            .accessibilityValue(lyricsState.translationLanguage?.uppercased() ?? "Original")

            if let onToggleExpand {
                Button {
                    onToggleExpand()
                } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                .accessibilityLabel(isExpanded ? "Close Lyrics" : "Expand Lyrics")
            }
        }
        .padding(.horizontal, 16)
    }


    private func resolvedLines(for result: LyricsResult) -> [LyricLine] {
        guard theme.uiStyle == .waves, result.syncType != .plain, result.lines.contains(where: { $0.syllables.isEmpty }) else {
            return result.lines
        }
        let estimated = appModel.lyricsService.estimateWordSyllables(for: result.lines)
        return zip(result.lines, estimated).map { original, est in
            original.syllables.isEmpty ? est : original
        }
    }

    private func lyricsList(result: LyricsResult) -> some View {
        let linesToShow = resolvedLines(for: result)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(linesToShow.enumerated()), id: \.element.id) { index, line in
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
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    proxy.scrollTo(nextIndex, anchor: .center)
                }
            }
        }
    }


    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(theme.accentOnSurface)
                .scaleEffect(1.2)
            Text("Fetching synced lyrics…")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private var emptyLyricsView: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(theme.accentOnSurface.opacity(0.78))
            Text("No Synced Lyrics Available")
                .font(.system(.headline, weight: .bold))
                .foregroundStyle(theme.primaryText)
            Text("Search or install a lyrics addon to resolve synced words.")
                .font(.system(.caption))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 180)
    }
}


private struct LineRow: View {
    let line: LyricLine
    let isActive: Bool
    let syncType: LyricsSyncType
    let showRomanization: Bool
    let currentPositionMs: Int64
    let onTap: () -> Void

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                if (syncType == .wordSynced || (theme.uiStyle == .waves && syncType != .plain)) && !line.syllables.isEmpty {
                    wordSyncedLine
                } else {
                    plainLine
                }

                if showRomanization, let romaji = line.romanizedText, !romaji.isEmpty {
                    Text(romaji)
                        .font(.system(.subheadline, weight: .medium))
                        .foregroundStyle(isActive ? theme.accentOnSurface : theme.secondaryText.opacity(0.85))
                }

                if let translated = line.translatedText, !translated.isEmpty {
                    Text(translated)
                        .font(.system(.subheadline, weight: .regular))
                        .foregroundStyle(isActive ? theme.primaryText.opacity(0.86) : theme.secondaryText.opacity(0.75))
                        .italic()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isActive && !reduceMotion ? 1.02 : 1.0, anchor: .leading)
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: isActive)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint("Double-tap to jump to this lyric line")
        .contextMenu {
            Button {
                UIPasteboard.general.string = line.text
                appModel.showToast("Lyric line copied")
            } label: {
                Label("Copy Line", systemImage: "doc.on.doc")
            }
        }
    }

    private var plainLine: some View {
        Text(line.text)
            .font(.system(isActive ? .title2 : .title3, weight: isActive ? .bold : .semibold))
            .foregroundStyle(isActive ? theme.primaryText : theme.secondaryText.opacity(0.72))
            .shadow(color: (isActive && theme.isDark && !reduceMotion) ? theme.accent.opacity(0.55) : .clear, radius: 10)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var wordSyncedLine: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive || reduceMotion)) { _ in
            FlowLayout(spacing: 4) {
                ForEach(Array(line.syllables.enumerated()), id: \.offset) { _, syllable in
                    let isWordActive = currentPositionMs >= syllable.startMs && currentPositionMs <= syllable.endMs
                    let isWordPast = currentPositionMs > syllable.endMs

                    Text(syllable.text)
                        .font(.system(isActive ? .title2 : .title3, weight: (isActive || isWordActive) ? .bold : .semibold))
                        .foregroundStyle(
                            isWordActive
                                ? theme.primaryText
                                : (isWordPast ? theme.primaryText.opacity(0.84) : theme.secondaryText.opacity(0.58))
                        )
                        .shadow(color: (isWordActive && theme.isDark && !reduceMotion) ? theme.accent.opacity(0.75) : .clear, radius: 8)
                }
            }
        }
    }
}
