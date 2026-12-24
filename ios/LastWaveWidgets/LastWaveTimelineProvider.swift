import Foundation
import UIKit
import WidgetKit

public struct LastWaveWidgetEntry: TimelineEntry, Sendable {
    public let date: Date
    public let snapshot: WidgetSnapshot
    public let artworkData: Data?
    public let keyframeData: Data?

    public static let placeholder = LastWaveWidgetEntry(
        date: Date(),
        snapshot: .empty,
        artworkData: nil,
        keyframeData: nil
    )
}

public struct LastWaveTimelineProvider: TimelineProvider, Sendable {
    public typealias Entry = LastWaveWidgetEntry

    public init() {}

    public func placeholder(in context: Context) -> LastWaveWidgetEntry {
        .placeholder
    }

    public func getSnapshot(
        in context: Context,
        completion: @escaping @Sendable (LastWaveWidgetEntry) -> Void
    ) {
        let snapshot = AppGroupSync.shared.loadSnapshot()
        let keyframeData = loadKeyframeData()
        let entry = LastWaveWidgetEntry(
            date: Date(),
            snapshot: snapshot,
            artworkData: nil,
            keyframeData: keyframeData
        )
        completion(entry)
    }

    public func getTimeline(
        in context: Context,
        completion: @escaping @Sendable (Timeline<LastWaveWidgetEntry>) -> Void
    ) {
        Task {
            let snapshot = AppGroupSync.shared.loadSnapshot()
            let keyframeData = loadKeyframeData()
            var artworkData: Data? = nil

            if let rawURL = snapshot.artworkUrl, let url = URL(string: rawURL) {
                do {
                    let (data, response) = try await URLSession.shared.data(from: url)
                    if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                        artworkData = data
                    }
                } catch {}
            }

            let entry = LastWaveWidgetEntry(
                date: Date(),
                snapshot: snapshot,
                artworkData: artworkData,
                keyframeData: keyframeData
            )

            let intervalSeconds = snapshot.isPlaying ? 45 : 300
            let nextDate = Date().addingTimeInterval(TimeInterval(intervalSeconds))
            let timeline = Timeline(entries: [entry], policy: .after(nextDate))
            completion(timeline)
        }
    }

    private func loadKeyframeData() -> Data? {
        guard let url = AppGroupSync.shared.canvasKeyframeURL() else { return nil }
        return try? Data(contentsOf: url)
    }
}
