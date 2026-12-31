import SwiftUI

struct ExplicitBadge: View {
    var inverted: Bool = false

    @Environment(ThemeController.self) private var theme

    var body: some View {
        Text("E")
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(inverted ? Color.black : theme.surface)
            .frame(width: 15, height: 15)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(inverted ? Color.white.opacity(0.88) : theme.secondaryText.opacity(0.85))
            )
            .accessibilityLabel("Explicit")
    }
}

struct QuickDialSection: View {
    @Binding var playPulse: Int
    var horizontalInset: CGFloat = 0

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var currentPage = 0
    @State private var containerWidth: CGFloat = 350

    private var columnsCount: Int {
        layout.metrics.isTablet ? 3 : 2
    }

    private var perPageCount: Int {
        layout.metrics.isTablet ? 6 : 4
    }

    private var tracks: [PlayableTrack] {
        appModel.quickDialTracks(limit: perPageCount * 3)
    }

    private var pages: [[PlayableTrack]] {
        let items = tracks
        guard !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: perPageCount).map { start in
            let end = min(start + perPageCount, items.count)
            return Array(items[start..<end])
        }
    }

    private var cornerRadius: CGFloat {
        switch theme.uiStyle {
        case .eeveeSpotify: return 10
        case .waves: return 18
        case .kavsoft, .appleMusic: return 16
        }
    }

    private var primaryTitleColor: Color {
        theme.uiStyle == .eeveeSpotify && !theme.isDark ? Color.black : theme.primaryText
    }

    var body: some View {
        let allPages = pages
        let spacing: CGFloat = 10
        let cols = columnsCount
        let availableW = max(240, containerWidth - horizontalInset * 2)
        let tileSide = max(110, (availableW - CGFloat(cols - 1) * spacing) / CGFloat(cols))
        let maxPageItems = allPages.first?.count ?? 0
        let rows = max(1, min(2, (maxPageItems + cols - 1) / cols))
        let pageGridHeight = CGFloat(rows) * tileSide + CGFloat(max(0, rows - 1)) * spacing
        let dotsPadding: CGFloat = allPages.count > 1 ? 34 : 0

        if !allPages.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quick Dial")
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(primaryTitleColor)
                        Text(subtitleText)
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { @MainActor in await appModel.loadHome(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(theme.subtleFill))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.92)
                    .accessibilityLabel("Refresh Home")
                }
                .padding(.horizontal, horizontalInset)

                TabView(selection: $currentPage) {
                    ForEach(Array(allPages.enumerated()), id: \.offset) { pageIdx, pageTracks in
                        let gridCols = Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols)
                        LazyVGrid(columns: gridCols, spacing: spacing) {
                            ForEach(pageTracks) { track in
                                dialTile(track: track, side: tileSide)
                            }
                        }
                        .padding(.horizontal, horizontalInset)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .tag(pageIdx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: allPages.count > 1 ? .automatic : .never))
                .frame(height: pageGridHeight + dotsPadding)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if newWidth > 100 && abs(containerWidth - newWidth) > 1 {
                    containerWidth = newWidth
                }
            }
        }
    }

    private var subtitleText: String {
        if !appModel.preferredGenres.isEmpty {
            return "Replays & favorites · " + appModel.preferredGenres.prefix(2).joined(separator: " · ")
        }
        return "Replays, favorites & recent picks"
    }

    private func dialTile(track: PlayableTrack, side: CGFloat) -> some View {
        let isCurrent = appModel.playback.state.currentTrack?.id == track.id
        let isPlaying = isCurrent && appModel.playback.state.isPlaying
        let all = tracks

        return Button {
            playPulse += 1
            Task { @MainActor in
                await appModel.play(track: track, in: all, source: "Quick Dial")
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                ArtworkImage(
                    url: track.artworkUrl,
                    cornerRadius: cornerRadius,
                    symbol: "music.note",
                    size: side
                )
                .frame(width: side, height: side)
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.38),
                        .init(color: .black.opacity(0.45), location: 0.68),
                        .init(color: .black.opacity(0.84), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    if isCurrent {
                        PlayingBarsView(isAnimating: isPlaying, color: .white, barCount: 3)
                            .padding(.bottom, 2)
                    }
                    HStack(spacing: 4) {
                        Text(track.title)
                            .font(.system(.caption, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if track.isExplicit {
                            ExplicitBadge(inverted: true)
                        }
                    }
                    Text(track.artist)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(isCurrent ? theme.accent : .white.opacity(0.16), lineWidth: isCurrent ? 1.8 : 0.6)
            )
        }
        .buttonStyle(.plain)
        .pressScaleFeedback(scale: 0.96)
        .contextMenu {
            Button {
                appModel.playback.enqueueNext(track)
                appModel.showToast("“\(track.title)” plays next")
            } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                Task { @MainActor in await appModel.toggleFavorite(for: track) }
            } label: {
                Label(
                    appModel.isFavorite(trackId: track.id) ? "Remove Favorite" : "Favorite",
                    systemImage: appModel.isFavorite(trackId: track.id) ? "heart.slash" : "heart"
                )
            }
            Button {
                appModel.openArtist(for: track)
            } label: {
                Label("View Artist", systemImage: "person.crop.circle")
            }
        }
        .accessibilityLabel("\(track.title) by \(track.artist)")
    }
}