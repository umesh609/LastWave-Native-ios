import Foundation
import SwiftUI
import UniformTypeIdentifiers


struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}


struct SettingsView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var settingsZoomNS

    @State private var showOnboardingSheet = false
    @State private var showEqualizerSheet = false
    @State private var showAccountsSheet = false
    @State private var showAddonsSheet = false
    @State private var showListenTogetherSheet = false
    @State private var showRemoteDesktopSheet = false
    @State private var syncCoordinator = DesktopPlaybackSyncCoordinator.shared
    @State private var storageBytes: Int64?
    @State private var canvasCacheBytes: Int64?
    @State private var showClearHistoryConfirm = false
    @State private var backupDocument: BackupFileDocument?
    @State private var showBackupExporter = false
    @State private var showBackupImporter = false
    @State private var showTakeoutImporter = false
    @State private var backupAlertMessage: String?
    @AppStorage("preferCustomDynamicIsland") private var preferCustomDynamicIsland = false
    @State private var isDynamicIslandPreviewActive = LiveActivityManager.shared.isPreviewActive
    @State private var bridgeDiagnosticsNonce = 0
    @State private var isTrimmingCache = false

    var body: some View {
        ScreenScaffold(
            title: "Settings",
            subtitle: "Appearance, Audio Studio, Connections & Display"
        ) {
            VStack(spacing: 22) {
                appearanceSection
                displaySection
                dynamicIslandSection
                miniPlayerSection
                remoteDesktopSection
                connectionsSection
                audioStudioSection
                storageSection
                backupSection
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
            .zoomSheetPresentation(sourceID: "onboarding", in: settingsZoomNS)
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
                .zoomSheetPresentation(sourceID: "studio", in: settingsZoomNS)
        }
        .sheet(isPresented: $showAccountsSheet) {
            NavigationStack {
                AccountsView()
            }
            .zoomSheetPresentation(sourceID: "accounts", in: settingsZoomNS)
        }
        .sheet(isPresented: $showAddonsSheet) {
            NavigationStack {
                AddonsView()
            }
            .zoomSheetPresentation(sourceID: "addons", in: settingsZoomNS)
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack {
                ListenTogetherView()
            }
            .zoomSheetPresentation(sourceID: "jam", in: settingsZoomNS)
        }
        .sheet(isPresented: $showRemoteDesktopSheet) {
            NavigationStack {
                RemoteDesktopView()
            }
        }
        .task {
            await refreshStorageStats()
        }
        .confirmationDialog(
            "Clear listening history?",
            isPresented: $showClearHistoryConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                Task { @MainActor in
                    await appModel.clearHistory()
                    await refreshStorageStats()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your favorites and offline downloads are kept.")
        }
        .fileExporter(
            isPresented: $showBackupExporter,
            document: backupDocument,
            contentType: .json,
            defaultFilename: backupFilename
        ) { result in
            let failureMessage: String?
            switch result {
            case .success:
                failureMessage = nil
            case .failure(let error):
                failureMessage = error.localizedDescription
            }
            Task { @MainActor in
                if let failureMessage {
                    backupAlertMessage = failureMessage
                } else {
                    appModel.showToast("Backup exported")
                }
            }
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { @MainActor in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        backupAlertMessage = await appModel.restoreBackup(from: data)
                    } catch {
                        backupAlertMessage = error.localizedDescription
                    }
                }
            case .failure(let error):
                let message = error.localizedDescription
                Task { @MainActor in backupAlertMessage = message }
            }
        }
        .alert(
            "Backup Error",
            isPresented: Binding(
                get: { backupAlertMessage != nil },
                set: { if !$0 { backupAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { backupAlertMessage = nil }
        } message: {
            Text(backupAlertMessage ?? "Unknown error")
        }
    }


    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.secondaryText)
                .padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(16)
            .cardSurface(cornerRadius: 24)
        }
    }

    private func settingsRow(
        symbol: String,
        tint: Color,
        title: String,
        subtitle: String? = nil,
        trailing: String? = nil,
        showChevron: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.secondaryText.opacity(0.55))
                }
            }
            .frame(minHeight: 44)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .pressScaleFeedback(scale: 0.98)
    }

    private func rowDivider() -> some View {
        Divider().overlay(theme.hairlineBorder)
    }


    private var appearanceSection: some View {
        settingsSection("Appearance") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Interface Style · \(theme.uiStyle.title)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)

                VStack(spacing: 8) {
                    ForEach(UIExperienceStyle.allCases) { style in
                        let isSelected = theme.uiStyle == style
                        let fg = theme.accent.contrastingForeground
                        Button {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                theme.uiStyle = style
                            }
                            appModel.showToast("Interface · \(style.title)")
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? fg.opacity(0.18) : theme.accent.opacity(0.12))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: style.symbol)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(isSelected ? fg : theme.accent)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(style.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text(style.subtitle)
                                        .font(.caption)
                                        .opacity(isSelected ? 0.88 : 0.74)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 8)

                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(isSelected ? fg : theme.secondaryText.opacity(0.55))
                            }
                            .foregroundStyle(isSelected ? fg : theme.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .background {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isSelected ? theme.accent : theme.subtleFill)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSelected ? Color.white.opacity(0.24) : theme.hairlineBorder, lineWidth: 0.7)
                                    )
                            }
                        }
                        .pressScaleFeedback(scale: 0.98)
                        .accessibilityLabel("\(style.title), \(style.subtitle)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            rowDivider()

            HStack(spacing: 10) {
                ForEach(ThemeMode.allCases) { mode in
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            theme.mode = mode
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 16, weight: .semibold))
                            Text(mode.label)
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(theme.mode == mode ? theme.accent.contrastingForeground : theme.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(theme.mode == mode ? theme.accent : theme.subtleFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(theme.mode == mode ? Color.white.opacity(0.24) : theme.hairlineBorder, lineWidth: 0.7)
                                )
                        }
                    }
                    .pressScaleFeedback(scale: 0.96)
                }
            }

            rowDivider()

            ToggleRow(
                title: "Match Album Art Color",
                subtitle: "Automatically adapt UI accents from the current track's artwork",
                systemImage: "paintpalette.fill",
                tint: theme.accent,
                isOn: Binding(
                    get: { theme.autoAlbumArtColor },
                    set: { enabled in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            theme.autoAlbumArtColor = enabled
                        }
                    }
                )
            )

            rowDivider()

            VStack(alignment: .leading, spacing: 8) {
                Text(theme.autoAlbumArtColor ? "Color Palette · \(theme.palette.name) (Fallback)" : "Color Palette · \(theme.palette.name)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)

                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(LastWavePalette.allCases) { palette in
                            Button {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                                    theme.palette = palette
                                }
                            } label: {
                                Circle()
                                    .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 36, height: 36)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(theme.palette == palette ? 0.95 : 0.22), lineWidth: theme.palette == palette ? 2.5 : 1)
                                    )
                                    .scaleEffect((theme.palette == palette && !reduceMotion) ? 1.1 : 1.0)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Circle())
                            }
                            .pressScaleFeedback(scale: 0.92)
                            .accessibilityLabel(palette.name)
                            .accessibilityAddTraits(theme.palette == palette ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .opacity(theme.autoAlbumArtColor ? 0.62 : 1.0)
            }

            rowDivider()

            ToggleRow(
                title: "Animated Backdrops",
                subtitle: "Crossfade artwork colors on the Now Playing stage",
                systemImage: "circle.lefthalf.filled",
                tint: theme.accent,
                isOn: Binding(
                    get: { theme.animatedBackdrop },
                    set: { theme.animatedBackdrop = $0 }
                )
            )
        }
    }


    private var displaySection: some View {
        settingsSection("Display & Device Geometry") {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(layout.devicePreset.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                    Text("\(layout.aspectPreset.label) aspect ratio · \(layout.density.label) density")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                StatusBadge(
                    text: layout.effectiveBucket.rawValue.capitalized,
                    symbol: "rectangle.inset.filled",
                    tint: theme.accent
                )
            }

            rowDivider()

            settingsRow(
                symbol: "slider.horizontal.below.rectangle",
                tint: theme.accent,
                title: "Change Device & Display",
                subtitle: "Re-run onboarding for interface, device, Spotify, Canvas and haptics",
                action: { showOnboardingSheet = true }
            )
            .zoomTransitionSource(id: "onboarding", in: settingsZoomNS)

            rowDivider()

            settingsRow(
                symbol: "arrow.counterclockwise",
                tint: theme.secondaryText,
                title: "Reset Onboarding Flow",
                subtitle: "Show the first-launch walkthrough again",
                showChevron: false,
                action: {
                    devicePrefs.resetOnboarding()
                    appModel.showToast("First-launch onboarding reset")
                }
            )
        }
    }


    private var dynamicIslandSection: some View {
        let islandStore = DynamicIslandPreferencesStore.shared
        let config = islandStore.config
        let selectedStyle = config.style
        let activitiesEnabled = LiveActivityManager.shared.areActivitiesEnabled
        let appGroupReady = islandStore.isAppGroupAvailable

        return settingsSection("System Dynamic Island") {
            ToggleRow(
                title: "System Dynamic Island",
                subtitle: "Show live track & controls on Dynamic Island and Lock Screen via Live Activities",
                systemImage: "capsule.fill",
                tint: theme.accent,
                isOn: Binding(
                    get: { islandStore.config.isEnabled },
                    set: { enabled in
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            islandStore.config.isEnabled = enabled
                        }
                    }
                )
            )

            rowDivider()

            ToggleRow(
                title: "Prefer Custom Dynamic Island",
                subtitle: "Prioritize the custom Dynamic Island & suppress the system Lock Screen card while keeping background audio active",
                systemImage: "apps.iphone",
                tint: theme.accent,
                isOn: $preferCustomDynamicIsland
            )

            if config.isEnabled {
                rowDivider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Style")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(DynamicIslandStyle.allCases) { style in
                                ChoiceChip(
                                    title: style.displayName,
                                    isSelected: selectedStyle == style,
                                    tint: theme.accent
                                ) {
                                    withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                                        islandStore.config.style = style
                                    }
                                }
                            }
                        }
                    }
                }

                rowDivider()

                ToggleRow(
                    title: "Progress Bar",
                    subtitle: "Live track progress & elapsed timer in expanded island",
                    systemImage: "slider.horizontal.below.rectangle",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { islandStore.config.showProgressBar },
                        set: { islandStore.config.showProgressBar = $0 }
                    )
                )

                ToggleRow(
                    title: "Quality Badge",
                    subtitle: "Display Hi-Res, Lossless, or stream tier pill",
                    systemImage: "waveform",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { islandStore.config.showQualityBadge },
                        set: { islandStore.config.showQualityBadge = $0 }
                    )
                )

                ToggleRow(
                    title: "Synced Lyric Line",
                    subtitle: "Show active synced lyric line when expanded",
                    systemImage: "quote.bubble",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { islandStore.config.showLyricsSnippet },
                        set: { islandStore.config.showLyricsSnippet = $0 }
                    )
                )

                ToggleRow(
                    title: "Playback Controls",
                    subtitle: "Show Previous, Play/Pause, Next & Favorite controls",
                    systemImage: "play.circle.fill",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { islandStore.config.showControls },
                        set: { islandStore.config.showControls = $0 }
                    )
                )
            }

            rowDivider()

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    let next = !isDynamicIslandPreviewActive
                    LiveActivityManager.shared.togglePreview(isActive: next)
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                        isDynamicIslandPreviewActive = LiveActivityManager.shared.isPreviewActive
                    }
                } label: {
                    Label(
                        isDynamicIslandPreviewActive ? "Stop Dynamic Island Preview" : "Preview Dynamic Island",
                        systemImage: isDynamicIslandPreviewActive ? "stop.circle.fill" : "sparkles"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: isDynamicIslandPreviewActive ? .orange : theme.accent))
                .disabled(!activitiesEnabled && !isDynamicIslandPreviewActive)
                .opacity((!activitiesEnabled && !isDynamicIslandPreviewActive) ? 0.5 : 1.0)

                if isDynamicIslandPreviewActive {
                    Text("Sample Live Activity preview is active on your Dynamic Island and Lock Screen.")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            rowDivider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(activitiesEnabled ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text("System Live Activities")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                    Spacer(minLength: 6)
                    Text(activitiesEnabled ? "Active" : "Unavailable")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(appGroupReady ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text("App Group Widget Sync")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                    Spacer(minLength: 6)
                    Text(appGroupReady ? "Active" : "Unavailable")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                }

                if !activitiesEnabled || !appGroupReady {
                    let message = !activitiesEnabled
                        ? "Turn on Live Activities for this app in iOS Settings to enable Dynamic Island and Lock Screen playback."
                        : "Shared App Group storage is currently unavailable for cross-process widget sync."
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }

            rowDivider()

            widgetDiagnosticsBlock
        }
        .onAppear {
            DynamicIslandPreferencesStore.shared.syncPreferCustomFromDefaults()
            isDynamicIslandPreviewActive = LiveActivityManager.shared.isPreviewActive
        }
        .onChange(of: preferCustomDynamicIsland) { _, _ in
            DynamicIslandPreferencesStore.shared.syncPreferCustomFromDefaults()
        }
    }

    @ViewBuilder
    private var widgetDiagnosticsBlock: some View {
        let _ = bridgeDiagnosticsNonce
        let diag = LivePlaybackStateStore.shared.diagnostics()
        let ageText: String = {
            guard let age = diag.snapshotAgeSeconds else { return "Idle" }
            if age < 60 { return "\(Int(age))s ago" }
            return "\(Int(age / 60))m ago"
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label("Widget Diagnostics", systemImage: "stethoscope")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    bridgeDiagnosticsNonce &+= 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accentOnSurface)
                        .frame(width: 28, height: 28)
                        .background(theme.subtleFill, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh widget diagnostics")
            }

            diagnosticRow(label: "App Group", value: diag.resolvedAppGroup ?? "Unresolved", isHealthy: diag.resolvedAppGroup != nil)
            diagnosticRow(label: "State Snapshot", value: diag.stateFileExists ? "Present (\(ageText))" : "Missing", isHealthy: diag.stateFileExists)
            diagnosticRow(label: "Artwork Cache", value: diag.artworkFileExists ? "Present" : "Missing", isHealthy: diag.artworkFileExists)
            diagnosticRow(
                label: "Bridge Mode",
                value: diag.isUniversalSource
                    ? (diag.tweakBridgeActive ? "Universal (Tweak Active)" : "Universal")
                    : "Direct LastWave",
                isHealthy: !diag.isUniversalSource || diag.tweakBridgeActive
            )
            diagnosticRow(label: "Active Guest", value: diag.activeGuestBundleID ?? "None", isHealthy: diag.activeGuestBundleID != nil)
            diagnosticRow(
                label: "Darwin Notify",
                value: diag.lastDarwinNotifyDate?.formatted(date: .omitted, time: .standard) ?? "None",
                isHealthy: diag.lastDarwinNotifyDate != nil
            )

            if let containerPath = diag.containerPath, !containerPath.isEmpty {
                Text(containerPath)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondaryText.opacity(0.85))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
    }

    private func diagnosticRow(label: String, value: String, isHealthy: Bool) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isHealthy ? Color.green : theme.secondaryText.opacity(0.45))
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var miniPlayerSection: some View {
        let miniStore = MiniPlayerLayoutPreferencesStore.shared
        let config = miniStore.config
        let selected = config.placement
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]

        return settingsSection("Mini-Player Position") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(MiniPlayerPlacement.allCases) { placement in
                    let isSelected = selected == placement
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            miniStore.setPlacement(placement)
                        }
                    } label: {
                        VStack(spacing: 8) {
                            MiniPlayerPlacementPreview(
                                placement: placement,
                                circleEdge: config.circleEdge,
                                circleVerticalFraction: config.circleVerticalFraction,
                                showProgressRing: config.showProgressRing,
                                isSelected: isSelected
                            )

                            Text(placement.displayName)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isSelected ? theme.accentOnSurface : theme.primaryText)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 8)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(isSelected ? theme.accent.opacity(theme.isDark ? 0.18 : 0.12) : theme.subtleFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(isSelected ? theme.accent : theme.hairlineBorder, lineWidth: isSelected ? 1.5 : 0.7)
                                )
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .pressScaleFeedback(scale: 0.96)
                    .accessibilityLabel("\(placement.displayName): \(placement.detail)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            Text(selected.detail)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            rowDivider()

            if selected == .floatingCircle {
                ToggleRow(
                    title: "Progress Ring",
                    subtitle: "Show circular playback progress around the floating bubble",
                    systemImage: "circle.dashed",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { miniStore.config.showProgressRing },
                        set: { miniStore.config.showProgressRing = $0 }
                    )
                )
            }

            if selected == .leadingEdge || selected == .trailingEdge {
                ToggleRow(
                    title: "Compact Side Controls",
                    subtitle: "Include Previous and Next buttons in the side pill",
                    systemImage: "sidebar.right",
                    tint: theme.accent,
                    isOn: Binding(
                        get: { miniStore.config.showSideControls },
                        set: { miniStore.config.showSideControls = $0 }
                    )
                )
            }

            ToggleRow(
                title: "Auto-Collapse on Scroll",
                subtitle: "Tuck playback chrome tighter while scrolling lists",
                systemImage: "arrow.up.and.down.text.horizontal",
                tint: theme.accent,
                isOn: Binding(
                    get: { miniStore.config.autoCollapseOnScroll },
                    set: { miniStore.config.autoCollapseOnScroll = $0 }
                )
            )

            if config != .default {
                rowDivider()
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        miniStore.reset()
                    }
                } label: {
                    HStack {
                        Label("Reset Mini-Player Position", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accentOnSurface)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.98)
            }
        }
    }


    private var remoteDesktopState: (label: String, tint: Color) {
        let remote = RemoteDesktopManager.shared
        if remote.isOnline && remote.isPaired {
            return ("Connected", .green)
        }
        if remote.isPairing || remote.isSearching {
            return ("Connecting…", theme.accentOnSurface)
        }
        if remote.isPaired {
            return ("Offline", theme.secondaryText)
        }
        return ("Not paired", theme.secondaryText)
    }

    private var remoteDesktopSection: some View {
        let state = remoteDesktopState
        return settingsSection("Remote Desktop") {
            Button {
                showRemoteDesktopSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(
                            theme.accent,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remote Desktop")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
                        Text("Pair LastWave Desktop, control playback and sync the queue over LAN")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(state.tint)
                            .frame(width: 7, height: 7)
                        Text(state.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.tint)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.secondaryText.opacity(0.55))
                }
                .frame(minHeight: 44)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.98)
            .accessibilityLabel("Remote Desktop, \(state.label)")
            .accessibilityHint("Opens pairing, remote control and playback sync")

            rowDivider()

            VStack(alignment: .leading, spacing: 8) {
                Text("When both devices have music loaded")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(DesktopPlaybackSyncMode.allCases) { mode in
                        ChoiceChip(
                            title: mode.title,
                            systemImage: mode.symbol,
                            isSelected: syncCoordinator.mode == mode,
                            tint: theme.accent
                        ) {
                            syncCoordinator.setMode(mode)
                        }
                    }
                }
                Text(syncCoordinator.mode.detail)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .padding(.top, 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            rowDivider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Preferred playback output")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(DesktopPlaybackOutput.allCases) { output in
                        ChoiceChip(
                            title: output.title,
                            systemImage: output.symbol,
                            isSelected: syncCoordinator.preferredOutput == output,
                            tint: theme.accent
                        ) {
                            syncCoordinator.setPreferredOutput(output)
                        }
                    }
                }
                Text(syncCoordinator.preferredOutput.detail)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .padding(.top, 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(syncCoordinator.statusText)
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    private var connectionsSection: some View {
        settingsSection("Connections") {
            settingsRow(
                symbol: "person.crop.circle.badge.plus",
                tint: .blue,
                title: "Accounts & Sync",
                subtitle: "YouTube Music, Spotify and streaming sources",
                action: { showAccountsSheet = true }
            )
            .zoomTransitionSource(id: "accounts", in: settingsZoomNS)
            rowDivider()
            settingsRow(
                symbol: "puzzlepiece.fill",
                tint: .purple,
                title: "Addons",
                subtitle: "Hi-Res lossless sources, SponsorBlock and lyrics providers",
                action: { showAddonsSheet = true }
            )
            .zoomTransitionSource(id: "addons", in: settingsZoomNS)
            rowDivider()
            settingsRow(
                symbol: "person.2.fill",
                tint: .green,
                title: "Listen Together",
                subtitle: "Host or join a shared listening session",
                action: { showListenTogetherSheet = true }
            )
            .zoomTransitionSource(id: "jam", in: settingsZoomNS)
        }
    }


    private var audioStudioSection: some View {
        settingsSection("Audio Studio & Addons") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preferred Audio Quality")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    Text(appModel.playback.preferredQuality.displayName)
                        .font(.caption)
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
                            .font(.caption.weight(.bold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(theme.accentOnSurface)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.subtleFill, in: Capsule(style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            }

            Button {
                showEqualizerSheet = true
            } label: {
                Label("Open Studio (15-Band EQ · AutoEQ · DSP)", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
            .zoomTransitionSource(id: "studio", in: settingsZoomNS)

            rowDivider()

            ToggleRow(
                title: "Hi-Res DAC Output",
                subtitle: "Direct bit-perfect processing for external DACs",
                systemImage: "waveform.badge.magnifyingglass",
                tint: theme.accent,
                isOn: Binding(
                    get: { appModel.playback.audioEngine.effects.hiResDacEnabled },
                    set: { enabled in appModel.updateEffects { $0.hiResDacEnabled = enabled } }
                )
            )

            ToggleRow(
                title: "Canvas Video Backgrounds",
                subtitle: "Looping Canvas visuals in the player + iOS 26 Lock Screen",
                systemImage: "video.fill",
                tint: theme.accent,
                isOn: Binding(
                    get: { appModel.playback.canvasState.isEnabled },
                    set: { enabled in appModel.setCanvasEnabled(enabled) }
                )
            )

            ToggleRow(
                title: "Music Haptics",
                subtitle: "Taptic Engine pulse synced to the beat",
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

            ToggleRow(
                title: "Disable on Bluetooth Headphones",
                subtitle: "Pause beat haptics automatically when audio routes over Bluetooth",
                systemImage: "headphones",
                tint: theme.accent,
                isOn: Binding(
                    get: { appModel.playback.hapticsEngine.state.config.disableOnBluetoothHeadphones },
                    set: { disabled in
                        var config = appModel.playback.hapticsEngine.state.config
                        config.disableOnBluetoothHeadphones = disabled
                        appModel.playback.hapticsEngine.updateConfig(config)
                    }
                )
            )

            rowDivider()

            ToggleRow(
                title: "Gapless Playback",
                subtitle: "Preload the next track seamlessly for continuous album transitions",
                systemImage: "infinity",
                tint: theme.accent,
                isOn: Binding(
                    get: { CrossfadeCoordinator.shared.gaplessEnabled },
                    set: { enabled in appModel.playback.setGaplessEnabled(enabled) }
                )
            )

            VStack(alignment: .leading, spacing: 6) {
                let fade = CrossfadeCoordinator.shared.crossfadeSeconds
                HStack {
                    Text("Crossfade Duration")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    Text(fade < 0.5 ? "Off" : String(format: "%.1f s", fade))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(fade < 0.5 ? theme.secondaryText : theme.accentOnSurface)
                    if fade >= 0.5 {
                        Button("Off") {
                            appModel.playback.setCrossfadeSeconds(0)
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(theme.accentOnSurface)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(theme.subtleFill, in: Capsule(style: .continuous))
                    }
                }
                Slider(
                    value: Binding(
                        get: { CrossfadeCoordinator.shared.crossfadeSeconds },
                        set: { value in appModel.playback.setCrossfadeSeconds(value) }
                    ),
                    in: 0...12,
                    step: 0.5
                )
                .tint(theme.accent)
            }
        }
    }


    private var storageSection: some View {
        settingsSection("Storage") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Downloaded Tracks")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    if let storageBytes {
                        Text("\(appModel.downloads.count) tracks stored locally · \(formattedBytes(storageBytes))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                    } else {
                        Text("\(appModel.downloads.count) tracks stored locally")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                    }
                    Text("Canvas video cache · \(formattedBytes(canvasCacheBytes ?? 0))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button {
                    Task { @MainActor in await refreshStorageStats() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 38))
                .accessibilityLabel("Refresh storage usage")
            }

            rowDivider()

            Button {
                Task { @MainActor in
                    await appModel.clearCanvasCache()
                    await refreshStorageStats()
                }
            } label: {
                Label("Clear Canvas Video Cache", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText))

            Text("Spotify Canvas works best when signed in with an sp_dc cookie (falls back to Apple Music Motion automatically). After signing in to Spotify, tap Clear Canvas Video Cache once to re-resolve previously cached tracks. iOS 26+ animates the Lock Screen automatically when Canvas is enabled and Low Power Mode / Reduce Motion are off; iOS 18–25 displays the Canvas keyframe.")
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                appModel.clearArtworkCache()
            } label: {
                Label("Clear Artwork Cache", systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText))

            Button {
                showClearHistoryConfirm = true
            } label: {
                Label("Clear Listening History", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText))

            rowDivider()

            smartCacheControlsBlock
        }
    }

    @ViewBuilder
    private var smartCacheControlsBlock: some View {
        let smartCache = SmartCacheManager.shared

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Offline Cache")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    Text("\(formattedBytes(smartCache.currentCacheBytes)) used of \(smartCacheLimitLabel(smartCache.cacheLimitMB)) limit")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 6)
                HStack(spacing: 5) {
                    Image(systemName: smartCache.isOnWiFi ? "wifi" : "wifi.slash")
                        .font(.system(size: 10, weight: .bold))
                    Text(smartCache.isOnWiFi ? "Wi-Fi" : "Cellular")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(smartCache.isOnWiFi ? .green : theme.secondaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background((smartCache.isOnWiFi ? Color.green.opacity(0.14) : theme.subtleFill), in: Capsule(style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Cache Limit")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SmartCacheManager.supportedLimitsMB, id: \.self) { limitMB in
                            ChoiceChip(
                                title: smartCacheLimitLabel(limitMB),
                                isSelected: smartCache.cacheLimitMB == limitMB,
                                tint: theme.accent
                            ) {
                                smartCache.cacheLimitMB = limitMB
                            }
                        }
                    }
                }
            }

            ToggleRow(
                title: "Wi-Fi Only Pre-Cache",
                subtitle: "Prefetch upcoming queue tracks only on Wi-Fi connections",
                systemImage: "wifi",
                tint: theme.accent,
                isOn: Binding(
                    get: { smartCache.wifiOnlyPreCache },
                    set: { enabled in smartCache.wifiOnlyPreCache = enabled }
                )
            )

            Stepper(
                value: Binding(
                    get: { smartCache.prefetchAheadCount },
                    set: { count in smartCache.prefetchAheadCount = count }
                ),
                in: 0...3
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prefetch Ahead Count")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                    Text(smartCache.prefetchAheadCount == 0 ? "Disabled" : "Up to \(smartCache.prefetchAheadCount) upcoming tracks")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }

            Button {
                Task { @MainActor in
                    guard let cache = appModel.cache else { return }
                    isTrimmingCache = true
                    defer { isTrimmingCache = false }
                    await SmartCacheManager.shared.enforceCacheLimit(cacheStore: cache)
                    await refreshStorageStats()
                    appModel.showToast("Offline cache trimmed")
                }
            } label: {
                Label(isTrimmingCache ? "Trimming Cache…" : "Trim Cache Now", systemImage: "scissors")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
            .disabled(appModel.cache == nil || isTrimmingCache)
            .opacity(appModel.cache == nil ? 0.5 : 1.0)
        }
    }

    private func smartCacheLimitLabel(_ limitMB: Int) -> String {
        if limitMB >= 1024, limitMB % 1024 == 0 {
            return "\(limitMB / 1024) GB"
        }
        return "\(limitMB) MB"
    }

    @MainActor
    private func refreshStorageStats() async {
        storageBytes = await appModel.downloadStorageBytes()
        canvasCacheBytes = await CanvasMediaManager.shared.videoCacheStorageBytes()
        if let cache = appModel.cache {
            await SmartCacheManager.shared.refreshStorageUsage(cacheStore: cache)
        }
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }


    private var backupSection: some View {
        settingsSection("Backup & Restore") {
            settingsRow(
                symbol: "square.and.arrow.up",
                tint: .blue,
                title: "Export Backup",
                subtitle: "Save audio settings, favorites and playlists as a JSON file",
                action: exportBackup
            )
            rowDivider()
            settingsRow(
                symbol: "square.and.arrow.down",
                tint: .green,
                title: "Import Backup",
                subtitle: "Restore settings, favorites and playlists from a LastWave backup",
                action: { showBackupImporter = true }
            )
            if theme.uiStyle == .waves {
                rowDivider()
                settingsRow(
                    symbol: "tray.and.arrow.down",
                    tint: .orange,
                    title: "Import Google Takeout",
                    subtitle: "Import YouTube Music watch-history.json into listening history",
                    action: { showTakeoutImporter = true }
                )
            }
        }
        .googleTakeoutImporter(isPresented: $showTakeoutImporter)
    }

    private var backupFilename: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "LastWave-Backup-\(formatter.string(from: Date()))"
    }

    private func exportBackup() {
        guard let data = appModel.exportBackupData() else {
            backupAlertMessage = "Could not create backup data."
            return
        }
        backupDocument = BackupFileDocument(data: data)
        showBackupExporter = true
    }


    private var aboutSection: some View {
        SurfaceCard(cornerRadius: 24, padding: 18) {
            VStack(alignment: .center, spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(theme.accentOnSurface)

                Text("LastWave iOS")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(theme.primaryText)

                Text("Version 1.0.0 · 100% Pure Swift 6 & SwiftUI")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.secondaryText)

                Text("Lossless Hi-Fi · Music Haptics · Synced Lyrics · Remote Desktop")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(theme.secondaryText.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct MiniPlayerPlacementPreview: View {
    let placement: MiniPlayerPlacement
    let circleEdge: MiniPlayerEdge
    let circleVerticalFraction: Double
    let showProgressRing: Bool
    let isSelected: Bool

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let activeTint = isSelected ? theme.accent : theme.primaryText.opacity(0.70)
        let phoneFill = theme.isDark ? Color(hex: 0x101014) : Color(hex: 0xFFFFFF)

        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(phoneFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.hairline, lineWidth: 1.0)
                )

            VStack(spacing: 0) {
                Capsule(style: .continuous)
                    .fill(theme.secondaryText.opacity(0.45))
                    .frame(width: 12, height: 3)
                    .padding(.top, 4)

                Spacer(minLength: 0)

                if placement == .bottom {
                    Capsule(style: .continuous)
                        .fill(activeTint)
                        .frame(width: 24, height: 5)
                        .padding(.bottom, 3)
                }

                Capsule(style: .continuous)
                    .fill(theme.secondaryText.opacity(0.28))
                    .frame(width: 22, height: 3)
                    .padding(.bottom, 4)
            }

            if placement == .leadingEdge {
                HStack {
                    Capsule(style: .continuous)
                        .fill(activeTint)
                        .frame(width: 5, height: 16)
                        .padding(.leading, 3)
                        .offset(y: 3)
                    Spacer(minLength: 0)
                }
            } else if placement == .trailingEdge {
                HStack {
                    Spacer(minLength: 0)
                    Capsule(style: .continuous)
                        .fill(activeTint)
                        .frame(width: 5, height: 16)
                        .padding(.trailing, 3)
                        .offset(y: 3)
                }
            } else if placement == .floatingCircle {
                let yOffset = -12.0 + circleVerticalFraction * 24.0
                HStack {
                    if circleEdge == .trailing { Spacer(minLength: 0) }
                    ZStack {
                        if showProgressRing {
                            Circle()
                                .stroke(activeTint.opacity(0.45), lineWidth: 1.4)
                                .frame(width: 11, height: 11)
                        }
                        Circle()
                            .fill(activeTint)
                            .frame(width: 7, height: 7)
                    }
                    .padding(.horizontal, 4)
                    .offset(y: yOffset)
                    if circleEdge == .leading { Spacer(minLength: 0) }
                }
            }
        }
        .frame(width: 36, height: 60)
    }
}