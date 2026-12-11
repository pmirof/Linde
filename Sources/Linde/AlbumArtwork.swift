import AppKit
import ImageIO

struct AlbumArtwork {
    enum Source: Equatable {
        case data(Data)
        case url(URL)
    }

    let image: CGImage
    let tint: CGColor?

    static func load(_ source: Source) async -> AlbumArtwork? {
        let data: Data
        switch source {
        case .data(let bytes):
            data = bytes
        case .url(let url):
            guard let (bytes, response) = try? await URLSession.shared.data(from: url),
                  let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { return nil }
            data = bytes
        }

        guard !Task.isCancelled, data.count <= 8_000_000,
              let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 192,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options) else { return nil }
        return AlbumArtwork(image: image, tint: dominantTint(in: image))
    }

    private struct HueSample {
        var rgb = SIMD3<Double>.zero
        var weight = 0.0
    }

    private static func dominantTint(in image: CGImage) -> CGColor? {
        let size = 24
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes in
            let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let context = CGContext(
                data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: colorSpace, bitmapInfo: format
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard rendered else { return nil }

        var samples = [HueSample](repeating: HueSample(), count: 18)
        var visiblePixels = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3])
            guard alpha >= 128 else { continue }
            visiblePixels += 1
            let rgb = SIMD3(
                Double(pixels[index]) / alpha,
                Double(pixels[index + 1]) / alpha,
                Double(pixels[index + 2]) / alpha
            )
            let color = NSColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
            let chroma = color.saturationComponent * color.brightnessComponent
            guard chroma > 0.09 else { continue }
            let bin = Int((color.hueComponent * Double(samples.count)).rounded()) % samples.count
            let weight = chroma * alpha / 255
            samples[bin].weight += weight
            samples[bin].rgb += rgb * weight
        }

        guard visiblePixels > 0, let dominant = samples.max(by: { $0.weight < $1.weight }) else { return nil }
        guard dominant.weight > Double(visiblePixels) * 0.003 else {
            return CGColor(srgbRed: 0.84, green: 0.84, blue: 0.84, alpha: 1)
        }
        return readableTint(dominant.rgb / dominant.weight)
    }

    private static func readableTint(_ rgb: SIMD3<Double>) -> CGColor {
        let brightest = max(rgb.x, rgb.y, rgb.z)
        let softened = rgb / brightest * 0.75 + SIMD3(repeating: 0.22)
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        func sRGB(_ channel: Double) -> Double {
            channel <= 0.0031308 ? channel * 12.92 : 1.055 * pow(channel, 1 / 2.4) - 0.055
        }

        // Lift dark hues in linear light so the signal stays legible on black.
        let linearRGB = SIMD3(linear(softened.x), linear(softened.y), linear(softened.z))
        let luminance = linearRGB.x * 0.2126 + linearRGB.y * 0.7152 + linearRGB.z * 0.0722
        let lift = max(0, (0.30 - luminance) / (1 - luminance))
        let adjusted = linearRGB * (1 - lift) + SIMD3(repeating: lift)
        return CGColor(srgbRed: sRGB(adjusted.x), green: sRGB(adjusted.y), blue: sRGB(adjusted.z), alpha: 1)
    }
}
