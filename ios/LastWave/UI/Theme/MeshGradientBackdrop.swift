import SwiftUI
import UIKit

// MARK: - Artwork Memory Cache

/// Main-actor image cache backed by `NSCache` (no external dependencies).
/// Networking uses nonisolated `URLSession` APIs; decoding happens on the main actor.
@MainActor
final class ArtworkImageCache {
    static let shared = ArtworkImageCache()

    private let cache: NSCache<NSURL, UIImage>
    private let session: URLSession

    private init() {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 220
        cache.totalCostLimit = 96 * 1024 * 1024
        self.cache = cache
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)
    }

    func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func store(_ image: UIImage, for url: URL) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        var request = URLRequest(url: url)
        request.setValue("LastWave-iOS/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let image = UIImage(data: data) else { return nil }
            store(image, for: url)
            return image
        } catch {
            return nil
        }
    }

    /// Drops in-memory artwork plus the disk/memory URL cache used for cover art.
    func clear() {
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
        URLCache.shared.removeAllCachedResponses()
    }
}

// MARK: - ArtworkImage

/// Cached, rounded, aspect-fill artwork view with a placeholder.
struct ArtworkImage: View {
    let url: String?
    var cornerRadius: CGFloat = 14
    var symbol: String = "music.note"
    var size: CGFloat? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var didFail = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
        )
        .task(id: url) { await loadImage() }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [theme.accent.opacity(0.75), theme.accentSecondary.opacity(0.65), theme.palette.tertiary.opacity(0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: didFail ? "music.note" : symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .symbolEffect(.pulse, options: .repeating, isActive: !didFail && url != nil && !reduceMotion)
        }
    }

    private func loadImage() async {
        didFail = false
        guard let raw = url, let parsed = URL(string: raw), !raw.isEmpty else {
            image = nil
            return
        }
        if let hit = ArtworkImageCache.shared.cached(parsed) {
            image = hit
            return
        }
        let loaded = await ArtworkImageCache.shared.load(parsed)
        guard !Task.isCancelled else { return }
        if let loaded {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { image = loaded }
        } else {
            image = nil
            didFail = true
        }
    }
}

// MARK: - Artwork Color Extraction

enum ArtworkColorExtractor {
    /// Extracts a vivid 9-color mesh palette from artwork, falling back to the theme mesh.
    @MainActor
    static func meshColors(from image: UIImage, fallback: [Color]) -> [Color] {
        guard let cgImage = image.cgImage else { return fallback }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return fallback }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        struct Sample {
            var r: Double
            var g: Double
            var b: Double
            var a: Double
            var lum: Double
            var sat: Double
        }

        var samples: [Sample] = []
        samples.reserveCapacity(side * side)
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[idx + 3]) / 255.0
            guard a > 0.15 else { continue }
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC <= 0.0001 ? 0 : (maxC - minC) / maxC
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            samples.append(Sample(r: r, g: g, b: b, a: a, lum: lum, sat: sat))
        }
        guard samples.count > 8 else { return fallback }

        let sorted = samples.sorted { $0.lum < $1.lum }
        func average(_ slice: ArraySlice<Sample>) -> (Double, Double, Double) {
            guard !slice.isEmpty else { return (0.3, 0.3, 0.4) }
            var r = 0.0, g = 0.0, b = 0.0
            for s in slice { r += s.r; g += s.g; b += s.b }
            let n = Double(slice.count)
            return (r / n, g / n, b / n)
        }

        let third = max(1, sorted.count / 3)
        let low = average(sorted.prefix(third))
        let mid = average(sorted.dropFirst(third).prefix(third))
        let high = average(sorted.suffix(third))

        let vivid = sorted.max { ($0.sat * (0.35 + $0.lum)) < ($1.sat * (0.35 + $1.lum)) }
        let accent = vivid.map { ($0.r, $0.g, $0.b) } ?? high

        func boosted(_ rgb: (Double, Double, Double), factor: Double, bias: Double = 0) -> Color {
            let (r, g, b) = rgb
            let avg = (r + g + b) / 3.0
            func channel(_ v: Double) -> Double {
                min(1.0, max(0.0, (avg + (v - avg) * factor) + bias))
            }
            return Color(.sRGB, red: channel(r), green: channel(g), blue: channel(b), opacity: 1.0)
        }

        let darkBase = boosted(low, factor: 0.9, bias: -0.06)
        let deepBase = boosted(low, factor: 0.8, bias: -0.14)
        let midColor = boosted(mid, factor: 1.35)
        let accentColor = boosted(accent, factor: 1.55, bias: 0.04)

        return [
            deepBase,
            boosted(mid, factor: 1.2),
            darkBase,
            midColor,
            accentColor,
            boosted(high, factor: 1.25),
            deepBase,
            boosted(accent, factor: 1.1),
            darkBase
        ]
    }
}

// MARK: - Mesh Gradient Backdrop

/// A 3x3 `MeshGradient` layer.
struct MeshBackdropLayer: View {
    var colors: [Color]
    var showsBleed: Bool = true

    private static let points: [SIMD2<Float>] = [
        SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.5, 0.0), SIMD2<Float>(1.0, 0.0),
        SIMD2<Float>(0.0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1.0, 0.5),
        SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.5, 1.0), SIMD2<Float>(1.0, 1.0)
    ]

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let safe = colors.count == 9 ? colors : theme.meshColors()
        MeshGradient(width: 3, height: 3, points: Self.points, colors: safe)
    }
}

/// Crossfades album-art-derived `MeshGradient` palettes whenever the playing track changes.
struct CrossfadingMeshBackdrop: View {
    var colors: [Color]
    var transitionKey: String
    var showsBleed: Bool = true

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outgoing: [Color]?
    @State private var lastColors: [Color] = []

    var body: some View {
        ZStack {
            MeshBackdropLayer(colors: theme.meshColors(alpha: 0.9), showsBleed: false)
            if let outgoing {
                MeshBackdropLayer(colors: outgoing, showsBleed: showsBleed)
                    .transition(.opacity)
            }
            MeshBackdropLayer(colors: colors, showsBleed: showsBleed)
                .id(transitionKey)
                .transition(.opacity)
        }
        .onAppear { lastColors = colors }
        .onChange(of: colors) { _, newValue in
            if outgoing == nil { lastColors = newValue }
        }
        .onChange(of: transitionKey) { _, newValue in
            let old = lastColors
            lastColors = colors
            guard !reduceMotion else {
                outgoing = nil
                return
            }
            withAnimation(.easeInOut(duration: 1.15)) {
                outgoing = old
            }
            let key = newValue
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                guard key == transitionKey else { return }
                withAnimation(.easeOut(duration: 0.35)) { outgoing = nil }
            }
        }
        .ignoresSafeArea()
    }
}

/// Full-screen app layer background: neutral iOS Settings-style grouped gradient
/// (light gray → white in Light, dark gray → black in Dark, pure black in AMOLED).
///
/// Artwork-tinted blur and mesh gradients are reserved for the Now Playing stage
/// (`NowPlayingBackdrop`) and never tint the app-level layers.
struct AppBackdrop: View {
    var accentColors: [Color]? = nil
    var transitionKey: String = "app"

    @Environment(ThemeController.self) private var theme

    var body: some View {
        ZStack {
            theme.backgroundGradient
            if !theme.isPureBlack {
                RadialGradient(
                    colors: [theme.accent.opacity(theme.colorScheme == .light ? 0.04 : 0.07), .clear],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 440
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Apple Music-Style Now Playing Backdrop

/// Full-bleed Now Playing stage backdrop: heavily blurred album artwork layered with the
/// artwork-derived 3x3 `MeshGradient` and dark scrims for white-on-dark legibility.
/// Crossfades whenever the playing track (and therefore the artwork + mesh palette) changes.
struct NowPlayingBackdrop: View {
    var artworkUrl: String?
    var meshColors: [Color]
    var transitionKey: String

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var artworkImage: UIImage?
    @State private var loadedUrl: String?
    @State private var breathePhase = false

    var body: some View {
        let shouldBreathe = theme.animatedBackdrop && !reduceMotion
        ZStack {
            Color.black

            if let artworkImage {
                GeometryReader { proxy in
                    Image(uiImage: artworkImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(shouldBreathe ? (breathePhase ? 1.50 : 1.38) : 1.42)
                        .offset(
                            x: shouldBreathe ? (breathePhase ? 10 : -10) : 0,
                            y: shouldBreathe ? (breathePhase ? -8 : 8) : 0
                        )
                        .blur(radius: 70, opaque: true)
                        .saturation(1.35)
                        .opacity(0.72)
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }

            CrossfadingMeshBackdrop(colors: meshColors, transitionKey: transitionKey)
                .opacity(artworkImage == nil ? 1.0 : 0.56)

            Color.black.opacity(0.22)

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.46), location: 0.0),
                    .init(color: .black.opacity(0.12), location: 0.30),
                    .init(color: .black.opacity(0.24), location: 0.64),
                    .init(color: .black.opacity(0.76), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .onAppear {
            guard shouldBreathe else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                breathePhase = true
            }
        }
        .onChange(of: shouldBreathe) { _, active in
            if active {
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                    breathePhase = true
                }
            } else {
                breathePhase = false
            }
        }
        .task(id: artworkUrl) { await loadArtwork() }
    }

    private func loadArtwork() async {
        guard let raw = artworkUrl, !raw.isEmpty, let url = URL(string: raw) else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                artworkImage = nil
                loadedUrl = nil
            }
            return
        }
        if loadedUrl == raw, artworkImage != nil { return }
        if let hit = ArtworkImageCache.shared.cached(url) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) {
                artworkImage = hit
                loadedUrl = raw
            }
            return
        }
        let loaded = await ArtworkImageCache.shared.load(url)
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.45)) {
            artworkImage = loaded
            loadedUrl = raw
        }
    }
}
