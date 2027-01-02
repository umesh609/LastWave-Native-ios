import PhotosUI
import SwiftUI
import UIKit

private enum WavesShareBackdropStyle: String, CaseIterable, Identifiable, Sendable {
    case coverWash = "Cover Blur"
    case studioGradient = "Gradient"
    case obsidian = "Obsidian"
    case customPhoto = "Photo"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .coverWash: return "square.stack.fill"
        case .studioGradient: return "paintpalette.fill"
        case .obsidian: return "moon.fill"
        case .customPhoto: return "photo.fill"
        }
    }
}

struct WavesShareStudioSheet: View {
    let track: PlayableTrack

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var selectedLineIndex: Int = 0
    @State private var quoteLineCount: Int = 1
    @State private var backdropStyle: WavesShareBackdropStyle = .coverWash
    @State private var selectedPalette: LastWavePalette = .cobalt
    @State private var showTranslation: Bool = true
    @State private var coverArtworkImage: UIImage?
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var customPhotoImage: UIImage?
    @State private var renderedImage: UIImage?

    private var lines: [LyricLine] {
        appModel.playback.lyricsState.current?.lines ?? []
    }

    private var selectedIndices: [Int] {
        guard !lines.isEmpty else { return [] }
        let start = max(0, min(selectedLineIndex, lines.count - 1))
        let end = min(lines.count, start + max(1, min(6, quoteLineCount)))
        return Array(start..<end)
    }

    private var selectedLinesSlice: [LyricLine] {
        selectedIndices.compactMap { idx in lines.indices.contains(idx) ? lines[idx] : nil }
    }

    private var sharePayload: LyricShareCardPayload {
        LyricShareCardPayload.make(
            track: track,
            lyrics: lines,
            selectedIndices: selectedIndices,
            positionMs: appModel.playback.state.positionMs
        )
    }

    var body: some View {
        ZStack {
            AppBackdrop()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Share Studio",
                    subtitle: track.title,
                    onDismiss: { dismiss() }
                )

                if lines.isEmpty {
                    EmptyStateCard(
                        symbol: "quote.bubble",
                        title: "No Synced Lyrics",
                        message: "Play a song with synced lyrics to generate shareable lyric cards."
                    )
                    .padding(24)
                } else {
                    ScrollView {
                        VStack(spacing: 18) {
                            cardPreview
                                .padding(.top, 8)
                            lineSelectorCard
                            styleOptionsCard

                            let payload = sharePayload

                            if let renderedImage {
                                ShareLink(
                                    item: Image(uiImage: renderedImage),
                                    preview: SharePreview("\(payload.trackTitle) — LastWave", image: Image(uiImage: renderedImage))
                                ) {
                                    Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                }
                                .buttonStyle(ProminentButtonStyle())
                            }

                            HStack(spacing: 10) {
                                ShareLink(item: payload.plainTextSummary) {
                                    Label("Share Text", systemImage: "text.quote")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))

                                Button {
                                    UIPasteboard.general.string = payload.plainTextSummary
                                    appModel.showToast("Lyric quote copied")
                                } label: {
                                    Label("Copy Quote", systemImage: "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                            }
                        }
                        .padding(20)
                    }
                }
            }
        }
        .task(id: sharePayload.localArtworkPath ?? track.artworkUrl) {
            if let path = sharePayload.localArtworkPath, !path.isEmpty, let local = UIImage(contentsOfFile: path) {
                coverArtworkImage = local
            } else if let raw = track.artworkUrl, let url = URL(string: raw) {
                coverArtworkImage = await ArtworkImageCache.shared.load(url)
            } else {
                coverArtworkImage = nil
            }
            renderCard()
        }
        .onAppear {
            selectedPalette = theme.palette
            if let activeIndex = appModel.playback.lyricsState.activeLineIndex, lines.indices.contains(activeIndex) {
                selectedLineIndex = activeIndex
            }
            renderCard()
        }
        .onChange(of: pickedPhotoItem) { _, nextItem in
            guard let nextItem else { return }
            Task { @MainActor in
                if let data = try? await nextItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    customPhotoImage = image
                    backdropStyle = .customPhoto
                    renderCard()
                }
            }
        }
        .onChange(of: selectedLineIndex) { _, _ in renderCard() }
        .onChange(of: quoteLineCount) { _, _ in renderCard() }
        .onChange(of: backdropStyle) { _, _ in renderCard() }
        .onChange(of: selectedPalette) { _, _ in renderCard() }
        .onChange(of: showTranslation) { _, _ in renderCard() }
        .onChange(of: lines.count) { _, count in
            selectedLineIndex = count > 0 ? max(0, min(selectedLineIndex, count - 1)) : 0
            renderCard()
        }
    }

    private var selectedLineText: String {
        selectedLinesSlice.map(\.text).joined(separator: "\n")
    }

    private var cardPreview: some View {
        ZStack {
            if let renderedImage {
                Image(uiImage: renderedImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 10)
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.surfaceTint)
                    .frame(height: 380)
                    .overlay(ProgressView().tint(theme.accent))
            }
        }
        .frame(maxHeight: 420)
    }

    private var lineSelectorCard: some View {
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Select Lyric Quote")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    Text("\(selectedLineIndex + 1) of \(lines.count)")
                        .font(.system(.caption, weight: .medium).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }

                HStack(spacing: 12) {
                    Button {
                        if selectedLineIndex > 0 { selectedLineIndex -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                    .disabled(selectedLineIndex <= 0)
                    .accessibilityLabel("Previous lyric line")

                    Text(selectedLineText)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(4)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    Button {
                        if selectedLineIndex + 1 < lines.count { selectedLineIndex += 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                    .disabled(selectedLineIndex + 1 >= lines.count)
                    .accessibilityLabel("Next lyric line")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Lines")
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                        ForEach([1, 2, 3, 4, 6], id: \.self) { count in
                            ChoiceChip(
                                title: count == 1 ? "1 line" : "\(count) lines",
                                isSelected: quoteLineCount == count,
                                tint: theme.accent
                            ) {
                                quoteLineCount = count
                            }
                        }
                    }
                }
            }
        }
    }

    private var styleOptionsCard: some View {
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Card Style")
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(WavesShareBackdropStyle.allCases) { style in
                            if style == .customPhoto {
                                PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                                    HStack(spacing: 6) {
                                        Image(systemName: style.symbol)
                                            .font(.system(size: 12, weight: .bold))
                                        Text(customPhotoImage != nil ? "Change Photo" : "Custom Photo")
                                            .font(.system(.caption, weight: .bold))
                                    }
                                    .foregroundStyle(backdropStyle == .customPhoto ? theme.accent.contrastingForeground : theme.primaryText)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(backdropStyle == .customPhoto ? theme.accent : theme.subtleFill)
                                    )
                                    .frame(minHeight: 40)
                                }
                                .buttonStyle(.plain)
                            } else {
                                ChoiceChip(
                                    title: style.rawValue,
                                    systemImage: style.symbol,
                                    isSelected: backdropStyle == style,
                                    tint: theme.accent
                                ) {
                                    backdropStyle = style
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                if backdropStyle != .customPhoto {
                    Divider().overlay(theme.hairline)

                    Text("Tint Palette")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)

                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(LastWavePalette.allCases) { palette in
                                Button {
                                    selectedPalette = palette
                                } label: {
                                    Circle()
                                        .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 34, height: 34)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.white.opacity(selectedPalette == palette ? 0.95 : 0.22), lineWidth: selectedPalette == palette ? 2.5 : 1)
                                        )
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Circle())
                                }
                                .pressScaleFeedback(scale: 0.92)
                                .accessibilityLabel(palette.name)
                                .accessibilityAddTraits(selectedPalette == palette ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollIndicators(.hidden)
                }

                Divider().overlay(theme.hairline)

                ToggleRow(
                    title: "Include Translation / Romanization",
                    subtitle: "Show subtitle line when available",
                    systemImage: "translate",
                    tint: theme.accent,
                    isOn: $showTranslation
                )
            }
        }
    }

    @MainActor
    private func renderCard() {
        let slice = selectedLinesSlice
        guard !slice.isEmpty else { return }

        let cardView = WavesShareCardCanvas(
            track: track,
            lines: slice,
            backdropStyle: backdropStyle,
            colors: selectedPalette.colors,
            coverImage: coverArtworkImage,
            customPhoto: customPhotoImage,
            showTranslation: showTranslation
        )

        let renderer = ImageRenderer(content: cardView.frame(width: 1080, height: 1350))
        renderer.scale = 1.0

        if let image = renderer.uiImage {
            self.renderedImage = image
        }
    }
}

private struct WavesShareCardCanvas: View {
    let track: PlayableTrack
    let lines: [LyricLine]
    let backdropStyle: WavesShareBackdropStyle
    let colors: [Color]
    let coverImage: UIImage?
    let customPhoto: UIImage?
    let showTranslation: Bool

    var body: some View {
        ZStack {
            backdropLayer
                .frame(width: 1080, height: 1350)
                .clipped()

            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.white)
                    Text("LastWave")
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Lossless Hi-Fi")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.2)))
                }

                Spacer()

                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(.white.opacity(0.65))

                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(line.text)
                                .font(.system(size: lines.count > 2 ? 42 : (lines.count == 2 ? 46 : 52), weight: .heavy))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.36), radius: 12)
                                .fixedSize(horizontal: false, vertical: true)

                            if showTranslation, let sub = line.translatedText ?? line.romanizedText, !sub.isEmpty {
                                Text(sub)
                                    .font(.system(size: lines.count > 1 ? 26 : 30, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.86))
                                    .italic()
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer()

                HStack(spacing: 22) {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(track.title)
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(24)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.black.opacity(0.32))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                        )
                )
            }
            .padding(60)
        }
        .frame(width: 1080, height: 1350)
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch backdropStyle {
        case .coverWash:
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 1080, height: 1350)
                        .blur(radius: 56)
                        .opacity(0.75)
                }
                LinearGradient(
                    colors: [
                        (colors.first ?? .black).opacity(0.45),
                        Color.black.opacity(0.55)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        case .studioGradient:
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(0.18)
            }
        case .obsidian:
            ZStack {
                Color(hex: 0x090A0F)
                RadialGradient(
                    colors: [(colors.first ?? .blue).opacity(0.42), .clear],
                    center: .topLeading,
                    startRadius: 40,
                    endRadius: 960
                )
            }
        case .customPhoto:
            ZStack {
                Color(hex: 0x101014)
                if let customPhoto {
                    Image(uiImage: customPhoto)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 1080, height: 1350)
                    LinearGradient(
                        colors: [Color.black.opacity(0.32), Color.black.opacity(0.68)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
        }
    }
}