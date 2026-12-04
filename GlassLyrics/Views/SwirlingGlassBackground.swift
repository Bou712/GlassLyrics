import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Exact SwiftUI + CoreImage port of Beautiful Lyrics' 4-circle rotating blurred cover art shader
/// (from surfbryce/beautiful-lyrics `Shared.ts` & `Shaders.ts`).
struct SwirlingGlassBackground: View {
    let blurredArt: UIImage?
    let palette: ArtworkPalette
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            // Beautiful Lyrics uses `performance.now() / 3500`
            let time = now / (isPlaying ? 3.5 : 10.0)

            Canvas(rendersAsynchronously: true) { context, size in
                // Rich base color derived from artwork so there are never black gaps
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(
                        Gradient(colors: [palette.primary, palette.secondary, palette.tertiary]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: size.height)
                    )
                )

                guard let blurredArt else { return }
                let resolved = context.resolve(Image(uiImage: blurredArt))
                let isLandscape = size.width > size.height
                let largestAxis = max(size.width, size.height)

                // 1. BackgroundCircle: center, radius = largestAxis * 1.5, speed = -0.25, alpha = 1.0
                drawRotatingCircle(
                    in: &context,
                    image: resolved,
                    origin: CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                    radius: largestAxis * 1.5,
                    angle: -time * 0.25,
                    opacity: 1.0
                )

                // 2. CenterCircle: center, radius = largestAxis * (landscape ? 1.0 : 0.75), speed = +0.5, alpha = 0.75
                drawRotatingCircle(
                    in: &context,
                    image: resolved,
                    origin: CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                    radius: largestAxis * (isLandscape ? 1.0 : 0.75),
                    angle: time * 0.5,
                    opacity: 0.75
                )

                // 3. LeftCircle: bottom-left (0, h), radius = largestAxis * 0.75, speed = +1.0, alpha = 0.5
                drawRotatingCircle(
                    in: &context,
                    image: resolved,
                    origin: CGPoint(x: 0, y: size.height),
                    radius: largestAxis * 0.75,
                    angle: time * 1.0,
                    opacity: 0.50
                )

                // 4. RightCircle: top-right (w, 0), radius = largestAxis * (landscape ? 0.65 : 0.5), speed = -0.75, alpha = 0.5
                drawRotatingCircle(
                    in: &context,
                    image: resolved,
                    origin: CGPoint(x: size.width, y: 0),
                    radius: largestAxis * (isLandscape ? 0.65 : 0.50),
                    angle: -time * 0.75,
                    opacity: 0.50
                )

                // Subtle contrast veil so white lyrics pop cleanly like Beautiful Lyrics
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color.black.opacity(0.18))
                )
            }
        }
        .ignoresSafeArea()
    }

    private func drawRotatingCircle(
        in context: inout GraphicsContext,
        image: GraphicsContext.ResolvedImage,
        origin: CGPoint,
        radius: CGFloat,
        angle: Double,
        opacity: Double
    ) {
        let diameter = radius * 2.0
        context.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: origin.x, y: origin.y)
            layer.rotate(by: .radians(angle))
            let rect = CGRect(x: -radius, y: -radius, width: diameter, height: diameter)
            layer.draw(image, in: rect)
        }
    }
}

enum BlurredArtworkBuilder {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Replicates Beautiful Lyrics' `GenerateBlurredCoverArt`:
    /// crops artwork to a square circle, pads it, boosts saturation slightly, and applies a smooth Gaussian blur.
    static func makeBlurredCircleArt(from source: UIImage) -> UIImage? {
        let targetSide: CGFloat = 240
        let blurRadius: CGFloat = 34
        let padding: CGFloat = blurRadius * 2.2
        let canvasSide = targetSide + padding * 2

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvasSide, height: canvasSide), format: format)
        let circularPadded = renderer.image { ctx in
            let drawRect = CGRect(x: padding, y: padding, width: targetSide, height: targetSide)
            let path = UIBezierPath(ovalIn: drawRect)
            path.addClip()

            // Aspect-fill into square
            let imgSize = source.size
            let scale = max(targetSide / max(imgSize.width, 1), targetSide / max(imgSize.height, 1))
            let scaledW = imgSize.width * scale
            let scaledH = imgSize.height * scale
            let x = drawRect.midX - scaledW / 2
            let y = drawRect.midY - scaledH / 2
            source.draw(in: CGRect(x: x, y: y, width: scaledW, height: scaledH))
        }

        guard let ciInput = CIImage(image: circularPadded) else { return circularPadded }

        // Slight saturation/contrast lift like Beautiful Lyrics' vibrant backgrounds
        let colorFilter = CIFilter.colorControls()
        colorFilter.inputImage = ciInput
        colorFilter.saturation = 1.28
        colorFilter.contrast = 1.06
        colorFilter.brightness = -0.02

        let blurFilter = CIFilter.gaussianBlur()
        blurFilter.inputImage = colorFilter.outputImage ?? ciInput
        blurFilter.radius = Float(blurRadius)

        guard let output = blurFilter.outputImage,
              let cgOut = ciContext.createCGImage(output, from: ciInput.extent) else {
            return circularPadded
        }

        return UIImage(cgImage: cgOut)
    }
}
