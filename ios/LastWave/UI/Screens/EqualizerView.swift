import SwiftUI
import UIKit

// MARK: - Studio EQ & DSP Sheet

enum StudioPanel: String, CaseIterable, Identifiable {
    case equalizer
    case dsp
    case haptics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .equalizer: return "15-Band EQ"
        case .dsp: return "DSP & Output"
        case .haptics: return "Music Haptics"
        }
    }

    var symbol: String {
        switch self {
        case .equalizer: return "slider.vertical.3"
        case .dsp: return "dial.high.fill"
        case .haptics: return "waveform.path.ecg"
        }
    }
}

struct EqualizerView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var panel: StudioPanel = .equalizer

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                topBar
                panelPicker
                switch panel {
                case .equalizer:
                    eqPanel
                case .dsp:
                    dspPanel
                case .haptics:
                    hapticsPanel
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 14)
            .padding(.bottom, 48)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            AppBackdrop(accentColors: appModel.artworkMeshColors.isEmpty ? nil : appModel.artworkMeshColors, transitionKey: "studio")
        }
    }

    // MARK: Top Bar

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Studio")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(theme.primaryText)
                Text("Hi-Res EQ, DSP, output route and Music Haptics")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GlassIconButtonStyle(size: 38))
            .accessibilityLabel("Close studio")
        }
    }

    private var panelPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(StudioPanel.allCases) { item in
                    GlassChip(
                        title: item.title,
                        systemImage: item.symbol,
                        isSelected: panel == item,
                        tint: theme.accent
                    ) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                            panel = item
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - EQ Panel

    private var eqPanel: some View {
        let engine = appModel.playback.audioEngine
        let effects = engine.effects
        return VStack(alignment: .leading, spacing: 16) {
            LiquidGlassCard(cornerRadius: 26, padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        GlassToggleRow(
                            title: "Equalizer",
                            subtitle: effects.activeAutoEQName.map { "AutoEQ · \($0)" } ?? "15 ISO bands · ±12 dB",
                            systemImage: "slider.vertical.3",
                            tint: theme.accent,
                            isOn: Binding(
                                get: { effects.eqEnabled },
                                set: { newValue in appModel.updateEffects { $0.eqEnabled = newValue } }
                            )
                        )
                    }
                    HStack(spacing: 8) {
                        Text("Preamp")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        Slider(
                            value: Binding(
                                get: { Double(effects.preampDb) },
                                set: { value in appModel.updateEffects { $0.preampDb = Float(value) } }
                            ),
                            in: -12...12,
                            step: 0.5
                        )
                        .tint(theme.accent)
                        Text(String(format: "%+.1f dB", effects.preampDb))
                            .font(.system(.caption, design: .monospaced, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .frame(width: 68, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Preamp \(String(format: "%.1f", effects.preampDb)) decibels")
                }
            }

            // Interactive EQ curve + bands
            LiquidGlassCard(cornerRadius: 28, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("42 Hz – 16 kHz")
                            .font(.system(.caption2, design: .monospaced, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                        if effects.activeAutoEQName != nil {
                            StatusBadge(text: "AutoEQ Active", symbol: "wand.and.stars", tint: theme.accentSecondary)
                        }
                        Button("Flat") {
                            appModel.updateEffects { fx in
                                for idx in fx.eqBands.indices {
                                    fx.eqBands[idx].gainDb = 0
                                    fx.eqBands[idx].isBypassed = false
                                }
                                fx.preampDb = 0
                                fx.activeAutoEQName = nil
                            }
                            appModel.showToast("EQ flattened")
                        }
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.accent)
                    }

                    EQCurveView(bands: effects.eqBands, preampDb: effects.preampDb, isEnabled: effects.eqEnabled)
                        .frame(height: 118)

                    ScrollView(.horizontal) {
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(effects.eqBands) { band in
                                EQBandColumn(
                                    band: band,
                                    isEnabled: effects.eqEnabled,
                                    onGainChange: { newGain in
                                        appModel.updateEffects { fx in
                                            guard let idx = fx.eqBands.firstIndex(where: { $0.id == band.id }) else { return }
                                            fx.eqBands[idx].gainDb = newGain
                                            fx.eqBands[idx].isBypassed = false
                                            fx.eqEnabled = true
                                        }
                                    },
                                    onBypassToggle: {
                                        appModel.updateEffects { fx in
                                            guard let idx = fx.eqBands.firstIndex(where: { $0.id == band.id }) else { return }
                                            fx.eqBands[idx].isBypassed.toggle()
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                    }
                    .scrollIndicators(.hidden)
                }
            }

            eqPresetsCard

            autoEQCard
        }
    }

    private var eqPresetsCard: some View {
        let presets = EQPresetLibrary.presets
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Presets", subtitle: "Tap to shape all 15 bands")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(presets) { preset in
                        GlassChip(
                            title: preset.name,
                            systemImage: preset.symbol,
                            isSelected: appModel.playback.audioEngine.effects.activeAutoEQName == preset.name,
                            tint: theme.accent
                        ) {
                            appModel.updateEffects { fx in
                                for idx in fx.eqBands.indices {
                                    fx.eqBands[idx].gainDb = idx < preset.gains.count ? preset.gains[idx] : 0
                                    fx.eqBands[idx].isBypassed = false
                                }
                                fx.preampDb = preset.preampDb
                                fx.activeAutoEQName = preset.name
                                fx.eqEnabled = true
                            }
                            appModel.showToast("EQ preset · \(preset.name)")
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var autoEQCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "AutoEQ Curve Editor", subtitle: "Paste EqualizerAPO parametric EQ text from AutoEQ")
            LiquidGlassCard(cornerRadius: 26, padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    GlassInputField(
                        title: "Profile name",
                        placeholder: "e.g. Sennheiser HD 600",
                        text: $autoEQNameInput
                    )
                    GlassTextEditor(title: "Parametric EQ (Preamp + PK/Filter lines)", text: $autoEQText, minHeight: 120)
                    HStack(spacing: 8) {
                        Button {
                            if let clip = UIPasteboard.general.string, !clip.isEmpty {
                                autoEQText = clip
                            } else {
                                appModel.showToast("Clipboard is empty")
                            }
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                        }
                        .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accentSecondary))

                        Button {
                            applyAutoEQ()
                        } label: {
                            Label("Apply Curve", systemImage: "wand.and.stars")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                        .disabled(autoEQText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let sample = autoEQSample {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Applied \(sample.name) · preamp \(String(format: "%.1f", sample.preampDb)) dB · \(sample.bands.filter { $0.gainDb != 0 }.count) active bands")
                                .font(.system(.caption2, design: .rounded, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    if let error = autoEQError {
                        Text(error)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    private func applyAutoEQ() {
        let name = autoEQNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = name.isEmpty ? "Custom AutoEQ" : name
        do {
            let profile = try appModel.playback.audioEngine.importAutoEQ(parametricText: autoEQText, name: resolvedName)
            appModel.updateEffects { fx in
                fx.eqBands = profile.bands
                fx.preampDb = profile.preampDb
                fx.activeAutoEQName = profile.name
                fx.eqEnabled = true
            }
            autoEQError = nil
            autoEQSample = profile
            appModel.showToast("AutoEQ applied · \(profile.name)")
        } catch {
            autoEQError = "Could not parse AutoEQ curve: \(error.localizedDescription)"
        }
    }

    // MARK: - DSP Panel

    private var dspPanel: some View {
        let engine = appModel.playback.audioEngine
        let effects = engine.effects
        let state = appModel.playback.state
        return VStack(alignment: .leading, spacing: 16) {
            // Signal path
            LiquidGlassCard(cornerRadius: 28, padding: 16, tint: theme.accent, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Signal Path", systemImage: "point.3.connected.trianglepath.dotted")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        if state.audioSpecs?.isHiRes == true {
                            StatusBadge(text: "Hi-Res", symbol: "sparkles", tint: theme.accent)
                        } else if state.audioSpecs?.isLossless == true {
                            StatusBadge(text: "Lossless", symbol: "checkmark.seal.fill", tint: .green)
                        }
                    }
                    if let specs = state.audioSpecs {
                        specRow(label: "Source", value: specs.sourceName)
                        specRow(label: "Codec", value: "\(specs.codec?.uppercased() ?? "—")\(specs.isDolbyAtmos ? " · Dolby Atmos" : "")")
                        specRow(label: "Bit depth / rate", value: depthRate(specs))
                        specRow(label: "Output", value: "\(specs.outputSampleRateHz > 0 ? "\(Int(specs.outputSampleRateHz)) Hz" : "—")")
                        specRow(label: "Route", value: specs.signalPath)
                    } else if let route = engine.activeRoute {
                        specRow(label: "Output Route", value: route.name)
                        specRow(label: "Port", value: route.portType)
                        specRow(label: "Max rate", value: "\(Int(route.maxSampleRateHz)) Hz")
                        Text("Play a track to inspect its live codec, bit depth and signal path.")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    } else {
                        Text("No active route yet. Play a track to inspect the lossless signal path.")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.secondaryText)
                    }
                    HStack(spacing: 8) {
                        StatusBadge(text: state.outputRouteName, symbol: "hifispeaker.fill", tint: theme.accent)
                        if engine.activeRoute?.isExternalDac == true {
                            StatusBadge(text: "External DAC", symbol: "cable.connector", tint: .green)
                        }
                        if effects.hiResDacEnabled {
                            StatusBadge(text: "Bit-Perfect Path", symbol: "waveform.badge.plus", tint: theme.accentSecondary)
                        }
                    }
                }
            }

            // Tempo & Pitch
            LiquidGlassCard(cornerRadius: 26, padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Tempo & Pitch", systemImage: "metronome.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    sliderRow(
                        title: "Playback Rate",
                        valueText: String(format: "%.2f×", effects.rate),
                        value: Binding(
                            get: { Double(effects.rate) },
                            set: { v in appModel.updateEffects { $0.rate = Float(v) } }
                        ),
                        range: 0.5...2.0,
                        step: 0.05,
                        resetTitle: "1×"
                    ) {
                        appModel.updateEffects { $0.rate = 1.0 }
                    }
                    sliderRow(
                        title: "Pitch Shift",
                        valueText: String(format: "%+.0f cents", effects.pitchCents),
                        value: Binding(
                            get: { Double(effects.pitchCents) },
                            set: { v in appModel.updateEffects { $0.pitchCents = Float(v) } }
                        ),
                        range: -1200...1200,
                        step: 10,
                        resetTitle: "0"
                    ) {
                        appModel.updateEffects { $0.pitchCents = 0 }
                    }
                }
            }

            // Transitions & Loudness
            LiquidGlassCard(cornerRadius: 26, padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Transitions & Loudness", systemImage: "waveform.path")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    GlassToggleRow(
                        title: "Gapless Playback",
                        subtitle: "Preload the next track for zero-gap transitions",
                        systemImage: "infinity",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { effects.gaplessEnabled },
                            set: { v in appModel.updateEffects { $0.gaplessEnabled = v } }
                        )
                    )
                    sliderRow(
                        title: "Crossfade",
                        valueText: effects.crossfadeSeconds <= 0.01 ? "Off" : String(format: "%.1f s", effects.crossfadeSeconds),
                        value: Binding(
                            get: { effects.crossfadeSeconds },
                            set: { v in appModel.updateEffects { $0.crossfadeSeconds = v } }
                        ),
                        range: 0...12,
                        step: 0.5,
                        resetTitle: "0"
                    ) {
                        appModel.updateEffects { $0.crossfadeSeconds = 0 }
                    }
                    Divider().overlay(theme.hairline)
                    GlassToggleRow(
                        title: "Automix",
                        subtitle: "Beat-matched blends with live BPM & key telemetry",
                        systemImage: "shuffle",
                        tint: theme.accentSecondary,
                        isOn: Binding(
                            get: { effects.automixEnabled },
                            set: { v in appModel.updateEffects { $0.automixEnabled = v } }
                        )
                    )
                    GlassToggleRow(
                        title: "Skip Silence",
                        subtitle: "Jump over quiet lead-ins and gaps",
                        systemImage: "forward.fill",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { effects.skipSilenceEnabled },
                            set: { v in appModel.updateEffects { $0.skipSilenceEnabled = v } }
                        )
                    )
                    sliderRow(
                        title: "Silence Threshold",
                        valueText: String(format: "%.0f dB", effects.skipSilenceThresholdDb),
                        value: Binding(
                            get: { Double(effects.skipSilenceThresholdDb) },
                            set: { v in appModel.updateEffects { $0.skipSilenceThresholdDb = Float(v) } }
                        ),
                        range: -60...(-20),
                        step: 1,
                        resetTitle: "-48"
                    ) {
                        appModel.updateEffects { $0.skipSilenceThresholdDb = -48 }
                    }
                    Divider().overlay(theme.hairline)
                    GlassToggleRow(
                        title: "ReplayGain",
                        subtitle: "Loudness-normalize using track loudness metadata",
                        systemImage: "speaker.wave.3.fill",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { effects.replayGainEnabled },
                            set: { v in appModel.updateEffects { $0.replayGainEnabled = v } }
                        )
                    )
                    sliderRow(
                        title: "Target Loudness",
                        valueText: String(format: "%.0f LUFS", effects.targetLufs),
                        value: Binding(
                            get: { effects.targetLufs },
                            set: { v in appModel.updateEffects { $0.targetLufs = v } }
                        ),
                        range: -24 ... -9,
                        step: 1,
                        resetTitle: "-14"
                    ) {
                        appModel.updateEffects { $0.targetLufs = -14 }
                    }
                    Divider().overlay(theme.hairline)
                    GlassToggleRow(
                        title: "Hi-Res DAC Path",
                        subtitle: "Use external DAC sample-rate capabilities up to 24-bit / 192 kHz",
                        systemImage: "hifispeaker.and.homepod.fill",
                        tint: theme.accentSecondary,
                        isOn: Binding(
                            get: { effects.hiResDacEnabled },
                            set: { v in appModel.updateEffects { $0.hiResDacEnabled = v } }
                        )
                    )
                }
            }

            // Live telemetry
            LiquidGlassCard(cornerRadius: 26, padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Live Spectrum", systemImage: "chart.bar.fill")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        if state.automixTelemetry.isBlending {
                            StatusBadge(text: state.automixTelemetry.phaseLabel, symbol: "shuffle", tint: theme.accentSecondary)
                        }
                    }
                    SpectrumBarsView(levels: engine.spectrumLevels)
                        .frame(height: 56)
                    if state.automixTelemetry.isBlending {
                        Text(automixDescription(state.automixTelemetry))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }

            // Canvas
            LiquidGlassCard(cornerRadius: 26, padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    GlassToggleRow(
                        title: "Canvas Visuals",
                        subtitle: "Muted looping video behind Now Playing (auto-pauses in background)",
                        systemImage: "sparkles.rectangle.stack",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { appModel.playback.canvasState.isEnabled },
                            set: { newValue in
                                appModel.playback.canvasState.isEnabled = newValue
                                if !newValue {
                                    appModel.playback.canvasState.current = nil
                                    appModel.playback.canvasState.isMutedLoopReady = false
                                }
                            }
                        )
                    )
                    Button {
                        Task { @MainActor in await appModel.clearCanvasCache() }
                    } label: {
                        Label("Clear Canvas Cache", systemImage: "trash")
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: .red))
                }
            }
        }
    }

    private func depthRate(_ specs: TrackAudioSpecs) -> String {
        var parts: [String] = []
        if let depth = specs.bitDepth { parts.append("\(depth)-bit") }
        if let rate = specs.sampleRateHz {
            let khz = rate >= 1000 ? rate / 1000.0 : rate
            parts.append(khz.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(khz)) kHz" : String(format: "%.1f kHz", khz))
        }
        if let bitrate = specs.bitrateKbps { parts.append("\(bitrate) kbps") }
        return parts.isEmpty ? "—" : parts.joined(separator: " / ")
    }

    private func automixDescription(_ telemetry: AutomixTelemetry) -> String {
        var bits: [String] = [telemetry.phaseLabel, "\(Int(telemetry.progress * 100))%"]
        if let out = telemetry.outgoingBpm { bits.append("out \(Int(out)) BPM \(telemetry.outgoingKey ?? "")") }
        if let inc = telemetry.incomingBpm { bits.append("in \(Int(inc)) BPM \(telemetry.incomingKey ?? "")") }
        return bits.joined(separator: " · ")
    }

    private func specRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        resetTitle: String,
        onReset: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Text(valueText)
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                Button(resetTitle, action: onReset)
                    .font(.system(.caption2, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(theme.accent.opacity(0.14)))
                    .buttonStyle(.plain)
            }
            Slider(value: value, in: range, step: step)
                .tint(theme.accent)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(valueText)")
    }

    // MARK: - Haptics Panel

    private var hapticsPanel: some View {
        let haptics = appModel.playback.hapticsEngine
        let config = haptics.state.config
        let update: (MusicHapticsConfig) -> Void = { next in haptics.updateConfig(next) }
        return VStack(alignment: .leading, spacing: 16) {
            LiquidGlassCard(cornerRadius: 28, padding: 16, tint: theme.accent, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 46, height: 46)
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Music Haptics")
                                .font(.system(.headline, design: .rounded, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                            Text(haptics.activeBackendLabel)
                                .font(.system(.caption, design: .rounded, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer(minLength: 6)
                        if haptics.state.isHardwareSupported {
                            StatusBadge(text: haptics.state.isActive ? "Active" : "Ready", symbol: "checkmark.seal.fill", tint: haptics.state.isActive ? .green : theme.accent)
                        } else {
                            StatusBadge(text: "No Taptic Engine", symbol: "exclamationmark.triangle.fill", tint: .orange)
                        }
                    }

                    GlassToggleRow(
                        title: "Feel the music",
                        subtitle: "FFT kick / vocal / hi-hat transient detection drives CoreHaptics with Taptic fallback",
                        systemImage: "hand.tap.fill",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { config.enabled },
                            set: { newValue in
                                var next = haptics.state.config
                                next.enabled = newValue
                                update(next)
                                if newValue { haptics.triggerPreviewPulse() }
                            }
                        )
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Intensity Preset")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        FlowLayout(spacing: 8) {
                            ForEach(MusicHapticsPreset.allCases, id: \.self) { preset in
                                GlassChip(
                                    title: preset.label,
                                    systemImage: preset == .subtle ? "wind" : (preset == .balanced ? "equal" : "bolt.fill"),
                                    isSelected: config.preset == preset,
                                    tint: theme.accent
                                ) {
                                    var next = haptics.state.config
                                    next.preset = preset
                                    update(next)
                                    haptics.triggerPreviewPulse()
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Haptic Focus")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        FlowLayout(spacing: 8) {
                            ForEach(MusicHapticsMode.allCases, id: \.self) { mode in
                                GlassChip(
                                    title: mode.label,
                                    systemImage: mode == .wholeSong ? "waveform" : (mode == .bassAndBeats ? "speaker.wave.3.fill" : "music.mic"),
                                    isSelected: config.mode == mode,
                                    tint: theme.accentSecondary
                                ) {
                                    var next = haptics.state.config
                                    next.mode = mode
                                    update(next)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Engine Backend")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        FlowLayout(spacing: 8) {
                            ForEach(MusicHapticsEngineMode.allCases, id: \.self) { mode in
                                GlassChip(
                                    title: engineModeLabel(mode),
                                    systemImage: mode == .auto ? "gearshape.2.fill" : (mode == .coreHapticsDsp ? "cpu.fill" : "iphone.gen3.radiowaves.left.and.right"),
                                    isSelected: config.engineMode == mode,
                                    tint: theme.palette.tertiary
                                ) {
                                    var next = haptics.state.config
                                    next.engineMode = mode
                                    update(next)
                                }
                            }
                        }
                    }

                    GlassToggleRow(
                        title: "Pause in Low Power Mode",
                        subtitle: "Save battery by yielding haptics when Low Power Mode is on",
                        systemImage: "battery.25percent",
                        tint: theme.accent,
                        isOn: Binding(
                            get: { config.pauseInLowPowerMode },
                            set: { newValue in
                                var next = haptics.state.config
                                next.pauseInLowPowerMode = newValue
                                update(next)
                            }
                        )
                    )

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Live Bass Energy")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(theme.secondaryText)
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(theme.hairline)
                                    Capsule()
                                        .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(4, proxy.size.width * CGFloat(min(max(haptics.state.currentBassEnergy, 0), 1))))
                                }
                            }
                            .frame(height: 8)
                        }
                        Button {
                            haptics.triggerPreviewPulse()
                        } label: {
                            Label("Preview", systemImage: "play.fill")
                        }
                        .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                        .accessibilityLabel("Preview haptic pulse")
                    }
                }
            }

            Text("Music Haptics uses CoreHaptics with continuous transient pulses driven by a 3-band FFT (bass 28–165 Hz, vocals 260 Hz–2.4 kHz, hi-hat 2.4–8.5 kHz). If CoreHaptics stops, LastWave switches to Taptic fallback automatically.")
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func engineModeLabel(_ mode: MusicHapticsEngineMode) -> String {
        switch mode {
        case .auto: return "Auto"
        case .coreHapticsDsp: return "CoreHaptics DSP"
        case .iosMusicHaptics: return "iOS Music Haptics"
        }
    }

    // MARK: Local State

    @State private var autoEQText = ""
    @State private var autoEQNameInput = ""
    @State private var autoEQError: String?
    @State private var autoEQSample: AutoEQProfile?
}

// MARK: - EQ Preset Library

struct EQPresetLibrary {
    struct Preset: Identifiable {
        let name: String
        let symbol: String
        let preampDb: Float
        let gains: [Float] // 15 ISO bands: 25, 40, 63, 100, 160, 250, 400, 630, 1k, 1.6k, 2.5k, 4k, 6.3k, 10k, 16k
        var id: String { name }
    }

    static let presets: [Preset] = [
        Preset(name: "Flat", symbol: "minus", preampDb: 0, gains: Array(repeating: 0, count: 15)),
        Preset(name: "Bass Boost", symbol: "speaker.wave.3.fill", preampDb: -3, gains: [6, 6, 5.5, 4.5, 3, 1.5, 0, 0, 0, 0, 0.5, 1, 1, 1.5, 2]),
        Preset(name: "Vocal Clarity", symbol: "music.mic", preampDb: -2, gains: [-2, -1.5, -1, 0, 1, 2.5, 4, 4.5, 4, 3, 2, 1.5, 1, 0, -1]),
        Preset(name: "Rock", symbol: "guitars.fill", preampDb: -3, gains: [4, 3.5, 2.5, 1, -1, -2, -1, 1.5, 3, 4, 4, 3, 2.5, 2, 1.5]),
        Preset(name: "Electronic", symbol: "waveform.path", preampDb: -3, gains: [5, 4.5, 3.5, 1.5, 0, -1.5, -1, 1, 2.5, 3, 3.5, 3, 2.5, 2, 1.5]),
        Preset(name: "Jazz", symbol: "wineglass.fill", preampDb: -2, gains: [3, 2.5, 1.5, 1, 0.5, 0, 0.5, 1, 1.5, 1.5, 2, 2.5, 2.5, 2, 1.5]),
        Preset(name: "Acoustic", symbol: "leaf.fill", preampDb: -2, gains: [2.5, 2.5, 2, 1.5, 1, 0.5, 1, 1.5, 2, 2.5, 2.5, 2, 1.5, 1.5, 1]),
        Preset(name: "Night", symbol: "moon.stars.fill", preampDb: -2, gains: [-3, -2.5, -1.5, 0, 1, 1.5, 1.5, 1, 0, -0.5, -1.5, -2, -2.5, -3, -3.5]),
        Preset(name: "Loudness", symbol: "waveform.badge.plus", preampDb: -4, gains: [6, 5, 3.5, 1.5, 0, -1.5, -2, -1.5, 0, 1, 2, 3, 4, 5, 5.5])
    ]
}

// MARK: - EQ Curve Shape

struct EQResponseShape: Shape {
    let bands: [EQBand]
    let preampDb: Float

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let count = max(bands.count, 2)
        let midY = rect.midY
        let maxDb: Float = 15
        let stepX = rect.width / CGFloat(count - 1)
        path.move(to: CGPoint(x: rect.minX, y: midY))
        for (idx, band) in bands.enumerated() {
            let x = rect.minX + stepX * CGFloat(idx)
            let gain = band.isBypassed ? 0 : (band.gainDb + preampDb * 0.35)
            let clamped = max(-maxDb, min(maxDb, gain))
            let y = midY - CGFloat(clamped / maxDb) * (rect.height * 0.44)
            let point = CGPoint(x: x, y: y)
            if idx == 0 {
                path.move(to: point)
            } else {
                let prevX = rect.minX + stepX * CGFloat(idx - 1)
                let prevGain = band.isBypassed ? 0 : (bands[idx - 1].gainDb + preampDb * 0.35)
                let prevY = midY - CGFloat(max(-maxDb, min(maxDb, prevGain)) / maxDb) * (rect.height * 0.44)
                let ctrl1 = CGPoint(x: prevX + stepX * 0.5, y: prevY)
                let ctrl2 = CGPoint(x: x - stepX * 0.5, y: y)
                path.addCurve(to: point, control1: ctrl1, control2: ctrl2)
            }
        }
        return path
    }
}

struct EQCurveView: View {
    let bands: [EQBand]
    let preampDb: Float
    let isEnabled: Bool

    @Environment(ThemeController.self) private var theme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(theme.mode == .light ? Color.white.opacity(0.4) : Color.black.opacity(0.24))

                // Grid lines
                Path { path in
                    for row in 1...3 {
                        let y = size.height * CGFloat(row) / 4
                        path.move(to: CGPoint(x: 8, y: y))
                        path.addLine(to: CGPoint(x: size.width - 8, y: y))
                    }
                    let midY = size.height / 2
                    path.move(to: CGPoint(x: 8, y: midY))
                    path.addLine(to: CGPoint(x: size.width - 8, y: midY))
                }
                .stroke(theme.hairline, style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))

                if isEnabled {
                    EQResponseShape(bands: bands, preampDb: preampDb)
                        .stroke(
                            LinearGradient(colors: [theme.accent, theme.accentSecondary, theme.palette.tertiary], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                        )
                        .shadow(color: theme.accent.opacity(0.6), radius: 8)
                    EQResponseShape(bands: bands, preampDb: preampDb)
                        .fill(
                            LinearGradient(
                                colors: [theme.accent.opacity(0.30), theme.accent.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .opacity(0.8)
                } else {
                    Text("EQ bypassed")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: bands.map(\.gainDb))
    }
}

// MARK: - Interactive Band Column

struct EQBandColumn: View {
    let band: EQBand
    let isEnabled: Bool
    let onGainChange: (Float) -> Void
    let onBypassToggle: () -> Void

    @Environment(ThemeController.self) private var theme
    @State private var isDragging = false

    private let trackHeight: CGFloat = 132
    private let maxGain: Float = 12

    var body: some View {
        VStack(spacing: 5) {
            Text(String(format: "%+.1f", band.gainDb))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(isDragging ? theme.accent : theme.secondaryText)
                .frame(height: 12)

            GeometryReader { geo in
                let half = geo.size.height / 2
                let offset = CGFloat(band.gainDb / maxGain) * (half - 6)
                let centerX = geo.size.width / 2
                ZStack {
                    Capsule()
                        .fill(theme.mode == .light ? Color.white.opacity(0.55) : Color.white.opacity(0.08))
                        .frame(width: 8, height: geo.size.height)
                        .position(x: centerX, y: half)
                    Capsule()
                        .fill(theme.hairline)
                        .frame(width: 18, height: 1.2)
                        .position(x: centerX, y: half)
                    Capsule()
                        .fill(isEnabled ? AnyShapeStyle(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(theme.secondaryText.opacity(0.5)))
                        .frame(width: 8, height: max(3, abs(offset)))
                        .position(x: centerX, y: half - offset / 2)

                    Circle()
                        .fill(isEnabled ? theme.accent : theme.secondaryText)
                        .frame(width: isDragging ? 22 : 18, height: isDragging ? 22 : 18)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                        .shadow(color: theme.accent.opacity(isEnabled ? 0.55 : 0), radius: 6)
                        .position(x: centerX, y: half - offset)
                        .opacity(band.isBypassed ? 0.35 : 1)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            let clampedY = min(max(value.location.y, 6), geo.size.height - 6)
                            let normalized = 0.5 - (clampedY / geo.size.height)
                            let raw = Float(normalized) * maxGain * 2
                            let snapped = (raw * 2).rounded() / 2
                            let clamped = max(-maxGain, min(maxGain, snapped))
                            if abs(clamped - band.gainDb) > 0.01 {
                                onGainChange(clamped)
                            }
                        }
                        .onEnded { _ in
                            isDragging = false
                        }
                )
            }
            .frame(width: 24, height: trackHeight)
            .accessibilityElement()
            .accessibilityLabel("\(bandLabel(band.frequencyHz)) band, \(String(format: "%.1f", band.gainDb)) decibels")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onGainChange(min(maxGain, band.gainDb + 0.5))
                case .decrement:
                    onGainChange(max(-maxGain, band.gainDb - 0.5))
                @unknown default:
                    break
                }
            }

            Button(action: onBypassToggle) {
                Text(bandLabel(band.frequencyHz))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(band.isBypassed ? theme.secondaryText.opacity(0.5) : theme.secondaryText)
                    .strikethrough(band.isBypassed)
                    .frame(width: 34)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(band.isBypassed ? "Enable" : "Bypass") \(bandLabel(band.frequencyHz)) band")
        }
        .opacity(isEnabled ? 1.0 : 0.85)
    }

    private func bandLabel(_ hz: Float) -> String {
        if hz >= 1000 {
            let k = hz / 1000
            return k.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(k))k" : String(format: "%.1fk", k)
        }
        return "\(Int(hz))"
    }
}

// MARK: - Live Spectrum Bars

struct SpectrumBarsView: View {
    let levels: [Float]

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
                let normalized = CGFloat(min(max(level, 0), 1))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [theme.accent, theme.accentSecondary, theme.palette.tertiary],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3, normalized * 56))
                    .opacity(0.35 + 0.65 * Double(normalized))
                    .animation(.easeOut(duration: 0.12), value: levels[index])
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
