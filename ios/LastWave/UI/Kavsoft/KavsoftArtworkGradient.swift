import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

private struct KavsoftRGBSample: Sendable {
    let r: Double
    let g: Double
    let b: Double
}

@MainActor
final class KavsoftArtworkGradient {
    static let shared = KavsoftArtworkGradient()

    private var cache: [String: [Color]] = [:]
    private var order: [String] = []
    private let maxEntries = 48

    private init() {}

    func cachedColors(for key: String) -> [Color]? {
        cache[key]
    }

    func colors(for track: PlayableTrack?, fallback: [Color]) async -> [Color] {
        let normalizedFallback = Self.normalizedPalette(from: fallback)
        guard let track,
              let raw = track.artworkUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw) else {
            return normalizedFallback
        }

        let cacheKey = "\(track.id)|\(raw)"
        if let hit = cache[cacheKey] {
            return hit
        }

        guard let image = await ArtworkImageCache.shared.load(url), !Task.isCancelled else {
            return normalizedFallback
        }

        let cgImage: CGImage? = image.cgImage
        guard let cgImage else {
            return normalizedFallback
        }

        let samples = await Task.detached(priority: .userInitiated) {
            Self.extractSamplesOffMain(from: cgImage)
        }.value

        guard !Task.isCancelled else {
            return normalizedFallback
        }

        let resolved: [Color]
        if samples.isEmpty {
            resolved = normalizedFallback
        } else {
            resolved = samples.map {
                Color(.sRGB, red: $0.r, green: $0.g, blue: $0.b, opacity: 1.0)
            }
        }

        store(resolved, for: cacheKey)
        return resolved
    }

    private func store(_ colors: [Color], for key: String) {
        if cache[key] == nil {
            order.append(key)
            if order.count > maxEntries {
                let evicted = order.removeFirst()
                cache.removeValue(forKey: evicted)
            }
        }
        cache[key] = colors
    }

    private static func normalizedPalette(from fallback: [Color]) -> [Color] {
        let base = fallback.isEmpty
            ? [Color(hex: 0x1D2538), Color(hex: 0x291E3E), Color(hex: 0x141624), Color(hex: 0x0A0B10)]
            : fallback
        var result: [Color] = []
        for idx in 0..<4 {
            let source = base[min(idx, base.count - 1)]
            let factor = max(0.28, 0.78 - Double(idx) * 0.16)
            result.append(source.mixed(with: .black, fraction: 1.0 - factor))
        }
        return result
    }

    nonisolated private static func extractSamplesOffMain(from source: CGImage) -> [KavsoftRGBSample] {
        let downscaled = downscale(source, maxDimension: 200)
        let ciImage = CIImage(cgImage: downscaled)
        let extent = ciImage.extent
        let w = extent.width
        let h = extent.height
        guard w > 1, h > 1 else { return [] }

        let regions: [CGRect] = [
            CGRect(x: extent.minX, y: extent.minY + h * 0.56, width: w, height: max(1, h * 0.44)),
            CGRect(x: extent.minX, y: extent.minY + h * 0.34, width: max(1, w * 0.65), height: max(1, h * 0.44)),
            CGRect(x: extent.minX + w * 0.35, y: extent.minY + h * 0.16, width: max(1, w * 0.65), height: max(1, h * 0.44)),
            CGRect(x: extent.minX, y: extent.minY, width: w, height: max(1, h * 0.40))
        ]

        let ciContext = CIContext(options: [.cacheIntermediates: false])
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var rawAverages: [KavsoftRGBSample] = []
        rawAverages.reserveCapacity(4)

        for region in regions {
            let clamped = region.intersection(extent)
            guard !clamped.isEmpty else { continue }
            let filter = CIFilter.areaAverage()
            filter.inputImage = ciImage
            filter.extent = clamped
            guard let output = filter.outputImage else { continue }
            var pixel = [UInt8](repeating: 0, count: 4)
            ciContext.render(
                output,
                toBitmap: &pixel,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: colorSpace
            )
            rawAverages.append(
                KavsoftRGBSample(
                    r: Double(pixel[0]) / 255.0,
                    g: Double(pixel[1]) / 255.0,
                    b: Double(pixel[2]) / 255.0
                )
            )
        }

        guard !rawAverages.isEmpty else { return [] }
        while rawAverages.count < 4 {
            rawAverages.append(rawAverages[rawAverages.count - 1])
        }

        let vivid = rawAverages.max { lhs, rhs in
            rgbToHsb(lhs).s < rgbToHsb(rhs).s
        } ?? rawAverages[1]

        return [
            tunedSample(rawAverages[0], satBoost: 1.25, minSat: 0.30, maxSat: 0.86, minBri: 0.16, maxBri: 0.50),
            tunedSample(vivid, satBoost: 1.38, minSat: 0.38, maxSat: 0.92, minBri: 0.22, maxBri: 0.56),
            tunedSample(rawAverages[2], satBoost: 1.15, minSat: 0.24, maxSat: 0.84, minBri: 0.12, maxBri: 0.36),
            tunedSample(rawAverages[3], satBoost: 1.05, minSat: 0.18, maxSat: 0.72, minBri: 0.06, maxBri: 0.20)
        ]
    }

    nonisolated private static func downscale(_ cgImage: CGImage, maxDimension: Int) -> CGImage {
        let w = cgImage.width
        let h = cgImage.height
        let longest = max(w, h)
        guard longest > maxDimension, longest > 0 else { return cgImage }

        let scale = Double(maxDimension) / Double(longest)
        let targetW = max(1, Int((Double(w) * scale).rounded()))
        let targetH = max(1, Int((Double(h) * scale).rounded()))

        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cgImage
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? cgImage
    }

    nonisolated private static func rgbToHsb(_ c: KavsoftRGBSample) -> (h: Double, s: Double, b: Double) {
        let maxC = max(c.r, max(c.g, c.b))
        let minC = min(c.r, min(c.g, c.b))
        let delta = maxC - minC
        let b = maxC
        let s = maxC > 0.0001 ? delta / maxC : 0.0
        var h = 0.0
        if delta > 0.0001 {
            if maxC == c.r {
                h = ((c.g - c.b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == c.g {
                h = ((c.b - c.r) / delta) + 2.0
            } else {
                h = ((c.r - c.g) / delta) + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        return (h, s, b)
    }

    nonisolated private static func tunedSample(
        _ sample: KavsoftRGBSample,
        satBoost: Double,
        minSat: Double,
        maxSat: Double,
        minBri: Double,
        maxBri: Double
    ) -> KavsoftRGBSample {
        let hsb = rgbToHsb(sample)
        let tunedS = hsb.s > 0.05 ? min(maxSat, max(minSat, hsb.s * satBoost)) : min(0.12, hsb.s)
        let tunedB = min(maxBri, max(minBri, hsb.b))
        return hsbToRgb(h: hsb.h, s: tunedS, b: tunedB)
    }

    nonisolated private static func hsbToRgb(h: Double, s: Double, b: Double) -> KavsoftRGBSample {
        if s <= 0.0001 {
            return KavsoftRGBSample(r: b, g: b, b: b)
        }
        let sector = (h * 6.0).truncatingRemainder(dividingBy: 6.0)
        let i = Int(floor(sector))
        let f = sector - Double(i)
        let p = b * (1.0 - s)
        let q = b * (1.0 - s * f)
        let t = b * (1.0 - s * (1.0 - f))
        switch i {
        case 0: return KavsoftRGBSample(r: b, g: t, b: p)
        case 1: return KavsoftRGBSample(r: q, g: b, b: p)
        case 2: return KavsoftRGBSample(r: p, g: b, b: t)
        case 3: return KavsoftRGBSample(r: p, g: q, b: b)
        case 4: return KavsoftRGBSample(r: t, g: p, b: b)
        default: return KavsoftRGBSample(r: b, g: p, b: q)
        }
    }
}