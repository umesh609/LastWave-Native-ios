import Foundation
import SwiftUI

// MARK: - Remote Desktop Screen

/// Controls LastWave Desktop on the local network through its certificate-pinned LAN companion
/// (`CompanionClient`): pairing, now playing, queue, track search and two-way library sync.
struct RemoteDesktopView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var remote = RemoteDesktopManager.shared
    @State private var syncCoordinator = DesktopPlaybackSyncCoordinator.shared
    @State private var pairingCode = ""
    @State private var showScanner = false
    @State private var searchQuery = ""
    @State private var lastSubmittedQuery = ""
    @State private var suggestions: [CompanionSuggestion] = []
    @State private var localPositionMs: Double?
    @State private var localVolume: Double?
    @State private var isScrubbingPosition = false
    @State private var isScrubbingVolume = false

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                topBar
                header

                if let actionError = remote.actionError, !actionError.isEmpty {
                    ErrorBanner(message: actionError)
                }

                if !remote.isReady {
                    loadingCard
                } else if remote.address == nil {
                    pairingCard
                    guidanceCard
                } else {
                    deviceCard

                    if let connectionError = remote.connectionError,
                       !remote.isOnline,
                       connectionError != remote.actionError {
                        ErrorBanner(message: connectionError, retryTitle: "Try Again") {
                            Task { @MainActor in await remote.refreshNow() }
                        }
                    }

                    if remote.isOnline, let snapshot = remote.snapshot {
                        nowPlayingCard(snapshot)
                        playbackSyncCard
                        queueSection(snapshot)
                        searchCard
                        if snapshot.librarySyncEnabled {
                            librarySyncCard
                        }
                    } else if remote.isOnline {
                        LoadingShimmerCard(height: 160)
                    } else {
                        offlineCard
                    }
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, 48)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            AppBackdrop(
                accentColors: appModel.artworkMeshColors.isEmpty ? nil : appModel.artworkMeshColors,
                transitionKey: "remote-desktop"
            )
        }
        .task {
            remote.isRemoteScreenVisible = true
            remote.startMonitoring()
            await remote.refreshNow()
        }
        .onDisappear {
            remote.isRemoteScreenVisible = false
        }
        .fullScreenCover(isPresented: $showScanner) {
            scannerCover
        }
        .onChange(of: searchQuery) { _, newValue in
            let capped = Self.cappedQuery(newValue)
            if capped != newValue {
                searchQuery = capped
            }
        }
        .onChange(of: remote.snapshot?.positionMs) { _, _ in
            if !isScrubbingPosition, localPositionMs != nil {
                localPositionMs = nil
            }
        }
        .onChange(of: remote.snapshot?.volume) { _, _ in
            if !isScrubbingVolume, localVolume != nil {
                localVolume = nil
            }
        }
        .onChange(of: remote.snapshot?.current?.title) { _, _ in
            if !isScrubbingPosition { localPositionMs = nil }
            if !isScrubbingVolume { localVolume = nil }
        }
        .onChange(of: remote.actionError) { _, newValue in
            if newValue != nil {
                if !isScrubbingPosition { localPositionMs = nil }
                if !isScrubbingVolume { localVolume = nil }
            }
        }
        .onChange(of: remote.isOnline) { _, online in
            if !online { suggestions = [] }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: remote.isOnline)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: remote.address)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: remote.isPairing)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: remote.snapshot?.current?.title)
    }

    // MARK: Top Bar & Header

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 38))
            .accessibilityLabel("Close Remote Desktop")

            Spacer()

            if remote.isCommanding {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.accent)
                    .accessibilityLabel("Sending command to desktop")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Remote Desktop")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.primaryText)
            Text("Control LastWave Desktop's playback, queue and library over local Wi-Fi.")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Loading

    private var loadingCard: some View {
        SurfaceCard(cornerRadius: 26, padding: 18) {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(theme.accent)
                Text("Checking saved desktop pairing...")
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Pairing

    private var pairingCard: some View {
        SurfaceCard(cornerRadius: 28, padding: 18, animated: true) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.2))
                            .frame(width: 46, height: 46)
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pair LastWave Desktop")
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("Open Settings in LastWave Desktop, choose Desktop remote, and show its pairing QR code.")
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button {
                    showScanner = true
                } label: {
                    Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                .allowsHitTesting(!remote.isPairing)
                .accessibilityHint("Opens the camera to scan the QR code shown in LastWave Desktop")

                HStack(spacing: 10) {
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)
                    Text("or paste the pairing code")
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)
                }

                InputField(
                    title: "Pairing code",
                    placeholder: "LW1|192.168.x.x:47457|...",
                    isSecure: true,
                    text: $pairingCode
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    startPairing()
                } label: {
                    HStack(spacing: 8) {
                        if remote.isPairing {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "link")
                        }
                        Text(remote.isPairing ? "Pairing..." : "Pair Desktop")
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                .disabled(remote.isPairing)
                .accessibilityLabel(remote.isPairing ? "Pairing with LastWave Desktop" : "Pair with LastWave Desktop")
            }
        }
    }

    private var guidanceCard: some View {
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Before you pair", systemImage: "info.circle.fill")
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                guidanceRow(
                    number: "1",
                    text: "Open LastWave Desktop and turn on Desktop remote in Settings."
                )
                guidanceRow(
                    number: "2",
                    text: "Keep this iPhone and the desktop on the same Wi-Fi. Guest networks, VPNs and AP isolation can block the connection."
                )
                guidanceRow(
                    number: "3",
                    text: "Scan the desktop's QR code or paste the full LW1 code. Pairing codes expire after two minutes and work once."
                )
            }
        }
    }

    private func guidanceRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(.caption, weight: .heavy))
                .foregroundStyle(theme.accent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(theme.accent.opacity(0.16)))
            Text(text)
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Paired Device

    private var deviceCard: some View {
        SurfaceCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill((remote.isOnline ? Color.green : Color.orange).opacity(0.18))
                            .frame(width: 44, height: 44)
                        Image(systemName: remote.isOnline ? "display" : "desktopcomputer")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(remote.isOnline ? Color.green : Color.orange)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LastWave Desktop")
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(remote.address ?? "Paired desktop")
                            .font(.system(.caption, design: .monospaced, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    StatusBadge(
                        text: remote.isOnline ? "Online" : "Offline",
                        symbol: remote.isOnline ? "checkmark.circle.fill" : "wifi.slash",
                        tint: remote.isOnline ? .green : .orange
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in await remote.refreshNow() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                    .accessibilityLabel("Refresh desktop state")

                    Button {
                        remote.forget()
                        pairingCode = ""
                        suggestions = []
                    } label: {
                        Label("Forget", systemImage: "trash")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
                    .accessibilityLabel("Forget this desktop and remove its pairing")
                }
            }
        }
    }

    private var offlineCard: some View {
        EmptyStateCard(
            symbol: "wifi.slash",
            title: "Waiting for LastWave Desktop",
            message: "Make sure LastWave Desktop is open, Desktop remote is enabled, and both devices are on the same Wi-Fi network. LastWave keeps reconnecting automatically.",
            actionTitle: "Try Again"
        ) {
            Task { @MainActor in await remote.refreshNow() }
        }
    }

    // MARK: Scanner Cover

    private var scannerCover: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
                .ignoresSafeArea()
            CompanionQRScannerView(
                onCode: { code in
                    handleScannedCode(code)
                },
                onFailure: { message in
                    handleScannerFailure(message)
                }
            )
            .ignoresSafeArea()

            Button {
                showScanner = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(SurfaceBackground(cornerRadius: 22, tint: theme.accent, intensity: 0.5, elevation: 0.6))
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .padding(.trailing, 16)
            .accessibilityLabel("Close QR code scanner")
        }
    }

    private func startPairing() {
        guard !remote.isPairing else { return }
        let code = pairingCode
        Task { @MainActor in
            await remote.pair(code: code)
            if remote.isPaired {
                pairingCode = ""
            }
        }
    }

    private func handleScannedCode(_ code: String) {
        showScanner = false
        pairingCode = code
        Task { @MainActor in
            await remote.pair(code: code)
            if remote.isPaired {
                pairingCode = ""
            }
        }
    }

    private func handleScannerFailure(_ message: String) {
        showScanner = false
        remote.actionError = message
    }

    // MARK: Now Playing

    private func nowPlayingCard(_ snapshot: CompanionSnapshot) -> some View {
        let current = snapshot.current
        let durationMs = max(snapshot.durationMs, current?.durationMs ?? 0)
        let sliderUpperBound = Double(max(durationMs, 1))
        let positionMs = min(max(localPositionMs ?? Double(snapshot.positionMs), 0), sliderUpperBound)
        let volume = min(max(localVolume ?? snapshot.volume, 0), 1)
        let controlsEnabled = remote.canControl
        let online = remote.isOnline
        let hasTrack = current != nil

        return SurfaceCard(cornerRadius: 30, padding: 18, tint: theme.accent, animated: true) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text("Now Playing")
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer(minLength: 8)
                    if snapshot.isBuffering {
                        StatusBadge(text: "Buffering", symbol: "hourglass", tint: .orange)
                    } else if snapshot.isPlaying {
                        StatusBadge(text: "Playing", symbol: "waveform", tint: .green)
                    } else {
                        StatusBadge(text: "Paused", symbol: "pause.fill", tint: theme.secondaryText)
                    }
                }

                if let current {
                    HStack(alignment: .center, spacing: 14) {
                        ArtworkImage(
                            url: current.artworkURL?.absoluteString,
                            cornerRadius: 18,
                            symbol: "music.note",
                            size: 72
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(current.title)
                                .font(.system(.headline, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(2)
                            Text(current.artist)
                                .font(.system(.subheadline, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                            if !current.album.isEmpty {
                                Text(current.album)
                                    .font(.system(.caption))
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(theme.accent.opacity(0.16))
                                .frame(width: 56, height: 56)
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nothing playing")
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(theme.primaryText)
                            Text("Start playback on LastWave Desktop or pick a track from its queue below.")
                                .font(.system(.caption))
                                .foregroundStyle(theme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }

                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { positionMs },
                            set: { newValue in
                                localPositionMs = newValue
                            }
                        ),
                        in: 0...sliderUpperBound,
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbingPosition = true
                            } else {
                                isScrubbingPosition = false
                                let target = Int64(max(0, min(localPositionMs ?? positionMs, sliderUpperBound)))
                                localPositionMs = nil
                                remote.seek(toMs: target)
                            }
                        }
                    )
                    .tint(theme.accent)
                    .disabled(!online || !hasTrack || durationMs <= 0)
                    .accessibilityLabel("Desktop playback position")
                    .accessibilityValue("\(formatTime(Int64(positionMs))) of \(formatTime(durationMs))")

                    HStack {
                        Text(formatTime(Int64(positionMs)))
                        Spacer()
                        Text(formatTime(durationMs))
                    }
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                }

                HStack(spacing: 24) {
                    Button {
                        remote.previous()
                    } label: {
                        Image(systemName: "backward.fill")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 46, tint: theme.accent))
                    .disabled(!controlsEnabled)
                    .opacity(controlsEnabled ? 1 : 0.5)
                    .accessibilityLabel("Previous track on desktop")

                    Button {
                        remote.togglePlayPause()
                    } label: {
                        Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 64, tint: theme.accent))
                    .disabled(!controlsEnabled)
                    .opacity(controlsEnabled ? 1 : 0.5)
                    .accessibilityLabel(snapshot.isPlaying ? "Pause on desktop" : "Play on desktop")

                    Button {
                        remote.next()
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 46, tint: theme.accent))
                    .disabled(!controlsEnabled)
                    .opacity(controlsEnabled ? 1 : 0.5)
                    .accessibilityLabel("Next track on desktop")
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    Image(systemName: volumeIconName(for: volume))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    Slider(
                        value: Binding(
                            get: { volume },
                            set: { newValue in
                                localVolume = newValue
                            }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbingVolume = true
                            } else {
                                isScrubbingVolume = false
                                let target = min(max(localVolume ?? volume, 0), 1)
                                localVolume = nil
                                remote.setVolume(target)
                            }
                        }
                    )
                    .tint(theme.accent)
                    .disabled(!online)
                    .accessibilityLabel("Desktop volume")
                    .accessibilityValue("\(Int((volume * 100).rounded())) percent")
                    Text("\(Int((volume * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    // MARK: Playback Sync

    private var playbackSyncCard: some View {
        let sync = syncCoordinator
        let isSyncing = sync.mode == .followDesktop || sync.followDesktopActive
        let canContinueOnPhone = remote.isOnline && remote.snapshot?.current != nil && !sync.isTransferring
        let canContinueOnDesktop = remote.isOnline && appModel.playback.state.currentTrack != nil && !sync.isTransferring && !remote.isTransferringToDesktop

        return SurfaceCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.18))
                            .frame(width: 44, height: 44)
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Playback Sync")
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(sync.statusText)
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if sync.isTransferring {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.accent)
                            .accessibilityLabel("Transferring playback")
                    } else if isSyncing {
                        StatusBadge(text: "Synced", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }

                FlowLayout(spacing: 8) {
                    ForEach(DesktopPlaybackSyncMode.allCases) { mode in
                        ChoiceChip(
                            title: mode.title,
                            systemImage: mode.symbol,
                            isSelected: sync.mode == mode,
                            tint: theme.accent
                        ) {
                            sync.setMode(mode)
                        }
                        .accessibilityLabel("\(mode.title) desktop playback sync")
                        .accessibilityAddTraits(sync.mode == mode ? .isSelected : [])
                    }
                }

                Text(sync.mode.detail)
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    StatusBadge(
                        text: "Last output: \(sync.preferredOutput.title)",
                        symbol: sync.preferredOutput.symbol,
                        tint: theme.accent
                    )
                    StatusBadge(
                        text: sync.mode == .independent ? "No prompts" : "Asks when songs change",
                        symbol: sync.mode == .independent ? "bell.slash.fill" : "bell.badge.fill",
                        tint: sync.mode == .independent ? theme.secondaryText : .orange
                    )
                }

                VStack(spacing: 8) {
                    Button {
                        sync.continueOnPhoneNow()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "iphone")
                            Text("Continue Desktop on iPhone")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.left")
                                .font(.system(size: 11, weight: .bold))
                                .opacity(0.75)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                    .disabled(!canContinueOnPhone)
                    .opacity(canContinueOnPhone ? 1 : 0.55)
                    .accessibilityLabel("Continue the desktop song on this iPhone")
                    .accessibilityHint("Loads the desktop's current song and queue on this iPhone at the same position and keeps them in sync")

                    Button {
                        sync.continueOnDesktop()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "desktopcomputer")
                            Text("Continue iPhone on Desktop")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .bold))
                                .opacity(0.75)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                    .disabled(!canContinueOnDesktop)
                    .opacity(canContinueOnDesktop ? 1 : 0.55)
                    .accessibilityLabel("Continue this iPhone's song on LastWave Desktop")
                    .accessibilityHint("Finds the same song on the desktop, adds it to the desktop queue, jumps to the same position and pauses this iPhone")
                }

                Text("Continuity transfers the current song, its queue and exact position between this iPhone and LastWave Desktop — pick up on either device where you left off.")
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    sync.promptNow()
                } label: {
                    Label("Compare & Sync Now", systemImage: "arrow.left.arrow.right")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                .disabled(!remote.isOnline || sync.mode == .independent)
                .opacity(remote.isOnline && sync.mode != .independent ? 1 : 0.55)
                .accessibilityLabel("Compare the songs on this iPhone and LastWave Desktop and choose how to sync")
            }
        }
    }

    // MARK: Queue

    @ViewBuilder
    private func queueSection(_ snapshot: CompanionSnapshot) -> some View {
        let queue = snapshot.queue ?? []
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Desktop Queue",
                subtitle: queue.isEmpty ? "Nothing queued on LastWave Desktop" : "\(queue.count) tracks · Version \(snapshot.queueVersion)"
            )
            if queue.isEmpty {
                EmptyStateCard(
                    symbol: "music.note.list",
                    title: "Queue is empty",
                    message: "Add tracks with search below, or start a queue on LastWave Desktop."
                )
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(Array(queue.enumerated()), id: \.offset) { index, track in
                        queueRow(track: track, index: index, snapshot: snapshot)
                    }
                }
            }
        }
    }

    private func queueRow(track: CompanionTrack, index: Int, snapshot: CompanionSnapshot) -> some View {
        let isCurrent = snapshot.currentIndex == index
        let canSelect = remote.canControl && !isCurrent

        return Button {
            remote.selectQueueItem(at: index)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.accent.opacity(isCurrent ? 0.24 : 0.10))
                        .frame(width: 40, height: 40)
                    if isCurrent {
                        PlayingBarsView(isAnimating: snapshot.isPlaying, color: theme.accent, barCount: 3)
                    } else {
                        Text("\(index + 1)")
                            .font(.system(.caption, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if isCurrent {
                    StatusBadge(text: "Current", symbol: "speaker.wave.2.fill", tint: theme.accent)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(theme.accent.opacity(0.14)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .cardSurface(
                cornerRadius: 20,
                tint: isCurrent ? theme.accent : nil,
                intensity: 0.7,
                elevation: 0.5
            )
            .opacity(canSelect || isCurrent ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!canSelect)
        .accessibilityLabel("\(track.title) by \(track.artist)")
        .accessibilityHint(isCurrent ? "Currently playing on the desktop" : "Plays this track on the desktop")
    }

    // MARK: Search

    private var searchCard: some View {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let canSearch = remote.isOnline && !remote.isSearching && !trimmedQuery.isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Add Tracks",
                subtitle: "Search YouTube Music through LastWave Desktop and add to its queue"
            )

            SearchInputField(
                placeholder: "Song, artist or album",
                text: $searchQuery,
                submitLabel: .search,
                onSubmit: { runSearch() }
            )

            Button {
                runSearch()
            } label: {
                HStack(spacing: 8) {
                    if remote.isSearching {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                    Text(remote.isSearching ? "Searching..." : "Search Desktop")
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
            .disabled(!canSearch)
            .opacity(canSearch ? 1 : 0.55)
            .accessibilityLabel(remote.isSearching ? "Searching LastWave Desktop" : "Search LastWave Desktop")

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            ChoiceChip(
                                title: suggestion.text,
                                systemImage: "sparkles",
                                tint: theme.accent
                            ) {
                                selectSuggestion(suggestion)
                            }
                            .accessibilityLabel("Search for \(suggestion.query)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            searchResultsView
        }
        .task(id: searchQuery) {
            await loadSuggestions(for: searchQuery)
        }
    }

    @ViewBuilder
    private var searchResultsView: some View {
        if remote.isSearching {
            VStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    LoadingShimmerCard(height: 58)
                }
            }
        } else if remote.hasSearched {
            if remote.searchResults.isEmpty {
                EmptyStateCard(
                    symbol: "magnifyingglass",
                    title: "No desktop results",
                    message: "LastWave Desktop couldn't find “\(lastSubmittedQuery)” in YouTube Music. Try another title or artist.",
                    actionTitle: "Clear Search"
                ) {
                    searchQuery = ""
                    lastSubmittedQuery = ""
                    suggestions = []
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(remote.searchResults.count) results for “\(lastSubmittedQuery)”")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                    ForEach(remote.searchResults) { track in
                        searchResultRow(track)
                    }
                }
            }
        }
    }

    private func searchResultRow(_ track: CompanionSearchTrack) -> some View {
        let canAdd = remote.canControl
        let subtitle = track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)"

        return HStack(spacing: 12) {
            ArtworkImage(
                url: track.artworkURL?.absoluteString,
                cornerRadius: 12,
                symbol: "music.note",
                size: 46
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if track.durationMs > 0 {
                Text(formatTime(track.durationMs))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }
            Button {
                remote.addSearchResult(track)
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 36, tint: theme.accent))
            .disabled(!canAdd)
            .opacity(canAdd ? 1 : 0.5)
            .accessibilityLabel("Add \(track.title) to the desktop queue")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .cardSurface(cornerRadius: 20, intensity: 0.7, elevation: 0.5)
    }

    // MARK: Library Sync

    private var librarySyncCard: some View {
        let canSync = remote.isOnline && !remote.isSyncingLibrary && !remote.isPairing

        return SurfaceCard(cornerRadius: 26, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.18))
                            .frame(width: 44, height: 44)
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Library Sync")
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("Two-way sync with LastWave Desktop: favorites and playlists travel both ways. Large libraries are split into batches automatically.")
                            .font(.system(.caption))
                            .foregroundStyle(theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                FlowLayout(spacing: 8) {
                    StatusBadge(
                        text: "\(appModel.favorites.count) favorites",
                        symbol: "heart.fill",
                        tint: .pink
                    )
                    StatusBadge(
                        text: "\(appModel.syncedPlaylists.count) playlists",
                        symbol: "music.note.list",
                        tint: theme.accent
                    )
                    if remote.librarySyncComplete {
                        StatusBadge(text: "Synced", symbol: "checkmark.circle.fill", tint: .green)
                    }
                }

                Button {
                    Task { @MainActor in
                        await remote.syncLibrary(with: appModel)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if remote.isSyncingLibrary {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        Text(remote.isSyncingLibrary ? "Syncing Library..." : "Sync Library")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .opacity(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                .disabled(!canSync)
                .opacity(canSync ? 1 : 0.55)
                .accessibilityLabel(remote.isSyncingLibrary ? "Syncing library with LastWave Desktop" : "Sync library with LastWave Desktop")
            }
        }
    }

    // MARK: Actions & Helpers

    private func runSearch(_ explicitQuery: String? = nil) {
        let raw = explicitQuery ?? searchQuery
        let query = Self.cappedQuery(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard remote.isOnline, !query.isEmpty, !remote.isSearching else { return }
        if searchQuery != query {
            searchQuery = query
        }
        lastSubmittedQuery = query
        suggestions = []
        Task { @MainActor in
            await remote.search(query: query)
        }
    }

    private func selectSuggestion(_ suggestion: CompanionSuggestion) {
        let query = Self.cappedQuery(suggestion.query)
        searchQuery = query
        suggestions = []
        runSearch(query)
    }

    private func loadSuggestions(for rawQuery: String) async {
        let query = Self.cappedQuery(rawQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard remote.isOnline, !query.isEmpty, query != lastSubmittedQuery else {
            if query.isEmpty {
                suggestions = []
            }
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(250))
        } catch {
            return
        }
        guard !Task.isCancelled,
              searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        let loaded = await remote.suggestions(for: query)
        guard !Task.isCancelled,
              searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        suggestions = loaded
    }

    /// Caps the query at 80 UTF-8 bytes (the desktop rejects anything over 320 bytes, the Android
    /// client caps the UI at 80 characters; byte-capping keeps both happy without splitting graphemes).
    private static func cappedQuery(_ raw: String) -> String {
        var result = ""
        var bytes = 0
        for character in raw {
            let size = String(character).utf8.count
            if bytes + size > 80 { break }
            result.append(character)
            bytes += size
        }
        return result
    }

    private func formatTime(_ ms: Int64) -> String {
        let totalSeconds = max(0, ms) / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%lld:%02lld", minutes, seconds)
    }

    private func volumeIconName(for volume: Double) -> String {
        if volume < 0.01 { return "speaker.slash.fill" }
        if volume < 0.45 { return "speaker.wave.1.fill" }
        return "speaker.wave.2.fill"
    }
}
