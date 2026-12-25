import SwiftUI

// MARK: - Addons Manager

struct AddonsView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                topBar
                header
                installCard
                featureToggles
                sponsorBlockCard
                installedList
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, 48)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .task { await appModel.reloadAddons() }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 40))
            .accessibilityLabel("Back")
            Spacer()
            Button {
                Task { @MainActor in await appModel.reloadAddons() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 40))
            .accessibilityLabel("Refresh addons")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Addons Manager")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.primaryText)
            Text("Modular lossless audio, lyrics, metadata and SponsorBlock providers. Addons race in parallel for the best stream up to 24-bit / 192 kHz FLAC.")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Install

    private var installCard: some View {
        SurfaceCard(cornerRadius: 28, padding: 16, animated: true) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.accentOnSurface)
                    Text("Install Addon from URL")
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                }
                InputField(
                    title: "Base URL (https)",
                    placeholder: "https://example.com/lossless-addon",
                    isSecure: false,
                    keyboard: .URL,
                    text: Binding(
                        get: { appModel.addonURLInput },
                        set: { appModel.addonURLInput = $0 }
                    )
                )
                Button {
                    Task { @MainActor in await appModel.installAddon() }
                } label: {
                    HStack(spacing: 8) {
                        if appModel.isAddonBusy {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "plus.circle.fill")
                        }
                        Text(appModel.isAddonBusy ? "Fetching manifest…" : "Install Addon")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(appModel.isAddonBusy)

                if let error = appModel.addonError {
                    Text(error)
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notice = appModel.addonNotice {
                    Text(notice)
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(.green)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("LastWave reads the addon manifest (`addon.json` or `/manifest.json`), verifies its declared resources and stores it in the App Group so widgets and the app share state.")
                    .font(.system(.caption2))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Feature toggles

    private var featureToggles: some View {
        SurfaceCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                ToggleRow(
                    title: "Lossless Race Mode",
                    subtitle: "Query every enabled addon in parallel and take the highest-quality stream",
                    systemImage: "waveform.badge.plus",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { appModel.playback.addonsState.raceModeEnabled },
                        set: { appModel.playback.addonsState.raceModeEnabled = $0 }
                    )
                )
                Divider().overlay(theme.hairline)
                ToggleRow(
                    title: "Hi-Res DAC Path",
                    subtitle: "Keep the output at the source sample rate when an external DAC is attached",
                    systemImage: "hifispeaker.and.homepod.fill",
                    tint: theme.accentSecondary,
                    isOn: Binding(
                        get: { appModel.playback.audioEngine.effects.hiResDacEnabled },
                        set: { newValue in
                            appModel.updateEffects { $0.hiResDacEnabled = newValue }
                        }
                    )
                )
                Divider().overlay(theme.hairline)
                HStack(spacing: 10) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentOnSurface)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.accent.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Preferred Quality Ceiling")
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                        Text(appModel.playback.preferredQuality.displayName)
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                    Menu {
                        ForEach(AudioQualityTier.allCases, id: \.self) { tier in
                            Button {
                                appModel.setPreferredQuality(tier)
                                appModel.showToast("Quality ceiling · \(tier.displayName)")
                            } label: {
                                if appModel.playback.preferredQuality == tier {
                                    Label(tier.displayName, systemImage: "checkmark")
                                } else {
                                    Text(tier.displayName)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .padding(9)
                            .capsuleSurface(tint: theme.accent, intensity: 0.5)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Circle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose preferred audio quality")
                }
            }
        }
    }

    // MARK: SponsorBlock

    private var sponsorBlockCard: some View {
        SurfaceCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                ToggleRow(
                    title: "SponsorBlock",
                    subtitle: "Automatically skip non-music segments using community data",
                    systemImage: "forward.end.fill",
                    tint: theme.palette.tertiary,
                    isOn: Binding(
                        get: { appModel.playback.addonsState.sponsorBlockEnabled },
                        set: { appModel.playback.addonsState.sponsorBlockEnabled = $0 }
                    )
                )
                if appModel.playback.addonsState.sponsorBlockEnabled {
                    FlowLayout(spacing: 8) {
                        ForEach(SponsorBlockCategory.allCases, id: \.self) { category in
                            let enabled = appModel.playback.addonsState.enabledSponsorCategories.contains(category)
                            ChoiceChip(
                                title: sponsorLabel(category),
                                systemImage: enabled ? "checkmark" : "minus",
                                isSelected: enabled,
                                tint: theme.palette.tertiary
                            ) {
                                if enabled {
                                    appModel.playback.addonsState.enabledSponsorCategories.remove(category)
                                } else {
                                    appModel.playback.addonsState.enabledSponsorCategories.insert(category)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func sponsorLabel(_ category: SponsorBlockCategory) -> String {
        switch category {
        case .musicOfftopic: return "Non-Music"
        case .sponsor: return "Sponsor"
        case .intro: return "Intro"
        case .outro: return "Outro"
        case .selfpromo: return "Self-Promo"
        case .interaction: return "Interaction"
        case .preview: return "Preview"
        }
    }

    // MARK: Installed Addons

    @ViewBuilder
    private var installedList: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Installed Addons",
                subtitle: "\(appModel.playback.addonsState.addons.count) installed · \(enabledCount) enabled"
            )
            if appModel.playback.addonsState.addons.isEmpty {
                EmptyStateCard(
                    symbol: "puzzlepiece.extension",
                    title: "No addons installed",
                    message: "Install a lossless provider above. Without addons LastWave streams YouTube Music at its best native AAC quality."
                )
            } else {
                ForEach(appModel.playback.addonsState.addons) { addon in
                    addonCard(addon)
                }
            }
        }
    }

    private var enabledCount: Int {
        appModel.playback.addonsState.addons.filter(\.isEnabled).count
    }

    private func addonCard(_ addon: InstalledAddon) -> some View {
        let health = appModel.playback.addonsState.healthById[addon.id]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [theme.accent.opacity(0.9), theme.accentSecondary.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(addon.name)
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                    Text("v\(addon.version) · \(addon.baseURL.host ?? addon.baseURL.absoluteString)")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Toggle("", isOn: Binding(
                    get: { addon.isEnabled },
                    set: { newValue in
                        Task { @MainActor in await appModel.toggleAddon(addon, enabled: newValue) }
                    }
                ))
                .labelsHidden()
                .tint(theme.accent)
                .accessibilityLabel("\(addon.isEnabled ? "Disable" : "Enable") \(addon.name)")
            }

            FlowLayout(spacing: 6) {
                ForEach(addon.kinds, id: \.self) { kind in
                    StatusBadge(text: addonKindLabel(kind), symbol: addonKindSymbol(kind), tint: theme.accent)
                }
                StatusBadge(
                    text: "≤ \(addon.maxBitDepth)-bit / \(Int(addon.maxSampleRateHz / 1000)) kHz",
                    symbol: "waveform.badge.plus",
                    tint: theme.accentSecondary
                )
            }

            HStack(spacing: 10) {
                healthBadge(health)
                Spacer(minLength: 6)
                Button {
                    Task { @MainActor in await appModel.checkAddonHealth(id: addon.id) }
                } label: {
                    Label("Health", systemImage: "stethoscope")
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))

                Button {
                    Task { @MainActor in
                        await appModel.removeAddon(id: addon.id)
                        appModel.showToast("Removed \(addon.name)")
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.red.opacity(0.9))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.red.opacity(0.12)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Remove \(addon.name)")
            }
        }
        .padding(14)
        .cardSurface(cornerRadius: 26, tint: healthTint(health), intensity: 0.7, elevation: 0.8)
    }

    @ViewBuilder
    private func healthBadge(_ health: AddonHealth?) -> some View {
        switch health {
        case .some(.ok(let info)):
            StatusBadge(text: "Healthy\((info?.isEmpty == false) ? " · \(info ?? "")" : "")", symbol: "checkmark.seal.fill", tint: .green)
        case .some(.unreachable(let reason)):
            StatusBadge(text: "Unreachable", symbol: "wifi.exclamationmark", tint: .orange)
                .help(reason)
        case .some(.rejected(let reason)):
            StatusBadge(text: "Rejected", symbol: "xmark.octagon.fill", tint: .red)
                .help(reason)
        case .none:
            StatusBadge(text: "Not checked", symbol: "questionmark.circle", tint: theme.secondaryText)
        }
    }

    private func healthTint(_ health: AddonHealth?) -> Color {
        switch health {
        case .some(.ok): return .green
        case .some(.unreachable): return .orange
        case .some(.rejected): return .red
        case .none: return theme.accent
        }
    }

    private func addonKindLabel(_ kind: AddonKind) -> String {
        switch kind {
        case .losslessAudio: return "Lossless"
        case .lyrics: return "Lyrics"
        case .sponsorBlock: return "SponsorBlock"
        case .metadata: return "Metadata"
        case .coverArt: return "Cover Art"
        }
    }

    private func addonKindSymbol(_ kind: AddonKind) -> String {
        switch kind {
        case .losslessAudio: return "waveform"
        case .lyrics: return "text.quote"
        case .sponsorBlock: return "forward.end.fill"
        case .metadata: return "tag.fill"
        case .coverArt: return "photo.fill"
        }
    }
}
