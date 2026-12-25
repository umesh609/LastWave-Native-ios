import SwiftUI

// MARK: - Listening Stats Sheet (Wave Signature)

struct ClashStatsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var selectedStatKind: StatsTopKind = .artists

    enum StatsTopKind: String, CaseIterable, Identifiable {
        case artists = "Artists"
        case recent = "Tracks"
        var id: String { rawValue }
    }

    private struct RankedEntry: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let count: Int
        let artworkUrl: String?
    }

    private struct DurationBucket: Identifiable {
        let id: String
        let label: String
        let count: Int
    }

    private var tokens: WaveColors {
        WaveColors(theme: theme)
    }

    private var allKnownTracks: [PlayableTrack] {
        var seen: Set<String> = []
        var merged: [PlayableTrack] = []
        for track in appModel.history + appModel.favorites + appModel.downloads {
            if seen.insert(track.id).inserted {
                merged.append(track)
            }
        }
        return merged
    }

    private var estimatedMinutes: Int {
        var totalMs: Int64 = 0
        for track in appModel.history {
            totalMs += max(track.durationMs ?? 195_000, 30_000)
        }
        return Int(totalMs / 60_000)
    }

    private var formattedDurationHero: String {
        let mins = estimatedMinutes
        if mins >= 60 {
            let hrs = Double(mins) / 60.0
            return String(format: "%.1f hrs", hrs)
        }
        return "\(mins) min"
    }

    private var topArtists: [RankedEntry] {
        var counts: [String: (count: Int, art: String?)] = [:]
        let pool = appModel.history.isEmpty ? appModel.favorites : appModel.history
        for track in pool {
            let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !artist.isEmpty else { continue }
            var entry = counts[artist] ?? (0, track.artworkUrl)
            entry.count += 1
            if entry.art == nil { entry.art = track.artworkUrl }
            counts[artist] = entry
        }
        var ranked: [RankedEntry] = []
        for (artist, info) in counts {
            ranked.append(
                RankedEntry(
                    id: artist,
                    name: artist,
                    subtitle: info.count == 1 ? "1 play" : "\(info.count) plays",
                    count: info.count,
                    artworkUrl: info.art
                )
            )
        }
        ranked.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(ranked.prefix(6))
    }

    private var recentTrackStats: [RankedEntry] {
        var counts: [String: (track: PlayableTrack, count: Int)] = [:]
        for track in appModel.history + appModel.favorites {
            var entry = counts[track.id] ?? (track, 0)
            entry.count += 1
            counts[track.id] = entry
        }
        var ranked: [RankedEntry] = []
        for (id, pair) in counts {
            ranked.append(
                RankedEntry(
                    id: id,
                    name: pair.track.title,
                    subtitle: pair.track.artist,
                    count: pair.count,
                    artworkUrl: pair.track.artworkUrl
                )
            )
        }
        ranked.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(ranked.prefix(6))
    }

    private var durationBuckets: [DurationBucket] {
        var shortCount = 0
        var standardCount = 0
        var longCount = 0
        var extendedCount = 0
        for track in allKnownTracks {
            let sec = (track.durationMs ?? 200_000) / 1000
            if sec < 150 {
                shortCount += 1
            } else if sec < 240 {
                standardCount += 1
            } else if sec < 360 {
                longCount += 1
            } else {
                extendedCount += 1
            }
        }
        return [
            DurationBucket(id: "short", label: "<2.5m", count: shortCount),
            DurationBucket(id: "std", label: "2.5-4m", count: standardCount),
            DurationBucket(id: "long", label: "4-6m", count: longCount),
            DurationBucket(id: "ext", label: "6m+", count: extendedCount)
        ]
    }

    var body: some View {
        ZStack {
            tokens.background.ignoresSafeArea()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Listening Stats",
                    subtitle: "History, offline library & top artists",
                    onDismiss: { dismiss() }
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        heroCard
                        statTilesRow
                        timelineCard
                        recordsSection
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Listening Summary", systemImage: "waveform.path.ecg")
                    .waveFont(.chipLabel)
                    .foregroundStyle(tokens.accentText)
                Spacer()
                Text(appModel.playback.authState.lastFmUsername != nil ? "Last.fm Synced" : "On-Device")
                    .waveFont(.badge)
                    .foregroundStyle(tokens.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(tokens.control))
            }

            Text(appModel.history.isEmpty ? "Ready to log" : formattedDurationHero)
                .waveFont(.displayHero)
                .foregroundStyle(tokens.primary)

            Text(
                appModel.history.isEmpty
                    ? "Play tracks in LastWave to populate recent listening stats and top artists."
                    : "Estimated from \(appModel.history.count) recent history entries and \(allKnownTracks.count) unique library tracks."
            )
            .waveFont(.rowSubtitle)
            .foregroundStyle(tokens.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .waveCard(padding: 20, radius: WaveMetrics.cardRadius, tint: tokens.accent)
    }

    private var statTilesRow: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            statTile(title: "Favorites", value: "\(appModel.favorites.count)", symbol: "heart.fill", tint: .pink)
            statTile(title: "Downloads", value: "\(appModel.downloads.count)", symbol: "arrow.down.circle.fill", tint: .green)
            statTile(title: "History", value: "\(appModel.history.count)", symbol: "clock.fill", tint: tokens.accent)
            statTile(title: "Playlists", value: "\(appModel.syncedPlaylists.count)", symbol: "music.note.list", tint: Color(hex: 0x5E5CE6))
        }
    }

    private func statTile(title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(tint.opacity(0.15)))
                Spacer()
            }
            Text(value)
                .waveFont(.statValue)
                .foregroundStyle(tokens.primary)
            Text(title)
                .waveFont(.rowSubtitle)
                .foregroundStyle(tokens.secondary)
        }
        .waveCard(padding: 14, radius: WaveMetrics.groupRadius)
    }

    private var timelineCard: some View {
        let maxCount = max(durationBuckets.map(\.count).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 14) {
            WaveSectionTitle(title: "Track Length Mix", subtitle: "Distribution across your library & history")

            HStack(alignment: .bottom, spacing: 12) {
                ForEach(durationBuckets) { bucket in
                    let ratio = max(0.12, CGFloat(bucket.count) / CGFloat(maxCount))
                    VStack(spacing: 6) {
                        Text("\(bucket.count)")
                            .waveFont(.clock)
                            .foregroundStyle(tokens.secondary)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(tokens.control)
                                .frame(height: 84)
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(tokens.accent)
                                .frame(height: max(10, 84 * ratio))
                        }
                        Text(bucket.label)
                            .waveFont(.rowSubtitle)
                            .foregroundStyle(tokens.primary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .waveCard(padding: 18, radius: WaveMetrics.cardRadius)
    }

    private var recordsSection: some View {
        let entries = selectedStatKind == .artists ? topArtists : recentTrackStats
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                WaveSectionTitle(title: "Top Highlights")
                Spacer()
            }

            WaveSegments(
                options: StatsTopKind.allCases,
                selection: $selectedStatKind,
                label: { $0.rawValue }
            )

            if entries.isEmpty {
                Text("Play a few tracks to build your highlights.")
                    .waveFont(.rowSubtitle)
                    .foregroundStyle(tokens.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .waveCard(padding: 16, radius: WaveMetrics.groupRadius)
            } else {
                VStack(spacing: WaveMetrics.rowGap) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .waveFont(.cardTitle)
                                .foregroundStyle(index == 0 ? tokens.accentText : tokens.secondary)
                                .frame(width: 22)

                            ArtworkImage(url: entry.artworkUrl, cornerRadius: 10, symbol: selectedStatKind == .artists ? "person.fill" : "music.note", size: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .waveFont(.rowTitle)
                                    .foregroundStyle(tokens.primary)
                                    .lineLimit(1)
                                Text(entry.subtitle)
                                    .waveFont(.rowSubtitle)
                                    .foregroundStyle(tokens.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text("\(entry.count)")
                                .waveFont(.chipLabel)
                                .foregroundStyle(tokens.accentText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(tokens.control))
                        }
                        .waveConnectedRow(index: index, count: entries.count)
                    }
                }
            }
        }
    }
}