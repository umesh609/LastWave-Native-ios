import SwiftUI
import UIKit

// MARK: - Listen Together (Jam)

struct ListenTogetherView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var copied = false

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                topBar
                header
                if let code = appModel.playback.authState.jamRoomCode {
                    activeRoom(code)
                } else {
                    lobby
                }
                if let error = appModel.jamError {
                    ErrorBanner(message: error)
                }
                howItWorks
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, 56)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(GlassIconButtonStyle(size: 38))
            .accessibilityLabel("Back")
            Spacer()
            if appModel.isJamBusy {
                ProgressView().tint(theme.accent)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Listen Together")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.primaryText)
            Text("Create a Jam room and share the code. Everyone hears the same track, the same position, at the same time.")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Active Room

    private func activeRoom(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            LiquidGlassCard(cornerRadius: 30, padding: 18, tint: theme.palette.tertiary, animated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ROOM CODE")
                                .font(.system(size: 10, weight: .heavy, design: .rounded))
                                .foregroundStyle(theme.accent)
                            Text(code)
                                .font(.system(size: 38, weight: .heavy, design: .monospaced))
                                .foregroundStyle(theme.primaryText)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = code
                            copied = true
                            appModel.showToast("Room code copied")
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.6))
                                copied = false
                            }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                        .accessibilityLabel("Copy room code \(code)")
                    }

                    Text("Share this code with friends. They open Listen Together, enter the code and their name, then join.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        StatusBadge(
                            text: appModel.playback.state.isPlaying ? "Playing in sync" : "Paused in sync",
                            symbol: appModel.playback.state.isPlaying ? "waveform" : "pause.fill",
                            tint: theme.accent
                        )
                        StatusBadge(
                            text: "\(appModel.playback.authState.jamParticipants.count) connected",
                            symbol: "person.2.fill",
                            tint: theme.accentSecondary
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Listeners", subtitle: "Everyone in this Jam room")
                ForEach(appModel.playback.authState.jamParticipants) { participant in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [theme.accent.opacity(0.9), theme.accentSecondary.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 38, height: 38)
                            Text(String(participant.displayName.prefix(1)).uppercased())
                                .font(.system(.subheadline, design: .rounded, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(participant.displayName)
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                            Text(participant.isHost ? "Host · playback leader" : "Listener")
                                .font(.system(.caption2, design: .rounded, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer()
                        if participant.isHost {
                            StatusBadge(text: "Host", symbol: "crown.fill", tint: .orange)
                        }
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 22, tint: theme.accent, intensity: 0.6, elevation: 0.6)
                }
                if appModel.playback.authState.jamParticipants.isEmpty {
                    Text("Waiting for listeners to join…")
                        .font(.system(.footnote, design: .rounded, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.vertical, 6)
                }
            }

            Button {
                Task { @MainActor in await appModel.leaveJamRoom() }
            } label: {
                Label("Leave Jam Room", systemImage: "phone.down.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(GlassCapsuleButtonStyle(tint: .red, prominent: true))
            .disabled(appModel.isJamBusy)
        }
    }

    // MARK: Lobby

    private var lobby: some View {
        VStack(alignment: .leading, spacing: 16) {
            LiquidGlassCard(cornerRadius: 28, padding: 16, animated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Your display name", systemImage: "person.fill")
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                    GlassInputField(
                        title: "Visible to other listeners",
                        placeholder: "e.g. Krishna",
                        text: Binding(
                            get: { appModel.jamDisplayName },
                            set: { appModel.jamDisplayName = $0 }
                        )
                    )
                    Button {
                        Task { @MainActor in await appModel.createJamRoom() }
                    } label: {
                        HStack(spacing: 8) {
                            if appModel.isJamBusy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "plus.circle.fill")
                            }
                            Text("Create Jam Room")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(ProminentGlassButtonStyle())
                    .disabled(appModel.isJamBusy || appModel.jamDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            HStack(spacing: 8) {
                Rectangle().fill(theme.hairline).frame(height: 0.6)
                Text("or join with a code")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize()
                Rectangle().fill(theme.hairline).frame(height: 0.6)
            }

            LiquidGlassCard(cornerRadius: 28, padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    GlassInputField(
                        title: "Room code or invite link",
                        placeholder: "e.g. A1B2C3",
                        text: Binding(
                            get: { appModel.jamJoinCode },
                            set: { appModel.jamJoinCode = $0.uppercased() }
                        )
                    )
                    Button {
                        Task { @MainActor in await appModel.joinJamRoom() }
                    } label: {
                        HStack(spacing: 8) {
                            if appModel.isJamBusy {
                                ProgressView().tint(theme.primaryText)
                            } else {
                                Image(systemName: "person.2.wave.2.fill")
                            }
                            Text("Join Jam Room")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                    }
                    .buttonStyle(GlassCapsuleButtonStyle(tint: theme.accent, prominent: true))
                    .disabled(appModel.isJamBusy || appModel.jamJoinCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appModel.jamDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    // MARK: Info

    private var howItWorks: some View {
        LiquidGlassCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Label("How Jam works", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                jamStep(1, "The host creates a room and shares the 6-character code.")
                jamStep(2, "Playback state (track, position, play/pause) is broadcast over WebSocket.")
                jamStep(3, "Listeners follow the host and see everyone in the room live.")
                Text("Relay: \(JamSessionService.defaultWSURL)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.top, 2)
            }
        }
    }

    private func jamStep(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(theme.accent))
            Text(text)
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
