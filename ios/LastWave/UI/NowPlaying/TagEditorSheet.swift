import SwiftUI

// MARK: - Local Audio Tag Editor Sheet

struct TagEditorSheet: View {
    let track: PlayableTrack

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var localFileURL: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isSaving = false

    // Editable form state
    @State private var title: String = ""
    @State private var artist: String = ""
    @State private var album: String = ""
    @State private var albumArtist: String = ""
    @State private var genre: String = ""
    @State private var yearString: String = ""
    @State private var trackNumberString: String = ""
    @State private var lyrics: String = ""
    @State private var bitDepth: Int?
    @State private var sampleRateHz: Double?

    var body: some View {
        ZStack {
            AppBackdrop()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Audio Tag Editor",
                    subtitle: track.title,
                    onDismiss: { dismiss() }
                )
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 6)

                if isLoading {
                    loadingView
                } else if localFileURL == nil {
                    noLocalFileView
                } else {
                    editorForm
                }
            }
        }
        .task {
            await loadLocalTags()
        }
    }

    // MARK: Form Content

    private var editorForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let errorMessage {
                    ErrorBanner(message: errorMessage)
                }

                // Audio Specs Info Banner
                if let bitDepth, let sampleRateHz {
                    SurfaceCard(cornerRadius: 20, padding: 14) {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform.badge.magnifyingglass")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(theme.accentOnSurface)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("High-Resolution Audio File")
                                    .font(.system(.footnote, weight: .bold))
                                    .foregroundStyle(theme.primaryText)
                                Text("\(bitDepth)-bit / \(String(format: "%.1f", sampleRateHz / 1000.0)) kHz FLAC/AAC")
                                    .font(.system(.caption))
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }

                // Metadata Form
                SurfaceCard(cornerRadius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Metadata")
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(theme.primaryText)

                        InputField(title: "Title", placeholder: "Track Title", text: $title)
                        InputField(title: "Artist", placeholder: "Artist Name", text: $artist)
                        InputField(title: "Album", placeholder: "Album Name", text: $album)
                        InputField(title: "Album Artist", placeholder: "Album Artist", text: $albumArtist)

                        HStack(spacing: 12) {
                            InputField(title: "Genre", placeholder: "Genre", text: $genre)
                            InputField(title: "Year", placeholder: "2026", keyboard: .numberPad, text: $yearString)
                        }

                        InputField(title: "Track #", placeholder: "1", keyboard: .numberPad, text: $trackNumberString)
                    }
                }

                // Embedded Lyrics
                SurfaceCard(cornerRadius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Embedded Lyrics")
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(theme.primaryText)

                        TextEditorField(title: "Unsynced/LRC Lyrics", text: $lyrics, minHeight: 120)
                    }
                }

                // Save Action Button
                Button {
                    saveTags()
                } label: {
                    HStack(spacing: 8) {
                        if isSaving {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        Text(isSaving ? "Saving Tags…" : "Save Metadata")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(isSaving)
            }
            .padding(20)
        }
    }

    // MARK: Empty / Loading Views

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(theme.accentOnBackground)
            Text("Checking local download cache…")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noLocalFileView: some View {
        VStack(spacing: 16) {
            EmptyStateCard(
                symbol: "arrow.down.circle.dotted",
                title: "Local Download Required",
                message: "Tag editing modifies the physical audio file headers. Download this track for offline playback first to edit metadata."
            )
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Logic

    private func loadLocalTags() async {
        isLoading = true
        defer { isLoading = false }

        guard let cache = appModel.cache else { return }
        do {
            if let fileURL = try await cache.localFileURL(for: track.id) {
                self.localFileURL = fileURL
                let editor = AudioTagEditor()
                let tags = try editor.readTags(from: fileURL)

                self.title = tags.title.isEmpty ? track.title : tags.title
                self.artist = tags.artist.isEmpty ? track.artist : tags.artist
                self.album = tags.album ?? track.album ?? ""
                self.albumArtist = tags.albumArtist ?? ""
                self.genre = tags.genre ?? ""
                self.yearString = tags.year != nil ? "\(tags.year!)" : ""
                self.trackNumberString = tags.trackNumber != nil ? "\(tags.trackNumber!)" : ""
                self.lyrics = tags.lyrics ?? ""
                self.bitDepth = tags.bitDepth
                self.sampleRateHz = tags.sampleRateHz
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveTags() {
        guard let url = localFileURL else { return }
        isSaving = true
        errorMessage = nil

        let updated = LocalAudioTag(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
            album: album.isEmpty ? nil : album,
            albumArtist: albumArtist.isEmpty ? nil : albumArtist,
            genre: genre.isEmpty ? nil : genre,
            year: Int(yearString),
            trackNumber: Int(trackNumberString),
            lyrics: lyrics.isEmpty ? nil : lyrics
        )

        do {
            let editor = AudioTagEditor()
            try editor.writeTags(updated, to: url)
            appModel.showToast("Tags saved to \(url.lastPathComponent)")
            dismiss()
        } catch {
            errorMessage = "Failed to write tags: \(error.localizedDescription)"
        }
        isSaving = false
    }
}
