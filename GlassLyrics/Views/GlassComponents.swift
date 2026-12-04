import SwiftUI
import UIKit

/// Reusable Liquid / Frosted Glass surface modifier with specular rim lighting.
struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tintOpacity: Double = 0.08

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(tintOpacity + 0.08),
                                        Color.white.opacity(tintOpacity * 0.3),
                                        Color.black.opacity(0.08)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.42),
                                        Color.white.opacity(0.12),
                                        Color.white.opacity(0.04),
                                        Color.white.opacity(0.22)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    }
                    .shadow(color: Color.black.opacity(0.28), radius: 18, x: 0, y: 10)
            }
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 24, tintOpacity: Double = 0.08) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius, tintOpacity: tintOpacity))
    }
}

struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 16
    var isActive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.88))
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Circle()
                                .fill(isActive ? Color.white.opacity(0.22) : Color.white.opacity(0.06))
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.1)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.9
                                )
                        }
                }
        }
        .buttonStyle(GlassPressStyle())
    }
}

struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct GlassAlbumArt: View {
    let image: UIImage?
    let accent: Color
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [accent.opacity(0.75), Color.indigo.opacity(0.6)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.9)
        }
        .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 5)
    }
}

struct GlassProgressBar: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let accent: Color
    let onSeek: (TimeInterval) -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    private var displayedFraction: Double {
        if isDragging { return dragFraction }
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: isDragging ? 8 : 5)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.95), accent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * displayedFraction), height: isDragging ? 8 : 5)
                        .shadow(color: accent.opacity(0.65), radius: isDragging ? 8 : 4)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            dragFraction = min(1, max(0, value.location.x / max(geo.size.width, 1)))
                        }
                        .onEnded { value in
                            let finalFraction = min(1, max(0, value.location.x / max(geo.size.width, 1)))
                            isDragging = false
                            onSeek(finalFraction * duration)
                        }
                )
            }
            .frame(height: 18)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDragging)

            HStack {
                Text(formatTime(isDragging ? dragFraction * duration : currentTime))
                Spacer()
                Text("-\(formatTime(max(0, duration - (isDragging ? dragFraction * duration : currentTime))))")
            }
            .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.65))
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
