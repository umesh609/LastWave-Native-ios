import SwiftUI


@MainActor
struct EeveeColors {
    let theme: ThemeController

    var isLight: Bool { theme.mode == .light }

    var background: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xF5F5F7)
        case .dark: return Color(hex: 0x121212)
        case .amoled: return Color.black
        }
    }

    var surface: Color {
        switch theme.mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x1E1E1E)
        case .amoled: return Color(hex: 0x121214)
        }
    }

    var chip: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xE6E6EA)
        case .dark: return Color(hex: 0x2A2A2A)
        case .amoled: return Color(hex: 0x1C1C20)
        }
    }

    var shortcutTile: Color {
        switch theme.mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x242424)
        case .amoled: return Color(hex: 0x161618)
        }
    }

    var primary: Color { theme.primaryText }
    var secondary: Color { theme.secondaryText }
    var hairline: Color { theme.hairlineBorder }

    var spotifyGreen: Color {
        if theme.autoAlbumArtColor, theme.dynamicArtworkAccent != nil { return theme.accent }
        return Color(hex: 0x1DB954)
    }
    var spotifyGreenTextOnDark: Color {
        if theme.autoAlbumArtColor, theme.dynamicArtworkAccent != nil { return theme.glassSelectedForeground }
        return Color(hex: 0x1ED760)
    }
    var onSpotifyGreen: Color {
        spotifyGreen.contrastingForeground
    }

    func albumTint(from meshColors: [Color]) -> Color? {
        if meshColors.count >= 2 { return meshColors[1] }
        return nil
    }
}

struct EeveeCoverBackdrop: View {
    let artworkUrl: String?
    var bottomAlpha: Double = 0.94

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Color.black

            if !reduceTransparency, let artworkUrl {
                ArtworkImage(url: artworkUrl, cornerRadius: 0, symbol: "music.note", size: 64)
                    .frame(width: 96, height: 96)
                    .scaleEffect(7.5)
                    .blur(radius: 38, opaque: true)
                    .clipped()
                    .opacity(0.68)
            }

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.35), location: 0.0),
                    .init(color: .black.opacity(0.60), location: 0.50),
                    .init(color: .black.opacity(bottomAlpha), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func eeveeLiquidGlass<S: InsettableShape>(in shape: S, albumTint: Color? = nil, variant: GlassStyleVariant = .regular, interactive: Bool = true, fallback: Color) -> some View {
        realLiquidGlass(in: shape, variant: variant, tint: albumTint, tintOpacity: 0.22, interactive: interactive, fallbackColor: fallback)
    }
}