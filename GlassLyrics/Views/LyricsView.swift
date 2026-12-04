import SwiftUI

struct LyricsView: View {
    @EnvironmentObject private var viewModel: PlayerViewModel
    @State private var userScrolledRecently = false
    @State private var resetScrollTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            if viewModel.isLoadingLyrics {
                loadingState
            } else if viewModel.lyrics.isInstrumental {
                instrumentalState
            } else if viewModel.lyrics.lines.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 26 * viewModel.lyricFontScale) {
                            Spacer()
                                .frame(height: geo.size.height * 0.24)

                            ForEach(Array(viewModel.lyrics.lines.enumerated()), id: \.element.id) { index, line in
                                LyricRowView(
                                    line: line,
                                    index: index,
                                    activeIndex: viewModel.activeLineIndex,
                                    currentTime: viewModel.currentTime,
                                    isSynced: viewModel.lyrics.isSynced,
                                    fontScale: viewModel.lyricFontScale,
                                    blurIntensity: viewModel.blurIntensity,
                                    glowEnabled: viewModel.glowEnabled,
                                    accent: viewModel.palette.accent
                                )
                                .id(index)
                                .onTapGesture {
                                    guard viewModel.lyrics.isSynced else { return }
                                    let generator = UIImpactFeedbackGenerator(style: .light)
                                    generator.impactOccurred()
                                    userScrolledRecently = false
                                    viewModel.seek(to: line.startTime)
                                }
                            }

                            Spacer()
                                .frame(height: geo.size.height * 0.42)
                        }
                        .padding(.horizontal, 26)
                    }
                    .simultaneousGesture(
                        DragGesture().onChanged { _ in
                            userScrolledRecently = true
                            resetScrollTask?.cancel()
                            resetScrollTask = Task {
                                try? await Task.sleep(nanoseconds: 4_000_000_000)
                                if !Task.isCancelled {
                                    await MainActor.run {
                                        userScrolledRecently = false
                                    }
                                }
                            }
                        }
                    )
                    .mask {
                        // Soft top and bottom glass fade mask
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.12),
                                .init(color: .black, location: 0.84),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .onChange(of: viewModel.activeLineIndex) { _, newIndex in
                        guard viewModel.lyrics.isSynced,
                              let newIndex,
                              !userScrolledRecently else { return }
                        withAnimation(.spring(response: 0.62, dampingFraction: 0.84)) {
                            proxy.scrollTo(newIndex, anchor: UnitPoint(x: 0.5, y: 0.36))
                        }
                    }
                    .onChange(of: viewModel.currentTrack?.id) { _, _ in
                        userScrolledRecently = false
                        if !viewModel.lyrics.lines.isEmpty {
                            proxy.scrollTo(0, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(.white)
                .scaleEffect(1.25)
            Text("Fetching synced lyrics…")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var instrumentalState: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
                .symbolEffect(.variableColor.iterative, isActive: viewModel.isPlaying)
            Text("Instrumental")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Enjoy the music")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
        }
        .padding(32)
        .liquidGlass(cornerRadius: 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "text.quote")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white.opacity(0.75))
            Text("No lyrics found")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Try searching for the song manually or play another track on Spotify.")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.68))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .padding(28)
        .liquidGlass(cornerRadius: 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LyricRowView: View {
    let line: LyricLine
    let index: Int
    let activeIndex: Int?
    let currentTime: TimeInterval
    let isSynced: Bool
    let fontScale: Double
    let blurIntensity: Double
    let glowEnabled: Bool
    let accent: Color

    private var isActive: Bool {
        guard isSynced else { return true }
        return activeIndex == index
    }

    private var distanceFromActive: Int {
        guard isSynced, let activeIndex else { return 0 }
        return abs(index - activeIndex)
    }

    private var isPast: Bool {
        guard isSynced, let activeIndex else { return false }
        return index < activeIndex
    }

    private var computedOpacity: Double {
        if !isSynced { return 0.9 }
        if isActive { return 1.0 }
        if isPast { return max(0.20, 0.36 - Double(distanceFromActive) * 0.05) }
        return max(0.24, 0.52 - Double(distanceFromActive) * 0.08)
    }

    private var computedBlur: CGFloat {
        guard isSynced, !isActive, blurIntensity > 0 else { return 0 }
        let base = min(4.2, Double(distanceFromActive) * 1.15)
        return CGFloat(base * blurIntensity)
    }

    var body: some View {
        Group {
            if line.isInstrumental {
                if isActive {
                    InstrumentalDotsView(
                        progress: lineProgress,
                        accent: accent
                    )
                    .padding(.vertical, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            } else if line.hasWordTiming && isActive {
                wordByWordText
                    .font(.system(size: 31 * fontScale, weight: .heavy, design: .rounded))
                    .lineSpacing(5)
                    .multilineTextAlignment(.leading)
                    .shadow(
                        color: glowEnabled ? accent.opacity(0.55) : .clear,
                        radius: glowEnabled ? 16 : 0,
                        x: 0,
                        y: 0
                    )
                    .shadow(
                        color: glowEnabled ? Color.white.opacity(0.32) : .clear,
                        radius: glowEnabled ? 6 : 0,
                        x: 0,
                        y: 0
                    )
            } else {
                Text(line.text)
                    .font(.system(size: (isActive ? 31 : 27) * fontScale, weight: isActive ? .heavy : .bold, design: .rounded))
                    .lineSpacing(5)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(isActive ? Color.white : Color.white.opacity(computedOpacity))
                    .shadow(
                        color: (isActive && glowEnabled) ? accent.opacity(0.55) : .clear,
                        radius: (isActive && glowEnabled) ? 16 : 0,
                        x: 0,
                        y: 0
                    )
                    .shadow(
                        color: (isActive && glowEnabled) ? Color.white.opacity(0.28) : .clear,
                        radius: (isActive && glowEnabled) ? 5 : 0,
                        x: 0,
                        y: 0
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaleEffect(isActive ? 1.03 : 0.97, anchor: .leading)
        .blur(radius: computedBlur)
        .animation(.spring(response: 0.48, dampingFraction: 0.80), value: isActive)
        .animation(.easeOut(duration: 0.35), value: distanceFromActive)
    }

    private var lineProgress: Double {
        let span = max(0.1, line.endTime - line.startTime)
        return min(1, max(0, (currentTime - line.startTime) / span))
    }

    /// Renders word-by-word karaoke highlight for enhanced LRC lines.
    private var wordByWordText: Text {
        line.words.enumerated().reduce(Text("")) { partial, element in
            let (idx, word) = element
            let separator = idx == 0 ? "" : " "
            let isSung = currentTime >= word.startTime
            let isCurrentWord = currentTime >= word.startTime && currentTime < word.endTime

            let wordColor: Color
            if isCurrentWord {
                wordColor = .white
            } else if isSung {
                wordColor = .white.opacity(0.95)
            } else {
                wordColor = .white.opacity(0.38)
            }

            return partial + Text(separator + word.text).foregroundColor(wordColor)
        }
    }
}

private struct InstrumentalDotsView: View {
    let progress: Double
    let accent: Color

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { i in
                let threshold = Double(i) / 3.0
                let dotFill = min(1.0, max(0.25, (progress - threshold) * 3.0))
                Circle()
                    .fill(Color.white.opacity(dotFill))
                    .frame(width: 11, height: 11)
                    .scaleEffect(0.85 + dotFill * 0.3)
                    .shadow(color: accent.opacity(dotFill * 0.7), radius: 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlass(cornerRadius: 18, tintOpacity: 0.06)
    }
}
