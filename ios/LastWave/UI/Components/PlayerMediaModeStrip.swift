import SwiftUI

struct PlayerMediaModeStrip: View {
    var darkSurface: Bool = true
    var useSpotifyTint: Bool = false

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    private var activeBg: Color {
        if useSpotifyTint { return EeveeColors(theme: theme).spotifyGreen }
        return darkSurface ? Color.white.opacity(0.24) : theme.accent
    }

    private var activeFg: Color {
        if useSpotifyTint { return EeveeColors(theme: theme).onSpotifyGreen }
        return darkSurface ? Color.white : theme.accent.contrastingForeground
    }

    private var pillSurface: Color {
        darkSurface ? Color.white.opacity(0.12) : Color.primary.opacity(0.08)
    }

    private var primaryFg: Color {
        darkSurface ? Color.white.opacity(0.92) : Color.primary
    }

    private var secondaryFg: Color {
        darkSurface ? Color.white.opacity(0.72) : Color.primary.opacity(0.68)
    }

    var body: some View {
        if appModel.canSwitchTrackMediaMode {
            let isVideo = appModel.isTrackVideoMode
            let bestPartMs = appModel.bestPartTimestampMs()

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    modeButton(title: "Song", symbol: "music.note", active: !isVideo) {
                        Task { @MainActor in await appModel.switchTrackMediaMode(toVideo: false) }
                    }
                    modeButton(title: "Video", symbol: "play.rectangle.fill", active: isVideo) {
                        Task { @MainActor in await appModel.switchTrackMediaMode(toVideo: true) }
                    }
                }
                .padding(3)
                .background(Capsule(style: .continuous).fill(pillSurface))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(darkSurface ? Color.white.opacity(0.18) : Color.primary.opacity(0.10), lineWidth: 0.6)
                )

                if appModel.isSwitchingMediaMode {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(primaryFg)
                }

                if bestPartMs != nil {
                    Button {
                        Task { @MainActor in await appModel.jumpToBestPart() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("Best part")
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(activeFg)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule(style: .continuous).fill(activeBg))
                        .frame(minHeight: 34)
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.94)
                    .accessibilityLabel("Jump to best part")
                }
            }
        }
    }

    private func modeButton(title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? activeFg : secondaryFg)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Group {
                    if active {
                        Capsule(style: .continuous).fill(activeBg)
                    }
                }
            )
            .frame(minHeight: 30)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(appModel.isSwitchingMediaMode)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}