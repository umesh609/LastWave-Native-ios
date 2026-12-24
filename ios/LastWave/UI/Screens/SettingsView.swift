import SwiftUI

// MARK: - Settings View

struct SettingsView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var showOnboardingSheet = false
    @State private var showEqualizerSheet = false
    @State private var showAccountsSheet = false
    @State private var showAddonsSheet = false
    @State private var showListenTogetherSheet = false
    @State private var showRemoteDesktopSheet = false

    var body: some View {
        ScreenScaffold(
            title: "Settings",
            subtitle: "Appearance, Audio Studio, Connections & Display"
        ) {
            VStack(spacing: 20) {
                // Appearance Section
                appearanceSection

                // Display & Onboarding Section
                displaySection

                // Audio Studio & Addons Section
                audioStudioSection

                // Account Connections & Remote Desktop Section
                connectionsSection

                // Storage & Diagnostics Section
                storageSection

                // About Section
                aboutSection
            }
            .padding(.bottom, 32)
        }
        .sheet(isPresented: $showOnboardingSheet) {
            OnboardingView(embedded: true) {
                showOnboardingSheet = false
            } onCancel: {
                showOnboardingSheet = false
            }
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
        }
        .sheet(isPresented: $showAccountsSheet) {
            NavigationStack {
                AccountsView()
            }
        }
        .sheet(isPresented: $showAddonsSheet) {
            NavigationStack {
                AddonsView()
            }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack {
                ListenTogetherView()
            }
        }
        .sheet(isPresented: $showRemoteDesktopSheet) {
            NavigationStack {
                RemoteDesktopView()
            }
        }
    }

    // MARK: Appearance Section

    private var appearanceSection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Theme & Palettes", systemImage: "paintbrush.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                // Theme Mode Selector
                HStack(spacing: 10) {
                    ForEach(ThemeMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                theme.mode = mode
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: mode.symbol)
                                    .font(.system(size: 16, weight: .semibold))
                                Text(mode.label)
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                            }
                            .foregroundStyle(theme.mode == mode ? .white : theme.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(theme.mode == mode
                                          ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                                          : AnyShapeStyle(Color.white.opacity(theme.colorScheme == .light ? 0.5 : 0.07)))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(theme.mode == mode ? Color.white.opacity(0.3) : theme.hairline, lineWidth: 0.7)
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().overlay(theme.hairline)

                // 19 Palettes Swatch Grid
                VStack(alignment: .leading, spacing: 8) {
                    Text("19 Liquid Color Palettes (\(theme.palette.name))")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.secondaryText)

                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(LastWavePalette.allCases) { palette in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        theme.palette = palette
                                    }
                                } label: {
                                    Circle()
                                        .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 36, height: 36)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.white.opacity(theme.palette == palette ? 0.95 : 0.2), lineWidth: theme.palette == palette ? 2.5 : 1)
                                        )
                                        .scaleEffect(theme.palette == palette ? 1.1 : 1.0)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollIndicators(.hidden)
                }

                Divider().overlay(theme.hairline)

                // Backdrops & Refraction Controls
                GlassToggleRow(
                    title: "Animated Backdrops",
                    subtitle: "Fluid caustics and crossfading MeshGradient",
                    systemImage: "sparkles",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { theme.animatedBackdrop },
                        set: { theme.animatedBackdrop = $0 }
                    )
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Glass Refraction Strength")
                            .font(.system(.footnote, design: .rounded, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                        Text(String(format: "%.1fx", theme.glassStrength))
                            .font(.system(.footnote, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }

                    Slider(
                        value: Binding(
                            get: { theme.glassStrength },
                            set: { theme.glassStrength = $0 }
                        ),
                        in: 0.0...1.6
                    )
                    .tint(theme.accent)
                }
            }
        }
    }

    // MARK: Display & Onboarding Section

    private var displaySection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Display & Device Geometry", systemImage: "iphone.gen3")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(layout.devicePreset.title)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("\(layout.aspectPreset.label) aspect ratio · \(layout.density.label) density")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }

                    Spacer()

                    StatusBadge(
                        text: layout.effectiveBucket.rawValue.capitalized,
                        symbol: "rectangle.inset.filled",
                        tint: theme.accent
                    )
                }

                HStack(spacing: 12) {
                    Button {
                        showOnboardingSheet = true
                    } label: {
                        Label("Change Device & Display", systemImage: "slider.horizontal.below.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))

                    Button {
                        devicePrefs.resetOnboarding()
                        appModel.showToast("First-launch onboarding reset")
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(GlassIconButtonStyle(size: 42, tint: theme.accent))
                    .accessibilityLabel("Reset Onboarding Flow")
                }
            }
        }
    }

    // MARK: Audio Studio Section

    private var audioStudioSection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Audio Studio & Addons", systemImage: "waveform.path.ecg")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                // Quality Preferred Menu
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Preferred Audio Quality")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(appModel.playback.preferredQuality.displayName)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer()

                    Menu {
                        ForEach(AudioQualityTier.allCases.reversed(), id: \.self) { tier in
                            Button(tier.displayName) {
                                appModel.setPreferredQuality(tier)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(appModel.playback.preferredQuality.displayName.components(separatedBy: " ").first ?? "Max")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .bold))
                        }
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                }

                Button {
                    showEqualizerSheet = true
                } label: {
                    Label("Open Studio (15-Band EQ · AutoEQ · DSP)", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))

                Divider().overlay(theme.hairline)

                // Quick Audio Toggles
                GlassToggleRow(
                    title: "Hi-Res DAC Output",
                    subtitle: "Direct Bit-Perfect processing for external DACs",
                    systemImage: "waveform.badge.magnifyingglass",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { appModel.playback.audioEngine.effects.hiResDacEnabled },
                        set: { enabled in appModel.updateEffects { $0.hiResDacEnabled = enabled } }
                    )
                )

                GlassToggleRow(
                    title: "Canvas Video Backgrounds",
                    subtitle: "Spotify & Apple Music looping visuals",
                    systemImage: "video.fill",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { appModel.playback.canvasState.isEnabled },
                        set: { appModel.playback.canvasState.isEnabled = $0 }
                    )
                )

                GlassToggleRow(
                    title: "Music Haptics",
                    subtitle: "Taptic Engine pulse sync",
                    systemImage: "waveform.path.ecg",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { appModel.playback.hapticsEngine.state.config.enabled },
                        set: { enabled in
                            var config = appModel.playback.hapticsEngine.state.config
                            config.enabled = enabled
                            appModel.playback.hapticsEngine.updateConfig(config)
                        }
                    )
                )
            }
        }
    }

    // MARK: Connections & Remote Desktop Section

    private var connectionsSection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Connections & Remote Control", systemImage: "person.2.wave.2")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                HStack(spacing: 12) {
                    Button {
                        showAccountsSheet = true
                    } label: {
                        Label("Accounts & Sync", systemImage: "person.crop.circle.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))

                    Button {
                        showAddonsSheet = true
                    } label: {
                        Label("Addons", systemImage: "puzzlepiece.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                }

                HStack(spacing: 12) {
                    Button {
                        showListenTogetherSheet = true
                    } label: {
                        Label("Listen Together", systemImage: "person.2.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))

                    Button {
                        showRemoteDesktopSheet = true
                    } label: {
                        Label("Remote Desktop", systemImage: "desktopcomputer")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                }
            }
        }
    }

    // MARK: Storage Section

    private var storageSection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Cache & Offline Storage", systemImage: "externaldrive.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Downloaded Tracks")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("\(appModel.downloads.count) tracks stored locally")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                }

                Button {
                    Task { await appModel.clearCanvasCache() }
                } label: {
                    Label("Clear Canvas Video Cache", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassCapsuleButtonStyle(tint: .orange))
            }
        }
    }

    // MARK: About Section

    private var aboutSection: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .center, spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(theme.accent)

                Text("LastWave iOS")
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.primaryText)

                Text("Version 1.0.0 · 100% Pure Swift 6 & SwiftUI")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(theme.secondaryText)

                Text("Liquid Glass Engine · Metal Backdrop Refraction · Music Haptics · Remote Desktop Control")
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(theme.secondaryText.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
