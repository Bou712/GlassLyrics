import SwiftUI
import UIKit

/// Dynamic swirling album-art + liquid glass ambient background inspired by Beautiful Lyrics & Glassy.
struct SwirlingGlassBackground: View {
    let artwork: UIImage?
    let palette: ArtworkPalette
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let speed: Double = isPlaying ? 0.22 : 0.06
            let phase = t * speed

            GeometryReader { geo in
                let size = max(geo.size.width, geo.size.height)

                ZStack {
                    // Deep base
                    Color(red: 0.04, green: 0.04, blue: 0.07)

                    // Morphing color orbs extracted from album art
                    ZStack {
                        Circle()
                            .fill(palette.primary)
                            .frame(width: size * 0.95, height: size * 0.95)
                            .offset(
                                x: cos(phase * 0.9) * geo.size.width * 0.30,
                                y: sin(phase * 0.7) * geo.size.height * 0.28
                            )
                            .blur(radius: 110)

                        Circle()
                            .fill(palette.secondary)
                            .frame(width: size * 0.85, height: size * 0.85)
                            .offset(
                                x: sin(phase * 0.65 + 1.8) * geo.size.width * 0.35,
                                y: cos(phase * 0.85 + 1.1) * geo.size.height * 0.30
                            )
                            .blur(radius: 120)

                        Circle()
                            .fill(palette.tertiary)
                            .frame(width: size * 0.75, height: size * 0.75)
                            .offset(
                                x: cos(phase * 0.55 + 3.4) * geo.size.width * 0.28,
                                y: sin(phase * 0.75 + 2.6) * geo.size.height * 0.25
                            )
                            .blur(radius: 100)
                    }
                    .opacity(0.88)

                    // Swirling blurred album artwork layers (Beautiful Lyrics signature look)
                    if let artwork {
                        ZStack {
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                                .frame(width: size * 1.45, height: size * 1.45)
                                .rotationEffect(.radians(phase * 0.35))
                                .blur(radius: 75)
                                .opacity(0.42)
                                .blendMode(.screen)

                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                                .frame(width: size * 1.35, height: size * 1.35)
                                .rotationEffect(.radians(-phase * 0.25 + 1.2))
                                .scaleEffect(1.1 + 0.06 * sin(phase * 0.8))
                                .blur(radius: 90)
                                .opacity(0.32)
                                .blendMode(.plusLighter)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    }

                    // Soft glass contrast vignette so white lyrics stay razor-sharp
                    RadialGradient(
                        colors: [
                            Color.black.opacity(0.14),
                            Color.black.opacity(0.46)
                        ],
                        center: .center,
                        startRadius: geo.size.width * 0.15,
                        endRadius: size * 0.85
                    )

                    // Subtle top-down frosted sheen
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.06),
                            Color.clear,
                            Color.black.opacity(0.35)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .ignoresSafeArea()
            }
        }
        .ignoresSafeArea()
    }
}
