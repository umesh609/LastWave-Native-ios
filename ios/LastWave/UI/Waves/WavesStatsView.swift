import SwiftUI

// MARK: - Waves Listening Stats (LastWave-iOS StatsView)

struct WavesStatsView: View {
    enum RepeatKind: String, CaseIterable, Identifiable {
        case tracks = "Songs"
        case artists = "Artists"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var topKind: RepeatKind = .tracks

    private var colors: WavesColors { WavesColors(theme: theme) }

    private struct RankedItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let count: Int
        let artworkUrl: String?
    }

    private struct TimelineBar: Identifiable {
        let id: String
        let label: String
        let count: Int
    }

    private var estimatedMinutes: Int {
        var totalMs: Int64 = 0
        for t in appModel.history {
            totalMs += max(t.durationMs ?? 195_000, 30_000)
        }
        return Int(totalMs / 60_000)
    }

    private var uniqueArtistCount: Int {
        var set: Set<String> = []
        for t in appModel.history + appModel.favorites {
            let a = t.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            if !a.isEmpty { set.insert(a) }
        }
        return set.count
    }

    private var topArtists: [RankedItem] {
        var counts: [String: (count: Int, art: String?)] = [:]
        for track in (appModel.history.isEmpty ? appModel.favorites : appModel.history) {
            let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !artist.isEmpty else { continue }
            var cur = counts[artist] ?? (0, track.artworkUrl)
            cur.count += 1
            if cur.art == nil { cur.art = track.artworkUrl }
            counts[artist] = cur
        }
        var out: [RankedItem] = []
        for (artist, pair) in counts {
            out.append(RankedItem(id: artist, title: artist, subtitle: "\(pair.count) plays", count: pair.count, artworkUrl: pair.art))
        }
        out.sort { $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title }
        return Array(out.prefix(10))
    }

    private var topTracks: [RankedItem] {
        var counts: [String: (track: PlayableTrack, count: Int)] = [:]
        for track in appModel.history + appModel.favorites {
            var cur = counts[track.id] ?? (track, 0)
            cur.count += 1
            counts[track.id] = cur
        }
        var out: [RankedItem] = []
        for (id, pair) in counts {
            out.append(RankedItem(id: id, title: pair.track.title, subtitle: pair.track.artist, count: pair.count, artworkUrl: pair.track.artworkUrl))
        }
        out.sort { $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title }
        return Array(out.prefix(10))
    }

    private var durationTimeline: [TimelineBar] {
        var a = 0, b = 0, c = 0, d = 0
        for track in (appModel.history.isEmpty ? appModel.favorites : appModel.history) {
            let sec = (track.durationMs ?? 200_000) / 1000
            if sec < 150 { a += 1 } else if sec < 240 { b += 1 } else if sec < 360 { c += 1 } else { d += 1 }
        }
        return [
            TimelineBar(id: "s", label: "<2.5m", count: a),
            TimelineBar(id: "m", label: "2.5–4m", count: b),
            TimelineBar(id: "l", label: "4–6m", count: c),
            TimelineBar(id: "x", label: "6m+", count: d),
        ]
    }

    var body: some View {
        ZStack {
            colors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(title: "Stats", subtitle: "On-device library & listening overview", onDismiss: { dismiss() })
                ScrollView {
                    VStack(alignment: .leading, spacing: WavesMetrics.sectionGap) {
                        heroCard
                        statTiles
                        timelineCard
                        recordsGrid
                        onRepeatSection
                    }
                    .padding(.horizontal, WavesMetrics.margin)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                    .frame(maxWidth: WavesMetrics.pageWidth)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(appModel.playback.authState.lastFmUsername != nil ? "RECENT & LAST.FM" : "THIS DEVICE")
                .font(.caption.weight(.bold))
                .foregroundStyle(colors.secondary)
            Text(appModel.history.isEmpty ? "No plays yet" : "\(estimatedMinutes) min")
                .wavesFont(.hero)
                .foregroundStyle(colors.primary)
            Text("\(appModel.history.count) recent plays · \(appModel.favorites.count) favorites")
                .font(.subheadline)
                .foregroundStyle(colors.secondary)
        }
        .wavesCard()
    }

    private var statTiles: some View {
        HStack(spacing: 12) {
            smallTile("Songs", value: "\(appModel.history.count)")
            smallTile("Artists", value: "\(uniqueArtistCount)")
            smallTile("Saved", value: "\(appModel.downloads.count)")
        }
    }

    private func smallTile(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value).wavesFont(.number).foregroundStyle(colors.primary)
            Text(label).font(.caption).foregroundStyle(colors.secondary)
        }
        .wavesCard(padding: 16)
    }

    private var timelineCard: some View {
        let topBar = max(durationTimeline.map(\.count).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 14) {
            WavesSectionTitle(title: "Track Lengths")
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(durationTimeline) { bar in
                    let ratio = max(0.12, CGFloat(bar.count) / CGFloat(topBar))
                    VStack(spacing: 6) {
                        Text("\(bar.count)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(colors.secondary)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colors.control).frame(height: 80)
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colors.accent).frame(height: max(10, 80 * ratio))
                        }
                        Text(bar.label).font(.caption).foregroundStyle(colors.primary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .wavesCard()
    }

    private var recordsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            smallTile("Playlists", value: "\(appModel.syncedPlaylists.count)")
            smallTile("Queue", value: "\(appModel.playback.state.queue.items.count)")
        }
    }

    private var onRepeatSection: some View {
        let rows = topKind == .tracks ? topTracks : topArtists
        let peak = max(rows.first?.count ?? 1, 1)
        return VStack(alignment: .leading, spacing: 12) {
            WavesSectionTitle(title: "On Repeat")
            WavesSegments(options: RepeatKind.allCases, selection: $topKind, title: { $0.rawValue })
            if rows.isEmpty {
                Text("Play songs in LastWave to populate your most played artists and tracks.")
                    .font(.subheadline)
                    .foregroundStyle(colors.secondary)
                    .wavesCard()
            } else {
                VStack(spacing: WavesMetrics.connectedGap) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .wavesFont(.label)
                                .foregroundStyle(colors.secondary)
                                .frame(width: 22)
                            ArtworkImage(url: item.artworkUrl, cornerRadius: topKind == .artists ? 24 : 12, symbol: topKind == .artists ? "person.fill" : "music.note", size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(colors.primary).lineLimit(1)
                                GeometryReader { proxy in
                                    Capsule(style: .continuous)
                                        .fill(colors.accent.opacity(0.24))
                                        .frame(width: max(12, proxy.size.width * CGFloat(item.count) / CGFloat(peak)), height: 4)
                                }
                                .frame(height: 4)
                            }
                            Spacer(minLength: 6)
                            Text("\(item.count)").wavesFont(.label).foregroundStyle(colors.secondary)
                        }
                        .padding(.vertical, 6)
                        .wavesConnectedRow(index: idx, count: rows.count)
                    }
                }
            }
        }
    }
}