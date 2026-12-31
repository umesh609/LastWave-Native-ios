import SwiftUI
import UniformTypeIdentifiers

struct TakeoutPreviewPayload: Identifiable {
    let id = UUID()
    let records: [TakeoutHistoryRecord]
}

struct TakeoutImportPreviewSheet: View {
    let records: [TakeoutHistoryRecord]

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var isImporting = false

    private var dateRangeText: String? {
        guard let oldest = records.last?.playedAt, let newest = records.first?.playedAt else { return nil }
        return "\(oldest.formatted(date: .abbreviated, time: .omitted)) – \(newest.formatted(date: .abbreviated, time: .omitted))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            StatusBadge(
                                text: "\(records.count) tracks matched",
                                symbol: "checkmark.circle.fill",
                                tint: theme.accent
                            )
                            if let dateRangeText {
                                Text(dateRangeText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        Text("YouTube Music plays from watch-history.json will be added to your listening history with preserved play timestamps.")
                            .font(.subheadline)
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(.vertical, 4)
                }

                Section("Preview (\(min(records.count, 40)) most recent)") {
                    ForEach(Array(records.prefix(40))) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(item.track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(1)
                                    if item.track.isExplicit {
                                        ExplicitBadge()
                                    }
                                }
                                Text(item.track.artist)
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text(item.playedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                }
            }
            .navigationTitle("Google Takeout Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        isImporting = true
                        Task { @MainActor in
                            _ = await appModel.importGoogleTakeoutHistory(records)
                            isImporting = false
                            dismiss()
                        }
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Text("Import \(records.count)")
                                .fontWeight(.bold)
                        }
                    }
                    .disabled(isImporting)
                }
            }
        }
    }
}

private struct TakeoutImportControllerModifier: ViewModifier {
    @Binding var isPresented: Bool

    @Environment(LastWaveAppModel.self) private var appModel
    @State private var previewPayload: TakeoutPreviewPayload?
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .background(
                Color.clear
                    .fileImporter(
                        isPresented: $isPresented,
                        allowedContentTypes: [.json],
                        allowsMultipleSelection: false
                    ) { result in
                        switch result {
                        case .success(let urls):
                            guard let url = urls.first else { return }
                            Task { @MainActor in
                                appModel.showToast("Reading Google Takeout JSON…")
                                do {
                                    let parsed = try await appModel.parseGoogleTakeout(from: url)
                                    if parsed.isEmpty {
                                        errorMessage = "No YouTube Music entries were found in that file."
                                    } else {
                                        previewPayload = TakeoutPreviewPayload(records: parsed)
                                    }
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        case .failure(let error):
                            errorMessage = error.localizedDescription
                        }
                    }
            )
            .sheet(item: $previewPayload) { payload in
                TakeoutImportPreviewSheet(records: payload.records)
            }
            .alert(
                "Takeout Import",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Unable to read watch-history.json.")
            }
    }
}

extension View {
    func googleTakeoutImporter(isPresented: Binding<Bool>) -> some View {
        modifier(TakeoutImportControllerModifier(isPresented: isPresented))
    }
}

enum LibraryHistoryFormatting {
    static func trailingLabel(for track: PlayableTrack, records: [TakeoutHistoryRecord]) -> String? {
        guard let record = records.first(where: { $0.track.id == track.id || ($0.track.videoId != nil && $0.track.videoId == track.videoId) }) else {
            return nil
        }
        return record.playedAt.formatted(date: .abbreviated, time: .omitted)
    }
}