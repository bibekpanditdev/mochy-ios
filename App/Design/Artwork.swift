import SwiftUI
import UIKit

/// Where a cover comes from.
enum Cover: Hashable {
    case generated(String)
    case file(String)
    case remote(URL)
    case liked
}

/// The colours a cover gives to the pages around it.
struct CoverColors: Hashable {
    /// 4×4, row by row, for the ambient background.
    var grid: [Color]
    /// One dark colour for playlist and album pages.
    var page: Color
    /// A bright and a darker one for the Random plays card.
    var light: Color
    var deep: Color
    /// The halves of the Timeline and Lyrics players.
    var played: Color
    var remaining: Color
    /// What white in soft light looks like on the lyrics page. One tint for the whole page.
    var lyric: SIMD3<Double>

    static let fallback = CoverColors(
        grid: (0..<16).map { Color(white: 0.35 - Double($0 / 4) * 0.09) },
        page: Color(hex: 0x1A1A1A), light: Color(hex: 0xDEA0AC), deep: Color(hex: 0x7C82B4),
        played: Color(hex: 0x7A6C6C), remaining: Color(hex: 0x514848), lyric: SIMD3(repeating: 0.36))
}

enum Artwork {
    static let folder = URL.applicationSupportDirectory.appending(path: "Artwork", directoryHint: .isDirectory)

    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()
    private static let colorCache = NSCache<NSString, Box>()
    private final class Box { let colors: CoverColors; init(_ colors: CoverColors) { self.colors = colors } }

    private static func key(_ cover: Cover, _ large: Bool) -> NSString { "\(cover)|\(large)" as NSString }

    static func cached(_ cover: Cover, large: Bool) -> UIImage? {
        images.object(forKey: key(cover, large)) ?? (large ? images.object(forKey: key(cover, false)) : nil)
    }

    static func load(_ cover: Cover, large: Bool) async -> UIImage? {
        let id = key(cover, large)
        if let hit = images.object(forKey: id) { return hit }
        let side: CGFloat = large ? 1200 : 420
        let image: UIImage?
        switch cover {
        case .generated(let seed):
            image = await Task.detached { CoverArt.draw(seed: seed, side: side) }.value
        case .liked:
            image = await Task.detached { CoverArt.drawLiked(side: side) }.value
        case .file(let name):
            image = await fit(UIImage(contentsOfFile: folder.appending(path: name).path), side)
        case .remote(let url):
            guard let data = await download(url, large: large) else { return nil }
            image = await fit(UIImage(data: data), side)
        }
        if let image { images.setObject(image, forKey: id) }
        return image
    }

    private static func download(_ url: URL, large: Bool) async -> Data? {
        func fetch(_ address: String) async -> Data? {
            guard let url = URL(string: address), let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        var address = url.absoluteString
        if large { address = address.replacingOccurrences(of: "/480x480.jpg", with: "/1000x1000.jpg") }
        if let data = await fetch(address) { return data }
        // Audius keeps every cover on many servers under the same path, and single ones come and go.
        guard url.path.hasPrefix("/content/") else { return nil }
        return await fetch("https://creatornode.audius.co\(url.path)")
    }

    private static func fit(_ image: UIImage?, _ side: CGFloat) async -> UIImage? {
        guard let image else { return nil }
        let scale = side / min(image.size.width, image.size.height)
        guard scale < 1 else { return image }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return await image.byPreparingThumbnail(ofSize: size) ?? image
    }

    static func cachedColors(_ cover: Cover) -> CoverColors? {
        colorCache.object(forKey: key(cover, false))?.colors
    }

    static func colors(_ cover: Cover) async -> CoverColors {
        if let hit = cachedColors(cover) { return hit }
        guard let image = await load(cover, large: false)?.cgImage else { return .fallback }
        let colors = await Task.detached { sample(image) }.value
        colorCache.setObject(Box(colors), forKey: key(cover, false))
        return colors
    }

    static func sample(_ image: CGImage) -> CoverColors {
        let n = 4
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                          bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return .fallback }

        var grid: [Color] = []
        var sum = SIMD3<Double>()
        var best = (score: CGFloat(-1), hue: CGFloat(0), saturation: CGFloat(0), brightness: CGFloat(0))
        for i in 0..<(n * n) {
            let color = UIColor(red: CGFloat(bytes[i * 4]) / 255, green: CGFloat(bytes[i * 4 + 1]) / 255,
                                blue: CGFloat(bytes[i * 4 + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            let cell = vivid(hue: h, saturation: s, brightness: b)
            grid.append(Color(cell))
            sum += cell
            if s * b > best.score { best = (s * b, h, s, b) }
        }
        // Mochy works these two out in HSL: 42 % of the cover's saturation, lightness 0.45 and 0.30.
        let quiet = min(max(lightness(best.saturation, best.brightness).saturation * 0.42, 0.06), 0.24)
        func tone(_ light: Double) -> Color { Color(hsl(best.hue, quiet, light)) }
        return CoverColors(grid: grid, page: Color(hue: best.hue, saturation: min(best.saturation, 0.7), brightness: 0.24),
                           light: Color(hue: best.hue, saturation: min(best.saturation, 0.8), brightness: 0.85),
                           deep: Color(hue: best.hue, saturation: min(best.saturation, 0.85), brightness: 0.4),
                           played: tone(0.45), remaining: tone(0.3),
                           lyric: softLight(sum / Double(n * n) * 0.6))
    }

    /// Mochy's version of a cover colour for the player's background: darker and stronger, so white text stays readable. Source: AmbientColors.kt.
    static func vivid(hue: Double, saturation: Double, brightness: Double) -> SIMD3<Double> {
        let (s, l) = lightness(saturation, brightness)
        let colourful = min(max((s - 0.06) / 0.2, 0), 1)
        let color = hsl(hue, min(s * (1 + 0.45 * colourful) + 0.08 * colourful, 0.9), 0.1 + 0.42 * l)
        let seen = 0.2126 * color.x + 0.7152 * color.y + 0.0722 * color.z
        return color * min(1, 0.6 / max(seen, 0.001))
    }

    /// HSB to HSL, without the hue, which is the same.
    private static func lightness(_ saturation: Double, _ brightness: Double) -> (saturation: Double, light: Double) {
        let light = brightness * (1 - saturation / 2)
        return ((brightness - light) / max(min(light, 1 - light), 0.001), light)
    }

    static func hsl(_ hue: Double, _ saturation: Double, _ light: Double) -> SIMD3<Double> {
        let spread = saturation * min(light, 1 - light)
        func channel(_ n: Double) -> Double {
            let k = (n + hue * 12).truncatingRemainder(dividingBy: 12)
            return light - spread * max(-1, min(k - 3, 9 - k, 1))
        }
        return SIMD3(channel(0), channel(8), channel(4))
    }

    /// White over a colour in soft light, as the W3C compositing rules define it.
    static func softLight(_ under: SIMD3<Double>) -> SIMD3<Double> {
        func one(_ c: Double) -> Double { c <= 0.25 ? ((16 * c - 12) * c + 4) * c : c.squareRoot() }
        return SIMD3(one(under.x), one(under.y), one(under.z))
    }
}

/// Artwork for songs that have none, drawn from a seed so the same album always looks the same.
enum CoverArt {
    private static func hash(_ text: String) -> UInt64 {
        text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    private static func canvas(_ side: CGFloat, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { draw($0.cgContext) }
    }

    private static func gradient(_ c: CGContext, _ colors: [UIColor], from: CGPoint, to: CGPoint) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        c.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func draw(seed: String, side: CGFloat) -> UIImage {
        let h = hash(seed)
        func part(_ shift: UInt64, _ range: UInt64) -> CGFloat { CGFloat((h >> shift) % range) }
        let hue = part(0, 360) / 360
        let other = (hue + 0.08 + part(9, 30) / 100).truncatingRemainder(dividingBy: 1)
        let ink = UIColor(hue: other, saturation: 0.35, brightness: 1, alpha: 1)

        return canvas(side) { c in
            gradient(c, [UIColor(hue: hue, saturation: 0.62, brightness: 0.86, alpha: 1),
                         UIColor(hue: other, saturation: 0.78, brightness: 0.30, alpha: 1)],
                     from: .zero, to: CGPoint(x: side * (0.3 + part(17, 60) / 100), y: side))
            switch h >> 24 & 3 {
            case 0: // a sun over water
                let r = side * (0.2 + part(28, 10) / 100)
                c.setFillColor(ink.cgColor)
                c.fillEllipse(in: CGRect(x: side / 2 - r, y: side * 0.44 - r, width: r * 2, height: r * 2))
                for i in 0..<9 {
                    let y = side * (0.52 + CGFloat(i) * 0.055)
                    c.setFillColor(UIColor(hue: other, saturation: 0.8, brightness: 0.26, alpha: 0.75).cgColor)
                    c.fill(CGRect(x: 0, y: y, width: side, height: side * (0.012 + CGFloat(i) * 0.005)))
                }
            case 1: // rings
                c.setStrokeColor(ink.withAlphaComponent(0.8).cgColor)
                let center = CGPoint(x: side * (0.25 + part(30, 50) / 100), y: side * (0.3 + part(37, 45) / 100))
                for i in 1..<12 {
                    let r = side * 0.07 * CGFloat(i)
                    c.setLineWidth(side * 0.004 * CGFloat(12 - i))
                    c.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                }
            case 2: // hills
                for layer in 0..<4 {
                    let base = side * (0.42 + CGFloat(layer) * 0.15)
                    c.move(to: CGPoint(x: 0, y: side))
                    for step in 0...40 {
                        let x = CGFloat(step) / 40
                        let wave = sin(x * (4 + part(28, 4)) + CGFloat(layer) * 1.7 + part(33, 6))
                        c.addLine(to: CGPoint(x: x * side, y: base + wave * side * 0.055))
                    }
                    c.addLine(to: CGPoint(x: side, y: side))
                    c.closePath()
                    c.setFillColor(UIColor(hue: other, saturation: 0.7, brightness: 0.62 - CGFloat(layer) * 0.14, alpha: 0.9).cgColor)
                    c.fillPath()
                }
            default: // overlapping discs
                for i in 0..<5 {
                    let s = UInt64(i * 5)
                    let r = side * (0.12 + part(20 + s, 20) / 100)
                    c.setFillColor(UIColor(hue: (hue + CGFloat(i) * 0.09).truncatingRemainder(dividingBy: 1),
                                           saturation: 0.55, brightness: 0.95, alpha: 0.55).cgColor)
                    c.fillEllipse(in: CGRect(x: side * part(22 + s, 80) / 100, y: side * part(25 + s, 80) / 100,
                                             width: r * 2, height: r * 2))
                }
            }
        }
    }

    static func drawLiked(side: CGFloat) -> UIImage {
        canvas(side) { c in
            gradient(c, [UIColor(red: 0.98, green: 0.45, blue: 0.55, alpha: 1), UIColor(red: 0.42, green: 0.10, blue: 0.36, alpha: 1)],
                     from: .zero, to: CGPoint(x: side, y: side))
            let config = UIImage.SymbolConfiguration(pointSize: side * 0.4, weight: .bold)
            if let heart = UIImage(systemName: "heart.fill", withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                heart.draw(at: CGPoint(x: (side - heart.size.width) / 2, y: (side - heart.size.height) / 2))
            }
        }
    }
}

struct CoverImage: View {
    let cover: Cover
    var large = false
    @State private var image: UIImage?

    init(_ cover: Cover, large: Bool = false) {
        self.cover = cover
        self.large = large
        _image = State(initialValue: Artwork.cached(cover, large: large))
    }

    var body: some View {
        Theme.bone
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: cover) {
                if let loaded = await Artwork.load(cover, large: large), !Task.isCancelled { image = loaded }
            }
            .accessibilityHidden(true)
    }
}
