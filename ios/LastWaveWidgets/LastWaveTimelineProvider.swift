import Foundation
import ImageIO
import UIKit
import WidgetKit

public struct LastWaveWidgetEntry: TimelineEntry, Sendable {
    public let date: Date
    public let snapshot: WidgetSnapshot
    public let artworkData: Data?
    public let keyframeData: Data?
    public let isAppGroupAvailable: Bool

    public static let placeholder = LastWaveWidgetEntry(
        date: Date(),
        snapshot: .empty,
        artworkData: nil,
        keyframeData: nil,
        isAppGroupAvailable: true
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
        let keyframeData = loadImageData(from: AppGroupSync.shared.canvasKeyframeURL(), maxPixel: 360)
        let artworkData = loadImageData(from: AppGroupSync.shared.widgetArtworkURL(), maxPixel: 320)
        let entry = LastWaveWidgetEntry(
            date: Date(),
            snapshot: snapshot,
            artworkData: artworkData,
            keyframeData: keyframeData,
            isAppGroupAvailable: AppGroupSync.shared.isUsingSharedContainer
        )
        completion(entry)
    }

    public func getTimeline(
        in context: Context,
        completion: @escaping @Sendable (Timeline<LastWaveWidgetEntry>) -> Void
    ) {
        Task {
            let snapshot = AppGroupSync.shared.loadSnapshot()
            let keyframeData = loadImageData(from: AppGroupSync.shared.canvasKeyframeURL(), maxPixel: 360)
            var artworkData = loadImageData(from: AppGroupSync.shared.widgetArtworkURL(), maxPixel: 320)

            if artworkData == nil,
               let rawURL = snapshot.artworkUrl,
               let url = URL(string: rawURL) {
                var request = URLRequest(url: url)
                request.timeoutInterval = 6
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    if let http = response as? HTTPURLResponse,
                       (200..<300).contains(http.statusCode),
                       data.count <= 1_500_000 {
                        artworkData = Self.downsampleImageData(data, maxPixel: 320) ?? data
                    }
                } catch {}
            }

            let entry = LastWaveWidgetEntry(
                date: Date(),
                snapshot: snapshot,
                artworkData: artworkData,
                keyframeData: keyframeData,
                isAppGroupAvailable: AppGroupSync.shared.isUsingSharedContainer
            )

            let intervalSeconds = snapshot.isPlaying ? 900 : 1800
            let nextDate = Date().addingTimeInterval(TimeInterval(intervalSeconds))
            let timeline = Timeline(entries: [entry], policy: .after(nextDate))
            completion(timeline)
        }
    }

    private func loadImageData(from url: URL?, maxPixel: Int) -> Data? {
        guard let url, let raw = try? Data(contentsOf: url), !raw.isEmpty else { return nil }
        if raw.count <= 120_000 { return raw }
        return Self.downsampleImageData(raw, maxPixel: maxPixel) ?? raw
    }

    static func downsampleImageData(_ data: Data, maxPixel: Int) -> Data? {
        let cfData = data as CFData
        guard let source = CGImageSourceCreateWithData(cfData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.72)
    }
}