import SwiftUI

// MARK: - Onboarding Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case device
    case services
    case ready

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .device: return "Display"
        case .services: return "Services"
        case .ready: return "Ready"
        }
    }
}

/// First-launch Liquid Glass onboarding (also reused in Settings → Display & Onboarding).
struct OnboardingView: View {
    var embedded: Bool = false
    var onFinish: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layoutPrefs
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var step: OnboardingStep
    @State private var showYouTubeFields = false
    @State private var showSpotifyFields = false
    @State private var isWorking = false
    @State private var localError: String?

    init(embedded: Bool = false, onFinish: (() -> Void)? = nil, onCancel: (() -> Void)? = nil) {
        self.embedded = embedded
        self.onFinish = onFinish
        self.onCancel = onCancel
        _step = State(initialValue: embedded ? .device : .welcome)
    }

    private var steps: [OnboardingStep] {
        embedded ? [.device, .services, .ready] : OnboardingStep.allCases
    }

    private var stepIndex: Int {
        steps.firstIndex(of: step) ?? 0
    }

    var body: some View {
        ZStack {
            AppBackdrop()
            decorativeOrbs

            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        stepContent
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                footer
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .onAppear {
            if embedded && step == .welcome { step = .device }
        }
    }

    private var decorativeOrbs: some View {
        GeometryReader { proxy in
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.28))
                    .frame(width: proxy.size.width * 0.7)
                    .blur(radius: 90)
                    .offset(x: -proxy.size.width * 0.25, y: -proxy.size.height * 0.30)
                Circle()
                    .fill(theme.accentSecondary.opacity(0.24))
                    .frame(width: proxy.size.width * 0.65)
                    .blur(radius: 100)
                    .offset(x: proxy.size.width * 0.30, y: proxy.size.height * 0.28)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 12) {
            if embedded {
                Button {
                    if stepIndex > 0 {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { step = steps[stepIndex - 1] }
                    } else {
                        (onCancel ?? onFinish)?()
                    }
                } label: {
                    Image(systemName: stepIndex > 0 ? "chevron.left" : "xmark")
                        .font(.system(size: 14, weight: .bold))
                }
                .buttonStyle(GlassIconButtonStyle(size: 38))
                .accessibilityLabel(stepIndex > 0 ? "Previous step" : "Close")
                Text("Device & Display")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(theme.accent)
                    Text("LastWave")
                        .font(.system(.headline, design: .rounded, weight: .heavy))
                        .foregroundStyle(theme.primaryText)
                }
            }
            Spacer()
            if !embedded {
                Text("\(stepIndex + 1) / \(steps.count)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassCapsule(tint: theme.accent, intensity: 0.5)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)

        // Progress segments
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, _ in
                Capsule()
                    .fill(index <= stepIndex ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.white.opacity(0.16)))
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    // MARK: Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome:
            welcomeStep
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        case .device:
            deviceStep
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        case .services:
            servicesStep
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        case .ready:
            readyStep
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        }
    }

    // MARK: Welcome

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary, theme.palette.tertiary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 112, height: 112)
                        .shadow(color: theme.accent.opacity(0.55), radius: 28, x: 0, y: 12)
                    Image(systemName: "waveform.path")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(.white)
                    LiquidSheenOverlay(intensity: 1.0, cornerRadius: 56)
                        .frame(width: 112, height: 112)
                        .clipShape(Circle())
                }
                .padding(.top, 18)

                Text("LastWave")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                    .foregroundStyle(theme.primaryText)
                Text("Your music, in Liquid Glass.")
                    .font(.system(.title3, design: .rounded, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity)

            LiquidGlassCard(cornerRadius: 28, padding: 18, animated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    featureRow(symbol: "iphone.gen3", title: "Device-aware layout", detail: "Pick your iPhone or iPad and watch spacing adapt live.")
                    featureRow(symbol: "waveform.badge.magnifyingglass", title: "Hi-Res lossless addons", detail: "Up to 24-bit / 192 kHz FLAC with SponsorBlock & lyrics providers.")
                    featureRow(symbol: "waveform.path.ecg", title: "Music Haptics", detail: "Feel bass, drums and vocals through CoreHaptics + vDSP.")
                    featureRow(symbol: "sparkles.rectangle.stack", title: "Canvas & widgets", detail: "Looping Canvas video, Lock Screen lyrics and Home Screen controls.")
                }
            }

            Button {
                advance()
            } label: {
                Label("Get Started", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(ProminentGlassButtonStyle())
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.accent.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text(detail)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Device & Display

    private var deviceStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(embedded ? "Device, Ratio & Density" : "Tune LastWave to your screen")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("Choose a device frame, aspect ratio and UI density. Everything previews live and applies instantly.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
            }

            livePreview
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 10) {
                Text("Device")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(DeviceModelPreset.allCases) { device in
                            deviceCard(device)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Screen Aspect Ratio")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                FlowLayout(spacing: 8) {
                    ForEach(AspectRatioPreset.allCases) { ratio in
                        GlassChip(
                            title: ratio == .automatic ? "Auto · \(layoutPrefs.devicePreset.subtitle.components(separatedBy: " · ").last ?? "")" : ratio.label,
                            systemImage: ratio == .automatic ? "wand.and.stars" : "rectangle.dashed",
                            isSelected: layoutPrefs.aspectPreset == ratio,
                            tint: theme.accent
                        ) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                layoutPrefs.aspectPreset = ratio
                                layoutPrefs.apply(to: devicePrefs)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("UI Density Scale")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                HStack(spacing: 10) {
                    ForEach(DensityPreset.allCases) { density in
                        densityCard(density)
                    }
                }
            }

            LiquidGlassCard(cornerRadius: 22, padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Live layout metrics", systemImage: "ruler")
                            .font(.system(.footnote, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        StatusBadge(text: layoutPrefs.effectiveBucket.rawValue.capitalized, symbol: "rectangle.inset.filled", tint: theme.accent)
                    }
                    let m = layoutPrefs.metrics
                    HStack(spacing: 14) {
                        metricPill(icon: "arrow.left.and.right", text: "Padding \(Int(m.screenPadding))pt")
                        metricPill(icon: "rectangle.bottomthird.inset.filled", text: "Mini \(Int(m.miniPlayerHeight))pt")
                        metricPill(icon: "photo", text: "Art \(Int(m.heroArtworkSize))pt")
                        metricPill(icon: "square.grid.2x2", text: "\(m.gridColumns) cols")
                    }
                }
            }
        }
    }

    private var livePreview: some View {
        let m = layoutPrefs.metrics
        return VStack(spacing: 10) {
            DeviceBezelFrame(device: layoutPrefs.devicePreset, ratio: layoutPrefs.effectiveRatio, isTablet: layoutPrefs.effectiveBucket == .tablet) {
                MiniatureAppPreview(metrics: m, accent: theme.accent, accentSecondary: theme.accentSecondary, isLight: theme.colorScheme == .light)
            }
            .frame(width: previewWidth, height: previewWidth / layoutPrefs.effectiveRatio)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: layoutPrefs.effectiveRatio)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: layoutPrefs.devicePreset)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: layoutPrefs.density)

            Text("\(layoutPrefs.devicePreset.title) · \(ratioLabel) · \(layoutPrefs.density.label)")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var previewWidth: CGFloat {
        // Keep tall 19.5:9 frames fitting inside the visible step height.
        min(210, 330 * layoutPrefs.effectiveRatio)
    }

    private var ratioLabel: String {
        let ratio = layoutPrefs.effectiveRatio
        return layoutPrefs.aspectPreset == .automatic ? String(format: "%.2f:1", ratio) : (layoutPrefs.aspectPreset.label)
    }

    private func deviceCard(_ device: DeviceModelPreset) -> some View {
        let selected = layoutPrefs.devicePreset == device
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                layoutPrefs.devicePreset = device
                layoutPrefs.apply(to: devicePrefs)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: device.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(selected ? .white : theme.accent)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white)
                    }
                }
                Text(device.title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(selected ? .white : theme.primaryText)
                    .lineLimit(1)
                Text(device.subtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(selected ? Color.white.opacity(0.82) : theme.secondaryText)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(width: 158, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(selected ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(theme.mode == .light ? Color.white.opacity(0.5) : Color.white.opacity(0.07)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.35) : theme.hairline, lineWidth: 0.8)
                    )
            }
            .shadow(color: selected ? theme.accent.opacity(0.35) : .clear, radius: 14, x: 0, y: 8)
            .scaleEffect(selected ? 1.0 : 0.97)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(device.title), \(device.subtitle)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func densityCard(_ density: DensityPreset) -> some View {
        let selected = layoutPrefs.density == density
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                layoutPrefs.density = density
                layoutPrefs.apply(to: devicePrefs)
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: density.symbol)
                    .font(.system(size: 15, weight: .bold))
                Text(density.label)
                    .font(.system(.caption, design: .rounded, weight: .bold))
            }
            .foregroundStyle(selected ? .white : theme.primaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(theme.mode == .light ? Color.white.opacity(0.5) : Color.white.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? Color.white.opacity(0.3) : theme.hairline, lineWidth: 0.7))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func metricPill(icon: String, text: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accent)
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Services

    private func binding(_ keyPath: ReferenceWritableKeyPath<LastWaveAppModel, String>) -> Binding<String> {
        Binding(
            get: { appModel[keyPath: keyPath] },
            set: { appModel[keyPath: keyPath] = $0 }
        )
    }

    private var servicesStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Connect your music")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("Bring your library from YouTube Music or Spotify, then dial in addons and haptics. You can change all of this later in Settings.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
            }

            serviceCardYouTube
            serviceCardSpotify

            LiquidGlassCard(cornerRadius: 26, padding: 16, animated: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Audio & Addons")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)

                    GlassToggleRow(
                        title: "Lossless Hi-Res Addons",
                        subtitle: "Race lossless FLAC providers up to 24-bit / 192 kHz",
                        systemImage: "waveform.badge.plus",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { appModel.playback.addonsState.raceModeEnabled },
                            set: { appModel.playback.addonsState.raceModeEnabled = $0 }
                        )
                    )
                    Divider().overlay(theme.hairline)
                    GlassToggleRow(
                        title: "SponsorBlock",
                        subtitle: "Skip non-music sections automatically",
                        systemImage: "forward.end.fill",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { appModel.playback.addonsState.sponsorBlockEnabled },
                            set: { appModel.playback.addonsState.sponsorBlockEnabled = $0 }
                        )
                    )
                }
            }

            hapticsCard

            if let error = localError ?? appModel.playback.authState.lastSyncError {
                ErrorBanner(message: error)
            }
        }
    }

    private var serviceCardYouTube: some View {
        let connected = appModel.playback.authState.youtubeAccount != nil
        return LiquidGlassCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.red.opacity(0.85))
                            .frame(width: 42, height: 42)
                        Image(systemName: "play.fill")
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("YouTube Music")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(connected ? "Connected · two-way library sync" : "Search, Quick Picks, Moods & synced library")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer(minLength: 6)
                    if connected {
                        StatusBadge(text: "Connected", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }
                if !connected {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showYouTubeFields.toggle() }
                    } label: {
                        Label(showYouTubeFields ? "Hide sign-in" : "Connect YouTube Music", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: Color.red, prominent: showYouTubeFields))
                    if showYouTubeFields {
                        VStack(spacing: 10) {
                            GlassInputField(title: "Cookie header", placeholder: "SAPISID=…; __Secure-3PAPISID=…; SID=…", isSecure: true, text: binding(\.ytCookieInput))
                            GlassInputField(title: "Auth user index", placeholder: "0", text: binding(\.ytAuthUserInput))
                            Button {
                                Task {
                                    localError = nil
                                    await appModel.connectYouTubeMusic()
                                    if appModel.playback.authState.youtubeAccount != nil { showYouTubeFields = false }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if appModel.playback.authState.isSyncing { ProgressView().tint(.white) }
                                    Text(appModel.playback.authState.isSyncing ? "Connecting…" : "Sign In & Sync Library")
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                            .disabled(appModel.playback.authState.isSyncing)
                        }
                    }
                } else {
                    Button {
                        Task { await appModel.syncYouTubeMusic() }
                    } label: {
                        Label("Sync Library & History", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                }
            }
        }
    }

    private var serviceCardSpotify: some View {
        let connected = appModel.playback.authState.spotifyAccount != nil
        return LiquidGlassCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.green.opacity(0.85))
                            .frame(width: 42, height: 42)
                        Image(systemName: "waveform")
                            .foregroundStyle(.black)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Spotify")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(connected ? "Connected · imported playlists & Canvas" : "Import Liked Songs, playlists & Canvas")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer(minLength: 6)
                    if connected {
                        StatusBadge(text: "Connected", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }
                if !connected {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showSpotifyFields.toggle() }
                    } label: {
                        Label(showSpotifyFields ? "Hide sign-in" : "Connect Spotify", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: Color.green, prominent: showSpotifyFields))
                    if showSpotifyFields {
                        VStack(spacing: 10) {
                            GlassInputField(title: "Client ID (for OAuth PKCE)", placeholder: "Spotify Developer Client ID", text: binding(\.spotifyClientId))
                            Button {
                                Task {
                                    localError = nil
                                    isWorking = true
                                    await appModel.connectSpotifyWithPKCE()
                                    isWorking = false
                                    if appModel.playback.authState.spotifyAccount != nil { showSpotifyFields = false }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if isWorking { ProgressView().tint(.white) }
                                    Text(isWorking ? "Waiting for Spotify…" : "Sign In with PKCE")
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                            .disabled(isWorking)

                            HStack {
                                Rectangle().fill(theme.hairline).frame(height: 0.6)
                                Text("or import a token")
                                    .font(.system(.caption2, design: .rounded))
                                    .foregroundStyle(theme.secondaryText)
                                Rectangle().fill(theme.hairline).frame(height: 0.6)
                            }
                            GlassInputField(title: "Bearer token or sp_dc cookie", placeholder: "BQB… or sp_dc=…", isSecure: true, text: binding(\.spotifyTokenInput))
                            Button {
                                Task {
                                    localError = nil
                                    isWorking = true
                                    await appModel.importSpotifyToken()
                                    isWorking = false
                                    if appModel.playback.authState.spotifyAccount != nil { showSpotifyFields = false }
                                }
                            } label: {
                                Text("Import Session & Sync")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                            .disabled(isWorking)
                        }
                    }
                } else {
                    Button {
                        Task { await appModel.syncSpotifyContent() }
                    } label: {
                        Label("Sync Liked Songs & Playlists", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                }
            }
        }
    }

    private var hapticsCard: some View {
        let haptics = appModel.playback.hapticsEngine
        let enabled = Binding<Bool>(
            get: { haptics.state.config.enabled },
            set: { newValue in
                var config = haptics.state.config
                config.enabled = newValue
                haptics.updateConfig(config)
                if newValue { haptics.triggerPreviewPulse() }
            }
        )
        let preset = Binding<MusicHapticsPreset>(
            get: { haptics.state.config.preset },
            set: { newValue in
                var config = haptics.state.config
                config.preset = newValue
                haptics.updateConfig(config)
            }
        )
        return LiquidGlassCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("Music Haptics")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    if haptics.state.isHardwareSupported {
                        StatusBadge(text: "Taptic Ready", symbol: "iphone.radiowaves.left.and.right", tint: theme.accent)
                    } else {
                        StatusBadge(text: "Unavailable", symbol: "exclamationmark.circle", tint: .orange)
                    }
                }
                GlassToggleRow(
                    title: "Feel the music",
                    subtitle: "CoreHaptics + FFT beat detection, with Taptic fallback",
                    systemImage: "waveform",
                    tint: theme.accent,
                    isOn: enabled
                )
                HStack(spacing: 8) {
                    ForEach(MusicHapticsPreset.allCases, id: \.self) { item in
                        GlassChip(title: item.label, systemImage: item == .subtle ? "wind" : (item == .balanced ? "equal" : "bolt.fill"), isSelected: preset.wrappedValue == item, tint: theme.accent) {
                            preset.wrappedValue = item
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        haptics.triggerPreviewPulse()
                    } label: {
                        Label("Preview", systemImage: "play.fill")
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
                }
            }
        }
    }

    // MARK: Ready

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("You're all set")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("LastWave is tuned to your device. Pick a look and jump in.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
            }

            LiquidGlassCard(cornerRadius: 26, padding: 16, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    summaryRow(icon: "iphone.gen3", title: "Device", value: layoutPrefs.devicePreset.title)
                    summaryRow(icon: "rectangle.dashed", title: "Aspect ratio", value: ratioLabel)
                    summaryRow(icon: "arrow.up.left.and.arrow.down.right", title: "Density", value: "\(layoutPrefs.density.label) · \(Int(layoutPrefs.density.scale * 100))%")
                    summaryRow(icon: "waveform.badge.plus", title: "Lossless addons", value: appModel.playback.addonsState.raceModeEnabled ? "Hi-Res up to 24-bit / 192 kHz" : "Off")
                    summaryRow(icon: "forward.end.fill", title: "SponsorBlock", value: appModel.playback.addonsState.sponsorBlockEnabled ? "Auto-skip on" : "Off")
                    summaryRow(icon: "waveform.path.ecg", title: "Music Haptics", value: appModel.playback.hapticsEngine.state.config.enabled ? "\(appModel.playback.hapticsEngine.state.config.preset.label) preset" : "Off")
                    summaryRow(icon: "person.2.wave.2", title: "Accounts", value: accountSummary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Appearance")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                HStack(spacing: 10) {
                    ForEach(ThemeMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { theme.mode = mode }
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
                                    .fill(theme.mode == mode ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.white.opacity(theme.colorScheme == .light ? 0.5 : 0.07)))
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.mode == mode ? Color.white.opacity(0.3) : theme.hairline, lineWidth: 0.7))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(LastWavePalette.allCases) { palette in
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) { theme.palette = palette }
                            } label: {
                                Circle()
                                    .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 34, height: 34)
                                    .overlay(Circle().strokeBorder(.white.opacity(theme.palette == palette ? 0.95 : 0.2), lineWidth: theme.palette == palette ? 2.5 : 1))
                                    .scaleEffect(theme.palette == palette ? 1.08 : 1.0)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(palette.name)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                Text("Palette: \(theme.palette.name)")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
            }

            Button {
                finishOnboarding()
            } label: {
                Label(embedded ? "Apply Display Settings" : "Enter LastWave", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(ProminentGlassButtonStyle())
        }
    }

    private var accountSummary: String {
        var parts: [String] = []
        if appModel.playback.authState.youtubeAccount != nil { parts.append("YouTube Music") }
        if appModel.playback.authState.spotifyAccount != nil { parts.append("Spotify") }
        return parts.isEmpty ? "Guest mode · add later" : parts.joined(separator: " · ")
    }

    private func summaryRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(theme.accent.opacity(0.15)))
            Text(title)
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 12) {
            if stepIndex > 0 {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                        step = steps[stepIndex - 1]
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                }
                .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent))
            }
            if step != .welcome && step != .ready {
                Button {
                    advance()
                } label: {
                    HStack(spacing: 8) {
                        Text("Continue")
                        Image(systemName: "arrow.right")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                }
                .buttonStyle(ProminentGlassButtonStyle())
            } else if step == .ready && embedded {
                Button {
                    finishOnboarding()
                } label: {
                    Label("Apply Settings", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(ProminentGlassButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: [Color.clear, (theme.mode == .light ? Color.white : Color.black).opacity(0.35)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    // MARK: Actions

    private func advance() {
        guard let idx = steps.firstIndex(of: step) else { return }
        if idx + 1 < steps.count {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                step = steps[idx + 1]
            }
        }
    }

    private func finishOnboarding() {
        layoutPrefs.apply(to: devicePrefs)
        devicePrefs.markOnboardingComplete()
        appModel.showToast("Layout applied · \(layoutPrefs.devicePreset.title) · \(layoutPrefs.density.label)")
        if let onFinish {
            onFinish()
        }
    }
}

// MARK: - Prominent Glass Button Style

struct ProminentGlassButtonStyle: ButtonStyle {
    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .background(
                ZStack {
                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RefractiveGlassSheet(cornerRadius: 999, strength: 10, animated: false, opacity: 0.45)
                        .clipShape(Capsule(style: .continuous))
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.38), lineWidth: 0.9)
                }
            )
            .clipShape(Capsule(style: .continuous))
            .shadow(color: theme.accent.opacity(scheme == .light ? 0.32 : 0.48), radius: configuration.isPressed ? 8 : 18, x: 0, y: configuration.isPressed ? 4 : 10)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

// MARK: - Device Bezel Frame & Miniature Live Preview

struct DeviceBezelFrame<Content: View>: View {
    let device: DeviceModelPreset
    let ratio: CGFloat
    let isTablet: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let corner = isTablet ? w * 0.055 : (device == .seCompact ? w * 0.09 : w * 0.145)
            let bezel = isTablet ? max(5, w * 0.035) : max(4, w * 0.045)
            let innerW = max(w - bezel * 2, 1)
            let innerH = max(h - bezel * 2, 1)

            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A3F4B), Color(hex: 0x12141A), Color(hex: 0x2B2F3A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 14)

                content()
                    .frame(width: innerW, height: innerH)
                    .clipShape(RoundedRectangle(cornerRadius: max(corner - bezel, 6), style: .continuous))
                    .overlay(alignment: .top) {
                        if device != .seCompact && !isTablet {
                            Capsule()
                                .fill(Color.black)
                                .frame(width: innerW * 0.27, height: max(6, innerH * 0.032))
                                .padding(.top, max(4, innerH * 0.014))
                        } else if isTablet {
                            Circle()
                                .fill(Color.black.opacity(0.75))
                                .frame(width: 4, height: 4)
                                .padding(.top, 5)
                        }
                    }
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
    }
}

/// Miniature rendering of the LastWave UI that reacts live to density + aspect changes.
struct MiniatureAppPreview: View {
    let metrics: LayoutMetrics
    let accent: Color
    let accentSecondary: Color
    let isLight: Bool

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let scale = metrics.densityScale
            let pad = max(8, 13 * scale)
            let miniH = max(20, (metrics.miniPlayerHeight / 62) * 25)
            let artSize = min(w * 0.62 * scale, h * 0.36)

            ZStack {
                LinearGradient(
                    colors: isLight
                        ? [Color(hex: 0xF3F5FF), Color(hex: 0xE6EBFF), accent.opacity(0.35)]
                        : [Color(hex: 0x070910), Color(hex: 0x101528), accent.opacity(0.45)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                VStack(alignment: .leading, spacing: max(5, 8 * scale)) {
                    // Status bar
                    HStack {
                        Text("9:41")
                            .font(.system(size: max(6, 7 * scale), weight: .bold, design: .rounded))
                        Spacer()
                        HStack(spacing: 3) {
                            Image(systemName: "cellularbars")
                            Image(systemName: "wifi")
                            Image(systemName: "battery.75percent")
                        }
                        .font(.system(size: max(5, 6 * scale), weight: .semibold))
                    }
                    .foregroundStyle(isLight ? Color.black.opacity(0.7) : Color.white.opacity(0.8))
                    .padding(.top, h * 0.055)

                    // Header
                    HStack(spacing: 4) {
                        Circle()
                            .fill(LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: max(10, 12 * scale), height: max(10, 12 * scale))
                        Text("LastWave")
                            .font(.system(size: max(8, 10 * scale), weight: .heavy, design: .rounded))
                            .foregroundStyle(isLight ? Color(hex: 0x0B1020) : .white)
                        Spacer()
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: max(9, 11 * scale)))
                            .foregroundStyle(isLight ? Color.black.opacity(0.5) : Color.white.opacity(0.65))
                    }

                    // Hero artwork
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: max(8, 12 * scale), style: .continuous)
                            .fill(LinearGradient(colors: [accent, accentSecondary, accent.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: artSize)
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "waveform")
                                    .font(.system(size: max(14, 20 * scale), weight: .bold))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .padding(8)
                            }
                            .overlay(alignment: .bottomLeading) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Liquid Hi-Fi")
                                        .font(.system(size: max(7, 9 * scale), weight: .heavy, design: .rounded))
                                    Text("Lossless · 24-bit / 192 kHz")
                                        .font(.system(size: max(5, 6.5 * scale), weight: .semibold, design: .rounded))
                                        .opacity(0.85)
                                }
                                .foregroundStyle(.white)
                                .padding(8)
                            }
                    }

                    // Grid of cards
                    HStack(spacing: 6) {
                        ForEach(0..<metrics.gridColumns, id: \.self) { idx in
                            VStack(alignment: .leading, spacing: 3) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(LinearGradient(colors: [accent.opacity(0.85 - Double(idx) * 0.12), accentSecondary.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(height: max(22, artSize * 0.42 * scale))
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(isLight ? Color.black.opacity(0.25) : Color.white.opacity(0.35))
                                    .frame(width: w * 0.22, height: max(3, 3.5 * scale))
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.16))
                                    .frame(width: w * 0.15, height: max(2.5, 3 * scale))
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    // Floating glass mini-player (height + artwork follow density)
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: max(16, miniH * 0.62), height: max(16, miniH * 0.62))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Midnight Drive")
                                .font(.system(size: max(6, 7.5 * scale), weight: .bold, design: .rounded))
                            Text("LastWave Radio")
                                .font(.system(size: max(5, 6 * scale), weight: .medium, design: .rounded))
                                .opacity(0.7)
                        }
                        .foregroundStyle(isLight ? Color(hex: 0x0B1020) : .white)
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill")
                            .font(.system(size: max(8, 9 * scale), weight: .bold))
                            .foregroundStyle(isLight ? Color(hex: 0x0B1020) : .white)
                        Image(systemName: "forward.fill")
                            .font(.system(size: max(8, 9 * scale), weight: .bold))
                            .foregroundStyle(isLight ? Color(hex: 0x0B1020) : .white)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: miniH)
                    .background(
                        RoundedRectangle(cornerRadius: miniH / 2, style: .continuous)
                            .fill(isLight ? Color.white.opacity(0.62) : Color.white.opacity(0.16))
                            .overlay(RoundedRectangle(cornerRadius: miniH / 2, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 0.7))
                    )
                }
                .padding(.horizontal, pad)
                .padding(.bottom, max(8, 11 * scale))
            }
        }
    }
}
