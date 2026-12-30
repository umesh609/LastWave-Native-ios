import SwiftUI


struct AccountsView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expanded: Set<String> = []
    @State private var busyAction: String?
    @State private var appleMusicBusy = false
    @State private var showSpotifyAdvanced = false

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                topBar
                header
                if let error = appModel.playback.authState.lastSyncError {
                    ErrorBanner(message: error)
                }
                spotifyCard
                youtubeMusicCard
                appleMusicCard
                lastFmCard
                discordCard
                listenTogetherCard
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, 56)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .task { await appModel.refreshLibrary() }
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
            if appModel.playback.authState.isSyncing {
                HStack(spacing: 6) {
                    ProgressView().tint(theme.accentOnBackground)
                    Text("Syncing…")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Account Connections")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.primaryText)
            Text("Sync libraries, scrobble to Last.fm, show Discord Rich Presence and import from Apple Music. Credentials stay in the iOS Keychain or the App Group.")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    private var spotifyCard: some View {
        let account = appModel.playback.authState.spotifyAccount
        return connectionCard(
            key: "spotify",
            title: "Spotify",
            symbol: "waveform",
            tint: Color(hex: 0x1ED760),
            connected: account != nil,
            status: account.map { "\($0.displayName)\($0.isPremium ? " · Premium" : "")" } ?? "Import Liked Songs, playlists and Canvas art"
        ) {
            if let account {
                VStack(spacing: 10) {
                    infoRow(label: "Account ID", value: account.userId)
                    HStack(spacing: 10) {
                        Button {
                            run("spotify-sync") { await appModel.syncSpotifyContent() }
                        } label: {
                            Label("Sync Library", systemImage: "arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color(hex: 0x1ED760), prominent: true))

                        Button {
                            run("spotify-off") { await appModel.disconnectSpotify() }
                        } label: {
                            Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
                    }
                }
            } else if expanded.contains("spotify") {
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        run("spotify-web") { await appModel.connectSpotifyWithWebLogin() }
                    } label: {
                        Label("Sign In with Spotify", systemImage: "safari.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color(hex: 0x1ED760), prominent: true))
                    .disabled(appModel.playback.authState.isSyncing)

                    Text("One-time sign-in — saves your session securely in Keychain until you disconnect. Enables playlists, Liked Songs & Spotify Canvas without a developer account.")
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            showSpotifyAdvanced.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showSpotifyAdvanced ? "chevron.up" : "wrench.and.screwdriver")
                                .font(.system(size: 12, weight: .semibold))
                            Text(showSpotifyAdvanced ? "Hide Advanced Options" : "Advanced: Token / Cookie / PKCE")
                                .font(.system(.caption, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText, prominent: false))

                    if showSpotifyAdvanced {
                        VStack(alignment: .leading, spacing: 12) {
                            InputField(
                                title: "Bearer token or sp_dc cookie",
                                placeholder: "BQB… access token or sp_dc=…",
                                isSecure: true,
                                text: binding(\.spotifyTokenInput)
                            )
                            Button {
                                run("spotify-import") { await appModel.importSpotifyToken() }
                            } label: {
                                Label("Import Token & Sync Library", systemImage: "key.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color(hex: 0x1ED760)))
                            .disabled(appModel.spotifyTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appModel.playback.authState.isSyncing)

                            InputField(
                                title: "Optional: Spotify Client ID (OAuth PKCE)",
                                placeholder: "Client ID from developer.spotify.com",
                                text: binding(\.spotifyClientId)
                            )
                            Button {
                                run("spotify-pkce") { await appModel.connectSpotifyWithPKCE() }
                            } label: {
                                Label("Sign In with PKCE", systemImage: "lock.shield")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.secondaryText))
                            .disabled(appModel.spotifyClientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appModel.playback.authState.isSyncing)
                        }
                    }
                }
            }
        }
    }


    private var youtubeMusicCard: some View {
        let account = appModel.playback.authState.youtubeAccount
        return connectionCard(
            key: "youtube",
            title: "YouTube Music",
            symbol: "play.fill",
            tint: Color(hex: 0xFF0033),
            connected: account != nil,
            status: account.map { $0.displayName } ?? "Sync liked songs, playlists and history"
        ) {
            if account != nil {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            run("ytm-sync") { await appModel.syncYouTubeMusic() }
                        } label: {
                            Label("Sync Library & History", systemImage: "arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: Color(hex: 0xFF0033), prominent: true))

                        Button {
                            run("ytm-off") { await appModel.disconnectYouTubeMusic() }
                        } label: {
                            Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
                    }
                }
            } else if expanded.contains("youtube") {
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        run("ytm-weblogin") { await appModel.connectYouTubeMusicWithWebLogin() }
                    } label: {
                        Label("Sign In with YouTube Music", systemImage: "safari.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(appModel.playback.authState.isSyncing)

                    HStack(spacing: 8) {
                        Rectangle().fill(theme.hairline).frame(height: 0.6)
                        Text("or paste cookie header")
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                            .fixedSize()
                        Rectangle().fill(theme.hairline).frame(height: 0.6)
                    }

                    InputField(
                        title: "Cookie header",
                        placeholder: "SAPISID=…; __Secure-3PAPISID=…; SID=…",
                        isSecure: true,
                        text: binding(\.ytCookieInput)
                    )
                    InputField(
                        title: "Auth user index",
                        placeholder: "0",
                        text: binding(\.ytAuthUserInput)
                    )
                    Button {
                        run("ytm-connect") { await appModel.connectYouTubeMusic() }
                    } label: {
                        Label("Connect & Sync Library", systemImage: "link")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(
                        appModel.ytCookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || appModel.playback.authState.isSyncing
                    )
                    Text("Use a secondary account cookie. LastWave stores it in the Keychain and never sends it to any server other than Google.")
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }


    private var appleMusicCard: some View {
        connectionCard(
            key: "appleMusic",
            title: "Apple Music",
            symbol: "apple.logo",
            tint: Color(hex: 0xFA2D48),
            connected: !appModel.syncedPlaylists.filter { $0.provider == .appleMusic }.isEmpty,
            status: "Import your Apple Music playlists into Library"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    appleMusicBusy = true
                    Task { @MainActor in
                        await appModel.importAppleMusic()
                        appleMusicBusy = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if appleMusicBusy {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "square.and.arrow.down.fill")
                        }
                        Text(appleMusicBusy ? "Importing…" : "Import Apple Music Playlists")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(appleMusicBusy)

                Text("Apple Music access is requested through MusicKit on first import. Imported playlists appear in Library → Playlists and stream through LastWave's lossless pipeline.")
                    .font(.system(.caption2))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }


    private var lastFmCard: some View {
        let username = appModel.playback.authState.lastFmUsername
        return connectionCard(
            key: "lastfm",
            title: "Last.fm",
            symbol: "waveform.path.ecg",
            tint: Color(hex: 0xB90000),
            connected: username != nil,
            status: username.map { "Scrobbling as \($0)" } ?? "Scrobble tracks after 50% or 4 minutes"
        ) {
            if username != nil {
                Button {
                    run("lastfm-off") { await appModel.disconnectLastFM() }
                } label: {
                    Label("Disconnect Last.fm", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
            } else if expanded.contains("lastfm") {
                VStack(alignment: .leading, spacing: 12) {
                    InputField(title: "API Key", placeholder: "Last.fm API key", isSecure: true, text: binding(\.lastFmApiKey))
                    InputField(title: "API Secret", placeholder: "Shared secret", isSecure: true, text: binding(\.lastFmApiSecret))
                    InputField(title: "Username", placeholder: "Last.fm username", keyboard: .emailAddress, text: binding(\.lastFmUsernameInput))
                    InputField(title: "Password", placeholder: "Last.fm password", isSecure: true, text: binding(\.lastFmPasswordInput))
                    Button {
                        run("lastfm-connect") { await appModel.connectLastFM() }
                    } label: {
                        Label("Authenticate & Start Scrobbling", systemImage: "scalemass.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(appModel.lastFmUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appModel.lastFmPasswordInput.isEmpty)
                }
            }
        }
    }


    private var discordCard: some View {
        let connected = appModel.playback.authState.isDiscordConnected
        return connectionCard(
            key: "discord",
            title: "Discord Rich Presence",
            symbol: "bubble.left.and.bubble.right.fill",
            tint: Color(hex: 0x5865F2),
            connected: connected,
            status: connected ? "Showing what you're listening to" : "Share the current track in your Discord status"
        ) {
            if connected {
                Button {
                    run("discord-off") { await appModel.disconnectDiscord() }
                } label: {
                    Label("Disconnect Discord", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: .red))
            } else if expanded.contains("discord") {
                VStack(alignment: .leading, spacing: 12) {
                    InputField(
                        title: "Discord bot token",
                        placeholder: "Bot token with presence update scope",
                        isSecure: true,
                        text: binding(\.discordTokenInput)
                    )
                    Button {
                        run("discord-connect") { await appModel.connectDiscord() }
                    } label: {
                        Label("Connect Rich Presence", systemImage: "link")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(appModel.discordTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Uses the official Gateway v10 WebSocket (`wss://gateway.discord.gg`). Presence updates automatically on play, pause and track change.")
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }


    private var listenTogetherCard: some View {
        let active = appModel.playback.state.isJamActive
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.accent)
                        .frame(width: 44, height: 44)
                    Image(systemName: "person.2.wave.2.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Listen Together")
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text(active ? "Room \(appModel.playback.authState.jamRoomCode ?? "—") · \(appModel.playback.authState.jamParticipants.count) listener(s)" : "Create or join a Jam room to listen in sync")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                if active {
                    StatusBadge(text: "Live", symbol: "dot.radiowaves.left.and.right", tint: .green)
                }
            }
            NavigationLink {
                ListenTogetherView()
            } label: {
                Label(active ? "Open Jam Room" : "Set Up Listen Together", systemImage: "person.2.wave.2")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(ProminentButtonStyle())
        }
        .padding(16)
        .cardSurface(cornerRadius: 28, tint: theme.palette.tertiary, animated: true, elevation: 1.0)
    }


    private func connectionCard<Content: View>(
        key: String,
        title: String,
        symbol: String,
        tint: Color,
        connected: Bool,
        status: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isOpen = expanded.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                guard !connected else { return }
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    if isOpen { expanded.remove(key) } else { expanded.insert(key) }
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(tint.opacity(0.9))
                            .frame(width: 44, height: 44)
                        Image(systemName: symbol)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text(status)
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    if connected {
                        StatusBadge(text: "Connected", symbol: "checkmark.circle.fill", tint: .green)
                    } else {
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(theme.surfaceTint))
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.98)
            .accessibilityLabel("\(title), \(connected ? "connected" : "not connected")")

            if connected || isOpen {
                if busyAction?.hasPrefix(busyPrefix(key)) == true {
                    HStack(spacing: 8) {
                        ProgressView().tint(theme.accentOnSurface)
                        Text("Working…")
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 28, tint: tint, intensity: 0.7, elevation: 0.9)
    }

    private func busyPrefix(_ key: String) -> String {
        switch key {
        case "spotify": return "spotify"
        case "youtube": return "ytm"
        case "lastfm": return "lastfm"
        case "discord": return "discord"
        default: return key
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            Spacer()
            Text(value)
                .font(.system(.caption, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
        }
    }


    private func binding(_ keyPath: ReferenceWritableKeyPath<LastWaveAppModel, String>) -> Binding<String> {
        Binding(
            get: { appModel[keyPath: keyPath] },
            set: { appModel[keyPath: keyPath] = $0 }
        )
    }

    private func run(_ action: String, _ work: @escaping @MainActor () async -> Void) {
        busyAction = action
        Task { @MainActor in
            await work()
            if busyAction == action { busyAction = nil }
        }
    }
}
