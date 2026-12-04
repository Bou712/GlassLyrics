import SwiftUI
import UIKit

struct ArtworkPalette: Equatable {
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let accent: Color

    static let defaultPalette = ArtworkPalette(
        primary: Color(red: 0.16, green: 0.11, blue: 0.34),
        secondary: Color(red: 0.08, green: 0.28, blue: 0.42),
        tertiary: Color(red: 0.32, green: 0.10, blue: 0.28),
        accent: Color(red: 0.56, green: 0.72, blue: 1.0)
    )
}

enum ColorExtractor {
    /// Samples a small downscaled grid of the album artwork to build a rich 4-color glass gradient palette.
    static func extractPalette(from image: UIImage) -> ArtworkPalette {
        guard let cgImage = image.cgImage else { return .defaultPalette }

        let width = 16
        let height = 16
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var rawData = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let context = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .defaultPalette
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Sample 4 quadrants for natural color variety across the artwork
        let q1 = averageColor(in: rawData, width: width, xRange: 0..<8, yRange: 0..<8)
        let q2 = averageColor(in: rawData, width: width, xRange: 8..<16, yRange: 0..<8)
        let q3 = averageColor(in: rawData, width: width, xRange: 0..<8, yRange: 8..<16)
        let q4 = averageColor(in: rawData, width: width, xRange: 8..<16, yRange: 8..<16)

        let colors = [q1, q2, q3, q4].map { boostVibrancy($0) }
        return ArtworkPalette(
            primary: colors[0],
            secondary: colors[1],
            tertiary: colors[2],
            accent: brightenForAccent(colors[3])
        )
    }

    private static func averageColor(
        in data: [UInt8],
        width: Int,
        xRange: Range<Int>,
        yRange: Range<Int>
    ) -> UIColor {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var count: CGFloat = 0

        for y in yRange {
            for x in xRange {
                let offset = (y * width + x) * 4
                r += CGFloat(data[offset]) / 255.0
                g += CGFloat(data[offset + 1]) / 255.0
                b += CGFloat(data[offset + 2]) / 255.0
                count += 1
            }
        }
        guard count > 0 else { return .systemIndigo }
        return UIColor(red: r / count, green: g / count, blue: b / count, alpha: 1.0)
    }

    private static func boostVibrancy(_ color: UIColor) -> Color {
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        let tunedS = min(1.0, max(0.35, s * 1.25))
        let tunedB = min(0.72, max(0.24, b * 0.95))
        return Color(hue: Double(h), saturation: Double(tunedS), brightness: Double(tunedB))
    }

    private static func brightenForAccent(_ color: UIColor) -> Color {
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        let tunedS = min(0.85, max(0.30, s * 1.1))
        let tunedB = max(0.85, b)
        return Color(hue: Double(h), saturation: Double(tunedS), brightness: Double(tunedB))
    }
}
