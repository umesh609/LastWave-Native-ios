import Foundation
import ImageIO
import SwiftUI
import UIKit
import WidgetKit

public struct WidgetRGB: Sendable, Equatable {
    public let r: Double
    public let g: Double
    public let b: Double

    public var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    public func darkened(by factor: Double) -> WidgetRGB {
        WidgetRGB(
            r: max(0, min(1, r * factor)),
            g: max(0, min(1, g * factor)),
            b: max(0, min(1, b * factor))
        )
    }
}

public struct WidgetAmbientPalette: Sendable, Equatable {
    public let top: WidgetRGB
    public let mid: WidgetRGB
    public let bottom: WidgetRGB

    public static let fallback = WidgetAmbientPalette(
        top: WidgetRGB(r: 0.14, g: 0.15, b: 0.19),
        mid: WidgetRGB(r: 0.09, g: 0.10, b: 0.13),
        bottom: WidgetRGB(r: 0.05, g: 0.05, b: 0.07)
    )
}

public struct LastWaveWidgetEntry: TimelineEntry, Sendable {
    public let date: Date
    public let snapshot: WidgetSnapshot
    public let artworkData: Data?
    public let keyframeData: Data?
    public let palette: WidgetAmbientPalette
    public let isAppGroupAvailable: Bool

    public static let placeholder = LastWaveWidgetEntry(
        date: Date(),
        snapshot: .empty,
        artworkData: nil,
        keyframeData: nil,
        palette: .fallback,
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
        let artworkData = loadImageData(from: AppGroupSync.shared.widgetArtworkURL(), maxPixel: 360)
        let palette = Self.extractPalette(from: artworkData ?? keyframeData)
        let entry = LastWaveWidgetEntry(
            date: Date(),
            snapshot: snapshot,
            artworkData: artworkData,
            keyframeData: keyframeData,
            palette: palette,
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
            var artworkData = loadImageData(from: AppGroupSync.shared.widgetArtworkURL(), maxPixel: 360)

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
                        artworkData = Self.downsampleImageData(data, maxPixel: 360) ?? data
                    }
                } catch {}
            }

            let palette = Self.extractPalette(from: artworkData ?? keyframeData)
            let entry = LastWaveWidgetEntry(
                date: Date(),
                snapshot: snapshot,
                artworkData: artworkData,
                keyframeData: keyframeData,
                palette: palette,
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
        if raw.count <= 160_000 { return raw }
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
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.78)
    }

    static func extractPalette(from data: Data?) -> WidgetAmbientPalette {
        guard let data,
              let image = UIImage(data: data),
              let cgImage = image.cgImage else {
            return .fallback
        }
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var topR = 0.0, topG = 0.0, topB = 0.0, topN = 0.0
        var botR = 0.0, botG = 0.0, botB = 0.0, botN = 0.0
        var bestR = 0.0, bestG = 0.0, bestB = 0.0, bestScore = -1.0

        for y in 0..<side {
            for x in 0..<side {
                let idx = (y * side + x) * 4
                let a = Double(pixels[idx + 3]) / 255.0
                guard a > 0.2 else { continue }
                let r = Double(pixels[idx]) / 255.0
                let g = Double(pixels[idx + 1]) / 255.0
                let b = Double(pixels[idx + 2]) / 255.0
                if y < side / 2 {
                    topR += r; topG += g; topB += b; topN += 1
                } else {
                    botR += r; botG += g; botB += b; botN += 1
                }
                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let score = sat * (0.35 + min(lum, 0.85))
                if score > bestScore {
                    bestScore = score
                    bestR = r; bestG = g; bestB = b
                }
            }
        }

        guard topN + botN > 0 else { return .fallback }
        let rawTop = topN > 0 ? WidgetRGB(r: topR / topN, g: topG / topN, b: topB / topN) : WidgetAmbientPalette.fallback.top
        let rawBot = botN > 0 ? WidgetRGB(r: botR / botN, g: botG / botN, b: botB / botN) : WidgetAmbientPalette.fallback.bottom
        let vivid = bestScore > 0.08 ? WidgetRGB(r: bestR, g: bestG, b: bestB) : rawTop

        func tuned(_ c: WidgetRGB, satFactor: Double, targetMax: Double, floorVal: Double) -> WidgetRGB {
            let avg = (c.r + c.g + c.b) / 3.0
            let sr = min(1, max(0, avg + (c.r - avg) * satFactor))
            let sg = min(1, max(0, avg + (c.g - avg) * satFactor))
            let sb = min(1, max(0, avg + (c.b - avg) * satFactor))
            let peak = max(sr, max(sg, sb))
            let scale = peak > 0.001 ? min(targetMax / peak, 1.0) : 1.0
            return WidgetRGB(
                r: max(floorVal, sr * scale),
                g: max(floorVal, sg * scale),
                b: max(floorVal, sb * scale)
            )
        }

        return WidgetAmbientPalette(
            top: tuned(vivid, satFactor: 1.25, targetMax: 0.44, floorVal: 0.06),
            mid: tuned(rawTop, satFactor: 1.15, targetMax: 0.28, floorVal: 0.05),
            bottom: tuned(rawBot, satFactor: 1.05, targetMax: 0.14, floorVal: 0.04)
        )
    }

    static func shortQualityLabel(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        if lower.contains("atmos") { return "Atmos" }
        if lower.contains("192") { return "24/192" }
        if lower.contains("96") { return "24/96" }
        if lower.contains("lossless") || lower.contains("flac") { return "Lossless" }
        if lower.contains("320") { return "320 kbps" }
        if lower.contains("data saver") || lower.contains("96 kbps") { return "Data Saver" }
        if lower.contains("youtube") { return "YouTube" }
        return String(raw.prefix(12))
    }
}

extension WidgetAmbientPalette {
    var wavesAccentColor: Color {
        let maxC = max(top.r, max(top.g, top.b))
        let minC = min(top.r, min(top.g, top.b))
        let spread = maxC - minC
        if spread < 0.05 && maxC < 0.22 {
            return Color(.sRGB, red: 0.48, green: 0.64, blue: 1.0, opacity: 1.0)
        }
        let scale = maxC > 0.01 ? min(2.4, 0.90 / maxC) : 1.0
        let avg = (top.r + top.g + top.b) / 3.0
        func boost(_ c: Double) -> Double {
            let lifted = (avg + (c - avg) * 1.28) * scale
            return min(1.0, max(0.18, lifted))
        }
        return Color(.sRGB, red: boost(top.r), green: boost(top.g), blue: boost(top.b), opacity: 1.0)
    }

    var wavesOnAccentColor: Color {
        let maxC = max(top.r, max(top.g, top.b))
        let scale = maxC > 0.01 ? min(2.4, 0.90 / maxC) : 1.0
        let avg = (top.r + top.g + top.b) / 3.0
        func boost(_ c: Double) -> Double {
            min(1.0, max(0.18, (avg + (c - avg) * 1.28) * scale))
        }
        let lum = 0.2126 * boost(top.r) + 0.7152 * boost(top.g) + 0.0722 * boost(top.b)
        return lum > 0.56 ? Color.black : Color.white
    }

    var wavesTonalBackdrop: Color {
        Color(.sRGB, red: max(0.06, bottom.r * 0.65), green: max(0.06, bottom.g * 0.65), blue: max(0.08, bottom.b * 0.72), opacity: 1.0)
    }

    var wavesTonalSurface: Color {
        Color(.sRGB, red: min(0.22, mid.r * 0.72 + 0.06), green: min(0.22, mid.g * 0.72 + 0.06), blue: min(0.26, mid.b * 0.74 + 0.08), opacity: 1.0)
    }
}

extension WidgetSnapshot {
    func normalizedProgress(at date: Date) -> Double {
        guard durationMs > 0 else { return 0 }
        let base = Double(min(max(0, positionMs), durationMs))
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(updatedAt) * 1000.0) : 0
        return min(1.0, max(0.0, (base + elapsed) / Double(durationMs)))
    }
}
