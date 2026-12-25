import SwiftUI

// MARK: - Up Next & Queue Sheet

struct QueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var isEditing = false
    @State private var pendingRemovalIndex: Int?

    private var queueState: QueueState {
        appModel.playback.state.queue
    }

    private var currentTrack: PlayableTrack? {
        appModel.playback.state.currentTrack
    }

    var body: some View {
        ZStack {
            AppBackdrop()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Playing Queue",
                    subtitle: "\(queueState.items.count) tracks · \(queueState.sourceLabel)",
                    onDismiss: { dismiss() }
                )
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 6)

                if queueState.items.isEmpty {
                    EmptyStateCard(
                        symbol: "music.note.list",
                        title: "Queue is Empty",
                        message: "Play a song or playlist to build your Up Next queue."
                    )
                    .padding(24)
                } else {
                    List {
                        // Sleep Timer Section
                        Section {
                            sleepTimerCard
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                        // Up Next Track List Section
                        Section {
                            ForEach(Array(queueState.items.enumerated()), id: \.element.id) { index, track in
                                let isCurrent = index == queueState.currentIndex
                                TrackRow(
                                    track: track,
                                    index: index + 1,
                                    isCurrent: isCurrent,
                                    isPlaying: isCurrent && appModel.playback.state.isPlaying,
                                    isFavorite: appModel.isFavorite(trackId: track.id),
                                    onPlay: {
                                        Task { @MainActor in
                                            await appModel.playback.play(
                                                tracks: queueState.items,
                                                startIndex: index,
                                                sourceLabel: queueState.sourceLabel
                                            )
                                        }
                                    },
                                    onFavorite: {
                                        Task { await appModel.toggleFavorite(for: track) }
                                    },
                                    onMore: {
                                        pendingRemovalIndex = index
                                    }
                                )
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                            }
                            .onDelete { offsets in
                                // Remove from the highest index down so earlier removals don't shift later offsets.
                                for index in offsets.sorted(by: >) {
                                    appModel.playback.removeFromQueue(at: index)
                                }
                            }
                            .onMove { source, destination in
                                if let from = source.first {
                                    appModel.playback.moveQueueItem(from: from, to: destination)
                                }
                            }
                        } header: {
                            HStack {
                                Text("Up Next")
                                    .font(.system(.caption, weight: .bold))
                                    .foregroundStyle(theme.secondaryText)
                                Spacer()
                                if queueState.items.count > 1 {
                                    Button("Clear Upcoming") {
                                        isEditing = false
                                        appModel.playback.clearUpcomingQueue()
                                        appModel.showToast("Upcoming queue cleared")
                                    }
                                    .font(.system(.caption, weight: .bold))
                                    .foregroundStyle(theme.secondaryText)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                    .pressScaleFeedback(scale: 0.94)
                                }
                                Button(isEditing ? "Done" : "Reorder") {
                                    isEditing.toggle()
                                }
                                .font(.system(.caption, weight: .bold))
                                .foregroundStyle(theme.accentOnBackground)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .pressScaleFeedback(scale: 0.94)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(isEditing ? EditMode.active : EditMode.inactive))
                }

                // Footer Controls: Shuffle & Repeat Toggles
                footerControls
            }
        }
        .confirmationDialog(
            "Remove from queue?",
            isPresented: Binding(
                get: { pendingRemovalIndex != nil },
                set: { if !$0 { pendingRemovalIndex = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Track", role: .destructive) {
                if let index = pendingRemovalIndex {
                    appModel.playback.removeFromQueue(at: index)
                }
                pendingRemovalIndex = nil
            }
            Button("Cancel", role: .cancel) { pendingRemovalIndex = nil }
        } message: {
            if let index = pendingRemovalIndex, queueState.items.indices.contains(index) {
                Text("Remove “\(queueState.items[index].title)” from Up Next?")
            }
        }
    }

    // MARK: Sleep Timer Card

    private var sleepTimerCard: some View {
        SurfaceCard(cornerRadius: 22, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Sleep Timer", systemImage: "timer")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    if appModel.playback.state.sleepTimerEndOfTrack {
                        StatusBadge(
                            text: "End of Track",
                            symbol: "music.note",
                            tint: theme.accent
                        )
                    } else if let remaining = appModel.playback.state.sleepTimerRemainingSeconds {
                        StatusBadge(
                            text: formatCountdown(remaining),
                            symbol: "clock.fill",
                            tint: theme.accent
                        )
                    }
                }

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ChoiceChip(
                            title: "Off",
                            systemImage: "slash.circle",
                            isSelected: appModel.playback.state.sleepTimerRemainingSeconds == nil && !appModel.playback.state.sleepTimerEndOfTrack,
                            tint: theme.accent
                        ) {
                            appModel.playback.clearSleepTimer()
                        }
                        ChoiceChip(
                            title: "End of Track",
                            systemImage: "music.note",
                            isSelected: appModel.playback.state.sleepTimerEndOfTrack,
                            tint: theme.accent
                        ) {
                            appModel.playback.setSleepTimerAtEndOfTrack()
                        }
                        sleepChip(label: "5m", seconds: 300)
                        sleepChip(label: "10m", seconds: 600)
                        sleepChip(label: "15m", seconds: 900)
                        sleepChip(label: "30m", seconds: 1800)
                        sleepChip(label: "45m", seconds: 2700)
                        sleepChip(label: "60m", seconds: 3600)
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func sleepChip(label: String, seconds: Int?) -> some View {
        let isSelected = seconds != nil && appModel.playback.state.sleepTimerTotalSeconds == seconds
        return ChoiceChip(
            title: label,
            systemImage: "clock",
            isSelected: isSelected,
            tint: theme.accent
        ) {
            appModel.playback.setSleepTimer(seconds: seconds)
        }
    }

    private func formatCountdown(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: Footer Controls

    private var footerControls: some View {
        HStack(spacing: 16) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Label(
                    "Shuffle",
                    systemImage: queueState.shuffleEnabled ? "shuffle.circle.fill" : "shuffle"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: queueState.shuffleEnabled ? theme.accent : nil, prominent: queueState.shuffleEnabled))

            Button {
                appModel.playback.cycleRepeatMode()
            } label: {
                Label(
                    repeatLabel,
                    systemImage: repeatSymbol
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: queueState.repeatMode != .off ? theme.accent : nil, prominent: queueState.repeatMode != .off))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .capsuleSurface(tint: theme.accent, intensity: 0.6)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private var repeatSymbol: String {
        switch queueState.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat.circle.fill"
        case .one: return "repeat.1.circle.fill"
        }
    }

    private var repeatLabel: String {
        switch queueState.repeatMode {
        case .off: return "Repeat Off"
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        }
    }
}
