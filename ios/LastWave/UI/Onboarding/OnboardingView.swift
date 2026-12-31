import SwiftUI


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

struct OnboardingView: View {
    var embedded: Bool = false
    var onFinish: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layoutPrefs
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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



    @ViewBuilder
    private var header: some View {
        HStack(spacing: 12) {
            if embedded {
                Button {
                    if stepIndex > 0 {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) { step = steps[stepIndex - 1] }
                    } else {
                        (onCancel ?? onFinish)?()
                    }
                } label: {
                    Image(systemName: stepIndex > 0 ? "chevron.left" : "xmark")
                        .font(.system(size: 14, weight: .bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 40))
                .accessibilityLabel(stepIndex > 0 ? "Previous step" : "Close")
                Text("Device & Display")
                    .font(.system(.headline, weight: .bold))
                    .foregroundStyle(theme.primaryText)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(theme.accentOnBackground)
                    Text("LastWave")
                        .font(.system(.headline, weight: .heavy))
                        .foregroundStyle(theme.primaryText)
                }
            }
            Spacer()
            if !embedded {
                Text("\(stepIndex + 1) / \(steps.count)")
                    .font(.system(.caption, weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .capsuleSurface(tint: theme.accent, intensity: 0.5)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)

        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, _ in
                Capsule()
                    .fill(index <= stepIndex ? theme.accent : theme.subtleFill)
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }


    @ViewBuilder
    private var stepContent: some View {
        let stepTransition: AnyTransition = reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
        switch step {
        case .welcome:
            welcomeStep.transition(stepTransition)
        case .device:
            deviceStep.transition(stepTransition)
        case .services:
            servicesStep.transition(stepTransition)
        case .ready:
            readyStep.transition(stepTransition)
        }
    }


    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 96, height: 96)
                    Image(systemName: "waveform.path")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(theme.accent.contrastingForeground)
                }
                .padding(.top, 18)

                Text("LastWave")
                    .font(.system(size: 42, weight: .heavy))
                    .foregroundStyle(theme.primaryText)
                Text("Your music, beautifully.")
                    .font(.system(.title3, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity)

            SurfaceCard(cornerRadius: 28, padding: 18, animated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    featureRow(symbol: "iphone.gen3", title: "Device-aware layout", detail: "Pick your iPhone or iPad and watch spacing adapt live.")
                    featureRow(symbol: "waveform.badge.magnifyingglass", title: "Hi-Res lossless addons", detail: "Up to 24-bit / 192 kHz FLAC with SponsorBlock & lyrics providers.")
                    featureRow(symbol: "waveform.path.ecg", title: "Music Haptics", detail: "Feel bass, drums and vocals through CoreHaptics + vDSP.")
                    featureRow(symbol: "rectangle.stack", title: "Canvas & widgets", detail: "Looping Canvas video, Lock Screen lyrics and Home Screen controls.")
                }
            }

            uiStylePickerSection

            if theme.uiStyle == .waves {
                SurfaceCard(cornerRadius: 24, padding: 16, animated: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.accentOnSurface)
                            Text("Your Name (Optional)")
                                .font(.system(.subheadline, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                            Spacer()
                            if !appModel.userDisplayName.isEmpty {
                                Button {
                                    appModel.setUserDisplayName("")
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(theme.secondaryText)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear name")
                            }
                        }

                        TextField(
                            "First name for Waves Home greeting",
                            text: Binding(
                                get: { appModel.userDisplayName },
                                set: { appModel.setUserDisplayName($0) }
                            )
                        )
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .font(.system(.body))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(theme.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.7)
                                )
                        )
                    }
                }

                genrePosterPickerSection

                welcomePreviewBanner
            }

            Button {
                advance()
            } label: {
                Label("Get Started", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(ProminentButtonStyle())
        }
    }

    private struct OnboardingGenrePoster: Identifiable {
        let name: String
        let symbol: String
        let startHex: UInt32
        let endHex: UInt32
        var id: String { name }
    }

    private var onboardingGenres: [OnboardingGenrePoster] {
        [
            OnboardingGenrePoster(name: "Lo-Fi", symbol: "moon.stars.fill", startHex: 0x3A2D7C, endHex: 0x6B4ED6),
            OnboardingGenrePoster(name: "Pop", symbol: "sparkles", startHex: 0xD93B6A, endHex: 0xF27C4E),
            OnboardingGenrePoster(name: "Hip-Hop", symbol: "headphones", startHex: 0xB8621B, endHex: 0xE29E26),
            OnboardingGenrePoster(name: "Indie", symbol: "guitars.fill", startHex: 0x1E6F78, endHex: 0x3BA69C),
            OnboardingGenrePoster(name: "Electronic", symbol: "waveform", startHex: 0x1D5CE6, endHex: 0x45B4F5),
            OnboardingGenrePoster(name: "Jazz", symbol: "music.note", startHex: 0x5C3317, endHex: 0xB46C34),
            OnboardingGenrePoster(name: "R&B", symbol: "heart.fill", startHex: 0x7A1C4B, endHex: 0xC6437D),
            OnboardingGenrePoster(name: "Classical", symbol: "pianokeys", startHex: 0x2F3B52, endHex: 0x5D6E8D)
        ]
    }

    private var genrePosterPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sound Posters (Optional)")
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                Spacer()
                if !appModel.preferredGenres.isEmpty {
                    Text("\(appModel.preferredGenres.count) picked")
                        .font(.system(.caption2, weight: .bold))
                        .foregroundStyle(theme.accentOnSurface)
                }
            }

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(onboardingGenres) { item in
                        let selected = appModel.preferredGenres.contains(item.name)
                        Button {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                                appModel.togglePreferredGenre(item.name)
                            }
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(hex: item.startHex), Color(hex: item.endHex)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack {
                                        Image(systemName: item.symbol)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.92))
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    Spacer()
                                    Text(item.name)
                                        .font(.system(.caption, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .padding(10)
                            }
                            .frame(width: 96, height: 86)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(selected ? .white : .white.opacity(0.16), lineWidth: selected ? 2.2 : 0.7)
                            )
                        }
                        .pressScaleFeedback(scale: 0.95)
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var welcomePreviewBanner: some View {
        SurfaceCard(cornerRadius: 24, padding: 14) {
            HStack(spacing: 14) {
                DeviceBezelFrame(
                    device: layoutPrefs.devicePreset,
                    ratio: layoutPrefs.portraitAspectRatio,
                    isTablet: layoutPrefs.effectiveBucket == .tablet
                ) {
                    MiniatureAppPreview(
                        metrics: layoutPrefs.metrics,
                        accent: theme.accent,
                        accentSecondary: theme.accentSecondary,
                        isLight: theme.colorScheme == .light,
                        uiStyle: theme.uiStyle,
                        isPureBlack: theme.mode == .amoled
                    )
                }
                .frame(width: 92, height: 92 * min(2.15, max(1.3, layoutPrefs.effectiveRatio)))
                .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: theme.uiStyle)
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: theme.mode)

                VStack(alignment: .leading, spacing: 10) {
                    Text(theme.uiStyle.title)
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text("Live preview updates across Apple Music, Liquid Glass, Waves & EeveeSpotify.")
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        ForEach(ThemeMode.allCases) { mode in
                            Button {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    theme.mode = mode
                                }
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(theme.mode == mode ? theme.accent.contrastingForeground : theme.primaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(theme.mode == mode ? theme.accent : theme.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var uiStylePickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Interface Experience")
                .font(.system(.caption, weight: .bold))
                .foregroundStyle(theme.secondaryText)
                .textCase(.uppercase)

            VStack(spacing: 10) {
                ForEach(UIExperienceStyle.allCases) { style in
                    let isSelected = theme.uiStyle == style
                    let fg = theme.accent.contrastingForeground
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            theme.uiStyle = style
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? fg.opacity(0.18) : theme.accent.opacity(0.14))
                                    .frame(width: 40, height: 40)
                                Image(systemName: style.symbol)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(isSelected ? fg : theme.accentOnSurface)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.title)
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(isSelected ? fg : theme.primaryText)
                                Text(style.subtitle)
                                    .font(.system(.caption, weight: .medium))
                                    .foregroundStyle(isSelected ? fg.opacity(0.86) : theme.secondaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(isSelected ? fg : theme.secondaryText.opacity(0.45))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(isSelected ? theme.accent : theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(isSelected ? fg.opacity(0.24) : theme.hairlineBorder, lineWidth: 0.8)
                                )
                        }
                    }
                    .pressScaleFeedback(scale: 0.98)
                    .accessibilityLabel("\(style.title): \(style.subtitle)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accentOnSurface)
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.accent.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text(detail)
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }


    private var deviceStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(embedded ? "Device, Ratio & Density" : "Tune LastWave to your screen")
                    .font(.system(.title, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("Choose a device frame, aspect ratio and UI density. Everything previews live and applies instantly.")
                    .font(.system(.subheadline))
                    .foregroundStyle(theme.secondaryText)
            }

            livePreview
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

            uiStylePickerSection

            VStack(alignment: .leading, spacing: 10) {
                Text("Device")
                    .font(.system(.caption, weight: .bold))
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
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                FlowLayout(spacing: 8) {
                    ForEach(AspectRatioPreset.allCases) { ratio in
                        let autoSubtitle = layoutPrefs.liveScreenSize.width > 1
                            ? String(format: "Auto · %.2f:1", layoutPrefs.effectiveRatio)
                            : "Auto · \(layoutPrefs.devicePreset.subtitle.components(separatedBy: " · ").last ?? "")"
                        ChoiceChip(
                            title: ratio == .automatic ? autoSubtitle : ratio.label,
                            systemImage: ratio == .automatic ? "aspectratio" : "rectangle.dashed",
                            isSelected: layoutPrefs.aspectPreset == ratio,
                            tint: theme.accent
                        ) {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                layoutPrefs.aspectPreset = ratio
                                layoutPrefs.apply(to: devicePrefs)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("UI Density Scale")
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                HStack(spacing: 10) {
                    ForEach(DensityPreset.allCases) { density in
                        densityCard(density)
                    }
                }
            }

            SurfaceCard(cornerRadius: 22, padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Live layout metrics", systemImage: "ruler")
                            .font(.system(.footnote, weight: .bold))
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
            DeviceBezelFrame(device: layoutPrefs.devicePreset, ratio: layoutPrefs.portraitAspectRatio, isTablet: layoutPrefs.effectiveBucket == .tablet) {
                MiniatureAppPreview(
                    metrics: m,
                    accent: theme.accent,
                    accentSecondary: theme.accentSecondary,
                    isLight: theme.colorScheme == .light,
                    uiStyle: theme.uiStyle,
                    isPureBlack: theme.mode == .amoled
                )
            }
            .frame(width: previewWidth, height: previewWidth * layoutPrefs.effectiveRatio)
            .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: layoutPrefs.effectiveRatio)
            .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: layoutPrefs.devicePreset)
            .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: layoutPrefs.density)
            .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: theme.uiStyle)

            Text("\(theme.uiStyle.title) · \(layoutPrefs.devicePreset.title) · \(ratioLabel)")
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var previewWidth: CGFloat {
        min(185, 310 / max(layoutPrefs.effectiveRatio, 1.0))
    }

    private var ratioLabel: String {
        let ratio = layoutPrefs.effectiveRatio
        return layoutPrefs.aspectPreset == .automatic ? String(format: "%.2f:1", ratio) : (layoutPrefs.aspectPreset.label)
    }

    private func deviceCard(_ device: DeviceModelPreset) -> some View {
        let selected = layoutPrefs.devicePreset == device
        let fg = theme.accent.contrastingForeground
        return Button {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                layoutPrefs.devicePreset = device
                layoutPrefs.apply(to: devicePrefs)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: device.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(selected ? fg : theme.accentOnSurface)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(fg)
                    }
                }
                Text(device.title)
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(selected ? fg : theme.primaryText)
                    .lineLimit(1)
                Text(device.subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? fg.opacity(0.84) : theme.secondaryText)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(width: 158, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(selected ? theme.accent : theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(selected ? Color.clear : theme.hairlineBorder, lineWidth: 0.7)
                    )
            }
            .scaleEffect((selected || reduceMotion) ? 1.0 : 0.97)
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityLabel("\(device.title), \(device.subtitle)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func densityCard(_ density: DensityPreset) -> some View {
        let selected = layoutPrefs.density == density
        let fg = theme.accent.contrastingForeground
        return Button {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                layoutPrefs.density = density
                layoutPrefs.apply(to: devicePrefs)
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: density.symbol)
                    .font(.system(size: 15, weight: .bold))
                Text(density.label)
                    .font(.system(.caption, weight: .bold))
            }
            .foregroundStyle(selected ? fg : theme.primaryText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? theme.accent : theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? fg.opacity(0.24) : theme.hairlineBorder, lineWidth: 0.75))
            }
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func metricPill(icon: String, text: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentOnSurface)
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }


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
                    .font(.system(.title, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("Bring your library from YouTube Music or Spotify, then dial in addons and haptics. You can change all of this later in Settings.")
                    .font(.system(.subheadline))
                    .foregroundStyle(theme.secondaryText)
            }

            serviceCardYouTube
            serviceCardSpotify

            SurfaceCard(cornerRadius: 26, padding: 16, animated: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Audio & Addons")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)

                    ToggleRow(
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
                    ToggleRow(
                        title: "SponsorBlock",
                        subtitle: "Skip non-music sections automatically",
                        systemImage: "forward.end.fill",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { appModel.playback.addonsState.sponsorBlockEnabled },
                            set: { appModel.playback.addonsState.sponsorBlockEnabled = $0 }
                        )
                    )
                    Divider().overlay(theme.hairline)
                    ToggleRow(
                        title: "Looping Canvas & Lock Screen",
                        subtitle: "Spotify looping video in player & iOS 26 Lock Screen (keyframe on iOS 18–25)",
                        systemImage: "play.rectangle.on.rectangle",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { appModel.playback.canvasState.isEnabled },
                            set: { appModel.setCanvasEnabled($0) }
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
        return SurfaceCard(cornerRadius: 26, padding: 16) {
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
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(connected ? "Connected · two-way library sync" : "Search, Quick Picks, Moods & synced library")
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer(minLength: 6)
                    if connected {
                        StatusBadge(text: "Connected", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }
                if !connected {
                    Button {
                        Task {
                            localError = nil
                            await appModel.connectYouTubeMusicWithWebLogin()
                            if appModel.playback.authState.youtubeAccount != nil { showYouTubeFields = false }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if appModel.playback.authState.isSyncing { ProgressView().tint(.white) }
                            Label(appModel.playback.authState.isSyncing ? "Connecting…" : "Sign In with YouTube Music", systemImage: "safari.fill")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color.red, prominent: true))
                    .disabled(appModel.playback.authState.isSyncing)

                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) { showYouTubeFields.toggle() }
                    } label: {
                        Label(showYouTubeFields ? "Hide manual cookie" : "Or paste cookie header", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText, prominent: false))
                    if showYouTubeFields {
                        VStack(spacing: 10) {
                            InputField(title: "Cookie header", placeholder: "SAPISID=…; __Secure-3PAPISID=…; SID=…", isSecure: true, text: binding(\.ytCookieInput))
                            InputField(title: "Auth user index", placeholder: "0", text: binding(\.ytAuthUserInput))
                            Button {
                                Task {
                                    localError = nil
                                    await appModel.connectYouTubeMusic()
                                    if appModel.playback.authState.youtubeAccount != nil { showYouTubeFields = false }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if appModel.playback.authState.isSyncing { ProgressView().tint(.white) }
                                    Text(appModel.playback.authState.isSyncing ? "Connecting…" : "Connect & Sync Library")
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                            .disabled(appModel.playback.authState.isSyncing)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            Task { await appModel.syncYouTubeMusic() }
                        } label: {
                            HStack(spacing: 8) {
                                if appModel.playback.authState.isSyncing {
                                    ProgressView().controlSize(.small).tint(theme.accent)
                                }
                                Label("Sync Library", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                        .disabled(appModel.playback.authState.isSyncing)

                        Button {
                            Task { await appModel.disconnectYouTubeMusic() }
                        } label: {
                            Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
                    }
                }
            }
        }
    }

    private var serviceCardSpotify: some View {
        let connected = appModel.playback.authState.spotifyAccount != nil
        return SurfaceCard(cornerRadius: 26, padding: 16) {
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
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(connected ? "Connected · imported playlists & Canvas" : "Import Liked Songs, playlists & Canvas")
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer(minLength: 6)
                    if connected {
                        StatusBadge(text: "Connected", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }
                if !connected {
                    Button {
                        Task {
                            localError = nil
                            isWorking = true
                            await appModel.connectSpotifyWithWebLogin()
                            isWorking = false
                            if appModel.playback.authState.spotifyAccount != nil { showSpotifyFields = false }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking { ProgressView().tint(theme.accent.contrastingForeground) }
                            Label(isWorking ? "Connecting…" : "Sign In with Spotify", systemImage: "safari.fill")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color.green, prominent: true))
                    .disabled(isWorking || appModel.playback.authState.isSyncing)

                    Text("One-time sign-in · stays saved in Keychain until you disconnect. Unlocks playlists, Liked Songs & Spotify Canvas without a developer account.")
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) { showSpotifyFields.toggle() }
                    } label: {
                        Label(showSpotifyFields ? "Hide manual import" : "Or import token manually", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText, prominent: false))
                    if showSpotifyFields {
                        VStack(spacing: 10) {
                            InputField(title: "Bearer token or sp_dc cookie", placeholder: "BQB… or sp_dc=…", isSecure: true, text: binding(\.spotifyTokenInput))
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
                            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                            .disabled(isWorking || appModel.spotifyTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            Task { await appModel.syncSpotifyContent() }
                        } label: {
                            HStack(spacing: 8) {
                                if appModel.playback.authState.isSyncing {
                                    ProgressView().controlSize(.small).tint(theme.accent)
                                }
                                Label("Sync Library", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                        .disabled(appModel.playback.authState.isSyncing)

                        Button {
                            Task { await appModel.disconnectSpotify() }
                        } label: {
                            Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
                    }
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
        return SurfaceCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.accentOnSurface)
                    Text("Music Haptics")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    if haptics.state.isHardwareSupported {
                        StatusBadge(text: "Taptic Ready", symbol: "iphone.radiowaves.left.and.right", tint: theme.accent)
                    } else {
                        StatusBadge(text: "Unavailable", symbol: "exclamationmark.circle", tint: theme.secondaryText)
                    }
                }
                ToggleRow(
                    title: "Feel the music",
                    subtitle: "CoreHaptics + FFT beat detection, with Taptic fallback",
                    systemImage: "waveform",
                    tint: theme.accent,
                    isOn: enabled
                )
                HStack(spacing: 8) {
                    ForEach(MusicHapticsPreset.allCases, id: \.self) { item in
                        ChoiceChip(title: item.label, systemImage: item == .subtle ? "wind" : (item == .balanced ? "equal" : "bolt.fill"), isSelected: preset.wrappedValue == item, tint: theme.accent) {
                            preset.wrappedValue = item
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        haptics.triggerPreviewPulse()
                    } label: {
                        Label("Preview", systemImage: "play.fill")
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                }
            }
        }
    }


    private var readyStep: some View {
        let cleanName = appModel.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let isWaves = theme.uiStyle == .waves
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text((isWaves && !cleanName.isEmpty) ? "You're all set, \(cleanName)" : "You're all set")
                    .font(.system(.title, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Text("LastWave is tuned to your device. Pick a look and jump in.")
                    .font(.system(.subheadline))
                    .foregroundStyle(theme.secondaryText)
            }

            SurfaceCard(cornerRadius: 26, padding: 16, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    if isWaves && !cleanName.isEmpty {
                        summaryRow(icon: "person.fill", title: "Greeting Name", value: cleanName)
                    }
                    if isWaves && !appModel.preferredGenres.isEmpty {
                        summaryRow(icon: "music.note.list", title: "Sound Posters", value: appModel.preferredGenres.joined(separator: " · "))
                    }
                    summaryRow(icon: theme.uiStyle.symbol, title: "Interface", value: theme.uiStyle.title)
                    summaryRow(icon: "iphone.gen3", title: "Device", value: layoutPrefs.devicePreset.title)
                    summaryRow(icon: "rectangle.dashed", title: "Aspect ratio", value: ratioLabel)
                    summaryRow(icon: "arrow.up.left.and.arrow.down.right", title: "Density", value: "\(layoutPrefs.density.label) · \(Int(layoutPrefs.density.scale * 100))%")
                    summaryRow(icon: "waveform.badge.plus", title: "Lossless addons", value: appModel.playback.addonsState.raceModeEnabled ? "Hi-Res up to 24-bit / 192 kHz" : "Off")
                    summaryRow(icon: "forward.end.fill", title: "SponsorBlock", value: appModel.playback.addonsState.sponsorBlockEnabled ? "Auto-skip on" : "Off")
                    summaryRow(icon: "play.rectangle.on.rectangle", title: "Looping Canvas", value: appModel.playback.canvasState.isEnabled ? (appModel.playback.authState.spotifyAccount != nil ? "Spotify & Motion" : "Motion ready") : "Off")
                    summaryRow(icon: "waveform.path.ecg", title: "Music Haptics", value: appModel.playback.hapticsEngine.state.config.enabled ? "\(appModel.playback.hapticsEngine.state.config.preset.label) preset" : "Off")
                    summaryRow(icon: "person.2.wave.2", title: "Accounts", value: accountSummary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Appearance")
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .textCase(.uppercase)
                HStack(spacing: 10) {
                    ForEach(ThemeMode.allCases) { mode in
                        Button {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { theme.mode = mode }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: mode.symbol)
                                    .font(.system(size: 16, weight: .semibold))
                                Text(mode.label)
                                    .font(.system(.caption, weight: .bold))
                            }
                            .foregroundStyle(theme.mode == mode ? theme.accent.contrastingForeground : theme.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 12)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(theme.mode == mode ? theme.accent : theme.surface)
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.mode == mode ? theme.accent.contrastingForeground.opacity(0.24) : theme.hairlineBorder, lineWidth: 0.75))
                            }
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(LastWavePalette.allCases) { palette in
                            Button {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { theme.palette = palette }
                            } label: {
                                Circle()
                                    .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 34, height: 34)
                                    .overlay(Circle().strokeBorder(.white.opacity(theme.palette == palette ? 0.95 : 0.22), lineWidth: theme.palette == palette ? 2.5 : 1))
                                    .scaleEffect((theme.palette == palette && !reduceMotion) ? 1.08 : 1.0)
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
                Text("Palette: \(theme.palette.name)")
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
            }

            Button {
                finishOnboarding()
            } label: {
                Label(embedded ? "Apply Display Settings" : "Enter LastWave", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(ProminentButtonStyle())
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
                .foregroundStyle(theme.accentOnSurface)
                .frame(width: 26, height: 26)
                .background(Circle().fill(theme.accent.opacity(0.15)))
            Text(title)
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.footnote, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }


    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 12) {
            if stepIndex > 0 {
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        step = steps[stepIndex - 1]
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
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
                .buttonStyle(ProminentButtonStyle())
            } else if step == .ready && embedded {
                Button {
                    finishOnboarding()
                } label: {
                    Label("Apply Settings", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(ProminentButtonStyle())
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


    private func advance() {
        guard let idx = steps.firstIndex(of: step) else { return }
        if idx + 1 < steps.count {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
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


struct ProminentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProminentButtonBody(configuration: configuration)
    }

    private struct ProminentButtonBody: View {
        let configuration: Configuration
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .font(.system(.headline, weight: .semibold))
                .foregroundStyle(theme.accent.contrastingForeground)
                .frame(minHeight: 44)
                .background(
                    Capsule(style: .continuous)
                        .fill(theme.accent)
                )
                .clipShape(Capsule(style: .continuous))
                .opacity(configuration.isPressed ? 0.88 : 1.0)
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.97) : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}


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

struct MiniatureAppPreview: View {
    let metrics: LayoutMetrics
    let accent: Color
    let accentSecondary: Color
    let isLight: Bool
    var uiStyle: UIExperienceStyle = .appleMusic
    var isPureBlack: Bool = false

    private var spotifyGreen: Color { Color(hex: 0x1DB954) }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let scale = metrics.densityScale
            let pad = max(8, 12 * scale)
            let miniH = max(20, (metrics.miniPlayerHeight / 62) * 24)
            let artSize = min(w * 0.62 * scale, h * 0.34)
            let isDarkEevee = uiStyle == .eeveeSpotify && !isLight

            ZStack {
                Group {
                    if isPureBlack && !isLight {
                        Color.black
                    } else {
                        previewBackground
                    }
                }

                VStack(alignment: .leading, spacing: max(5, 7 * scale)) {
                    HStack {
                        Text("9:41")
                            .font(.system(size: max(6, 7 * scale), weight: .bold))
                        Spacer()
                        HStack(spacing: 3) {
                            Image(systemName: "cellularbars")
                            Image(systemName: "wifi")
                            Image(systemName: "battery.75percent")
                        }
                        .font(.system(size: max(5, 6 * scale), weight: .semibold))
                    }
                    .foregroundStyle(isLight && !isDarkEevee ? Color.black.opacity(0.7) : Color.white.opacity(0.8))
                    .padding(.top, h * 0.055)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(
                                uiStyle == .eeveeSpotify
                                    ? LinearGradient(colors: [spotifyGreen, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .frame(width: max(9, 11 * scale), height: max(9, 11 * scale))
                        Text(uiStyle.title)
                            .font(.system(size: max(7.5, 9 * scale), weight: .heavy))
                            .foregroundStyle((isLight && !isDarkEevee) ? Color(hex: 0x0B1020) : .white)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: uiStyle == .waves ? "chart.bar" : "person.crop.circle")
                            .font(.system(size: max(8.5, 10 * scale)))
                            .foregroundStyle((isLight && !isDarkEevee) ? Color.black.opacity(0.5) : Color.white.opacity(0.65))
                    }

                    stylePreviewContent(w: w, artSize: artSize, scale: scale)

                    Spacer(minLength: 0)

                    miniPlayerBar(miniH: miniH, scale: scale, isDarkEevee: isDarkEevee)
                }
                .padding(.horizontal, pad)
                .padding(.bottom, max(8, 10 * scale))
            }
        }
    }

    @ViewBuilder
    private var previewBackground: some View {
        switch uiStyle {
        case .appleMusic, .kavsoft:
            LinearGradient(
                colors: isLight
                    ? [Color(hex: 0xF2F2F7), Color(hex: 0xE8EBF5), accent.opacity(uiStyle == .kavsoft ? 0.36 : 0.28)]
                    : [Color(hex: 0x080A12), Color(hex: 0x111626), accent.opacity(uiStyle == .kavsoft ? 0.44 : 0.36)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .waves:
            isLight ? Color(hex: 0xF6F6F8) : Color(hex: 0x0C0C0E)
        case .eeveeSpotify:
            isLight ? Color(hex: 0xF4F5F6) : Color(hex: 0x121212)
        }
    }

    private func kavsoftPreviewPill(idx: Int, w: CGFloat, scale: CGFloat) -> some View {
        let inactiveFill: Color = isLight ? Color.black.opacity(0.07) : Color.white.opacity(0.10)
        let inactiveBar: Color = isLight ? Color.black.opacity(0.25) : Color.white.opacity(0.35)
        let pillFill: Color = idx == 0 ? accent.opacity(0.32) : inactiveFill
        let barFill: Color = idx == 0 ? accent : inactiveBar
        let pillHeight: CGFloat = max(12, 14 * scale)
        let barWidth: CGFloat = w * 0.14
        let barHeight: CGFloat = max(2.5, 3 * scale)
        return Capsule()
            .fill(pillFill)
            .frame(height: pillHeight)
            .overlay(
                Capsule()
                    .fill(barFill)
                    .frame(width: barWidth, height: barHeight)
            )
    }

    @ViewBuilder
    private func stylePreviewContent(w: CGFloat, artSize: CGFloat, scale: CGFloat) -> some View {
        switch uiStyle {
        case .kavsoft:
            RoundedRectangle(cornerRadius: max(8, 12 * scale), style: .continuous)
                .fill(LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: artSize * 0.85)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Spotlight")
                            .font(.system(size: max(6.5, 8.5 * scale), weight: .heavy))
                        Text("Morphing Glass")
                            .font(.system(size: max(4.5, 6 * scale), weight: .semibold))
                            .opacity(0.86)
                    }
                    .foregroundStyle(.white)
                    .padding(7)
                }

            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { idx in
                    kavsoftPreviewPill(idx: idx, w: w, scale: scale)
                }
            }

            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10))
                    .frame(height: max(18, artSize * 0.32 * scale))
                Circle()
                    .fill(accent.opacity(0.82))
                    .frame(width: max(16, 18 * scale), height: max(16, 18 * scale))
                    .overlay(Image(systemName: "magnifyingglass").font(.system(size: max(6, 7 * scale), weight: .bold)).foregroundStyle(.white))
            }

        case .appleMusic:
            RoundedRectangle(cornerRadius: max(8, 11 * scale), style: .continuous)
                .fill(LinearGradient(colors: [accent, accentSecondary, accent.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: artSize * 0.92)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Lossless Hi-Fi")
                            .font(.system(size: max(6.5, 8.5 * scale), weight: .heavy))
                        Text("24-bit · Liquid Glass")
                            .font(.system(size: max(4.5, 6 * scale), weight: .semibold))
                            .opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(7)
                }

            HStack(spacing: 5) {
                ForEach(0..<min(metrics.gridColumns, 4), id: \.self) { idx in
                    VStack(alignment: .leading, spacing: 2.5) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(LinearGradient(colors: [accent.opacity(0.85 - Double(idx) * 0.14), accentSecondary.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: max(18, artSize * 0.36 * scale))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isLight ? Color.black.opacity(0.25) : Color.white.opacity(0.35))
                            .frame(width: w * 0.2, height: max(2.5, 3 * scale))
                    }
                }
            }

        case .waves:
            RoundedRectangle(cornerRadius: max(8, 12 * scale), style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2D2A5E), accent.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: artSize * 0.78)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Infinite Radio")
                            .font(.system(size: max(6.5, 8 * scale), weight: .heavy))
                        Text("Endless personal mix")
                            .font(.system(size: max(4.5, 5.5 * scale), weight: .medium))
                            .opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(7)
                }

            VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { idx in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(idx == 0 ? accent : accentSecondary.opacity(0.75))
                            .frame(width: max(11, 13 * scale), height: max(11, 13 * scale))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isLight ? Color.black.opacity(0.32) : Color.white.opacity(0.5))
                            .frame(width: w * 0.36, height: max(2.5, 3.2 * scale))
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: idx == 1 ? 3 : 8, style: .continuous)
                            .fill(isLight ? Color.white : Color.white.opacity(0.08))
                    )
                }
            }

        case .eeveeSpotify:
            HStack(spacing: 4) {
                Text("All")
                    .font(.system(size: max(5, 6 * scale), weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(spotifyGreen))
                Text("Music")
                    .font(.system(size: max(5, 6 * scale), weight: .semibold))
                    .foregroundStyle(isLight ? Color.black.opacity(0.7) : .white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.12)))
            }

            VStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(0..<2, id: \.self) { col in
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(
                                        (row == 0 && col == 0)
                                            ? LinearGradient(colors: [Color(hex: 0x450AF5), Color(hex: 0xC4EFD9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                            : LinearGradient(colors: [accent.opacity(0.8), accentSecondary.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    )
                                    .frame(width: max(12, 14 * scale), height: max(12, 14 * scale))
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(isLight ? Color.black.opacity(0.35) : Color.white.opacity(0.55))
                                    .frame(height: max(2.5, 3 * scale))
                            }
                            .padding(.trailing, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10))
                            )
                        }
                    }
                }
            }

            HStack(spacing: 5) {
                ForEach(0..<2, id: \.self) { idx in
                    VStack(alignment: .leading, spacing: 2.5) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(idx == 0 ? spotifyGreen.opacity(0.75) : accent.opacity(0.75))
                            .frame(height: max(20, artSize * 0.42 * scale))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(isLight ? Color.black.opacity(0.28) : Color.white.opacity(0.4))
                            .frame(width: w * 0.24, height: max(2.5, 3 * scale))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func miniPlayerBar(miniH: CGFloat, scale: CGFloat, isDarkEevee: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: uiStyle == .waves ? miniH * 0.31 : 4, style: .continuous)
                .fill(LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: max(15, miniH * 0.62), height: max(15, miniH * 0.62))
            VStack(alignment: .leading, spacing: 1.5) {
                Text("Midnight Drive")
                    .font(.system(size: max(6, 7 * scale), weight: .bold))
                Text("LastWave Radio")
                    .font(.system(size: max(4.5, 5.5 * scale), weight: .medium))
                    .opacity(0.7)
            }
            .foregroundStyle((isLight && !isDarkEevee) ? Color(hex: 0x0B1020) : .white)
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.system(size: max(7.5, 8.5 * scale), weight: .bold))
                .foregroundStyle(uiStyle == .eeveeSpotify ? spotifyGreen : ((isLight && !isDarkEevee) ? Color(hex: 0x0B1020) : .white))
            if uiStyle != .eeveeSpotify {
                Image(systemName: "forward.fill")
                    .font(.system(size: max(7.5, 8.5 * scale), weight: .bold))
                    .foregroundStyle((isLight && !isDarkEevee) ? Color(hex: 0x0B1020) : .white)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: miniH)
        .background(
            RoundedRectangle(cornerRadius: miniH / 2, style: .continuous)
                .fill(
                    uiStyle == .eeveeSpotify
                        ? accent.opacity(isDarkEevee ? 0.28 : 0.16)
                        : ((isLight && !isDarkEevee) ? Color.white.opacity(0.76) : Color.white.opacity(0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: miniH / 2, style: .continuous)
                        .strokeBorder(.white.opacity(uiStyle == .eeveeSpotify ? 0.28 : 0.42), lineWidth: 0.7)
                )
        )
    }
}