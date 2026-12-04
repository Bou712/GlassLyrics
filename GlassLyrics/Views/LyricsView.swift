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
                        LazyVStack(alignment: .leading, spacing: 15 * viewModel.lyricFontScale) {
                            Spacer()
                                .frame(height: viewModel.lyrics.isSynced ? geo.size.height * 0.14 : 18)

                            ForEach(Array(viewModel.lyrics.lines.enumerated()), id: \.element.id) { index, line in
                                LyricRowView(
                                    line: line,
                                    index: index,
                                    activeIndex: viewModel.activeLineIndex,
                                    currentTime: viewModel.currentTime,
                                    syncType: viewModel.lyrics.syncType,
                                    fontScale: viewModel.lyricFontScale,
                                    blurIntensity: viewModel.blurIntensity,
                                    glowEnabled: viewModel.glowEnabled
                                )
                                .id(index)
                                .onTapGesture {
                                    guard viewModel.lyrics.isSynced, !line.isInstrumental else { return }
                                    let generator = UIImpactFeedbackGenerator(style: .light)
                                    generator.impactOccurred()
                                    userScrolledRecently = false
                                    viewModel.seek(to: line.startTime)
                                }
                            }

                            Spacer()
                                .frame(height: geo.size.height * 0.36)
                        }
                        .padding(.horizontal, 22)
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
                        // Soft Beautiful Lyrics top & bottom edge fade
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.06),
                                .init(color: .black, location: 0.88),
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
                        withAnimation(.spring(response: 0.58, dampingFraction: 0.86)) {
                            proxy.scrollTo(newIndex, anchor: UnitPoint(x: 0.5, y: 0.30))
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
        VStack(spacing: 14) {
            ProgressView()
                .tint(.white)
                .scaleEffect(1.15)
            Text("Loading lyrics…")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var instrumentalState: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
                .symbolEffect(.variableColor.iterative, isActive: viewModel.isPlaying)
            Text("Instrumental")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("No lyrics available")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
            Text("Tap the search icon to look up lyrics manually.")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LyricRowView: View {
    let line: LyricLine
    let index: Int
    let activeIndex: Int?
    let currentTime: TimeInterval
    let syncType: LyricsSyncType
    let fontScale: Double
    let blurIntensity: Double
    let glowEnabled: Bool

    private var isSynced: Bool {
        syncType != .staticText
    }

    private var isActive: Bool {
        guard isSynced else { return false }
        return activeIndex == index
    }

    private var isPast: Bool {
        guard isSynced, let activeIndex else { return false }
        return index < activeIndex
    }

    private var distanceFromActive: Int {
        guard isSynced, let activeIndex else { return 0 }
        return abs(index - activeIndex)
    }

    /// Exact Beautiful Lyrics opacity constants from `Lyrics.scss`:
    /// --vocal-idle-opacity: 0.51, --vocal-active-opacity: 1, --vocal-sung-opacity: 0.497
    private var computedOpacity: Double {
        if !isSynced { return 0.94 }
        if isActive { return 1.0 }
        if isPast { return 0.497 }
        return 0.51
    }

    private var computedBlur: CGFloat {
        guard isSynced, !isActive, blurIntensity > 0 else { return 0 }
        let base = min(2.4, Double(distanceFromActive) * 0.65)
        return CGFloat(base * blurIntensity)
    }

    private var lineProgress: Double {
        let span = max(0.1, line.endTime - line.startTime)
        return min(1, max(0, (currentTime - line.startTime) / span))
    }

    var body: some View {
        let alignment: HorizontalAlignment = line.oppositeAligned ? .trailing : .leading
        let textAlignment: TextAlignment = line.oppositeAligned ? .trailing : .leading

        VStack(alignment: alignment, spacing: 5) {
            if line.isInstrumental {
                if isActive {
                    InterludeDotsView(progress: lineProgress)
                        .padding(.vertical, 6)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            } else if line.hasSyllableTiming && isActive {
                syllableKaraokeText
                    .font(.system(size: 24.5 * fontScale, weight: .bold))
                    .lineSpacing(3)
                    .multilineTextAlignment(textAlignment)
                    .shadow(
                        color: glowEnabled ? Color.white.opacity(0.45) : .clear,
                        radius: glowEnabled ? 10 : 0
                    )
            } else {
                Text(line.text)
                    .font(.system(size: 24 * fontScale, weight: .bold))
                    .lineSpacing(3)
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(Color.white.opacity(computedOpacity))
                    .shadow(
                        color: (isActive && glowEnabled) ? Color.white.opacity(0.48) : .clear,
                        radius: (isActive && glowEnabled) ? 10 : 0
                    )
            }

            if let bg = line.backgroundText, !bg.isEmpty {
                Text(bg)
                    .font(.system(size: 16 * fontScale, weight: .semibold))
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(Color.white.opacity(isActive ? 0.72 : 0.34))
            }
        }
        .frame(maxWidth: .infinity, alignment: line.oppositeAligned ? .trailing : .leading)
        .scaleEffect(isActive ? 1.02 : 1.0, anchor: line.oppositeAligned ? .trailing : .leading)
        .offset(y: isActive ? -1.5 : 0)
        .blur(radius: computedBlur)
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: isActive)
    }

    /// Renders syllable-by-syllable karaoke highlight respecting `isPartOfWord`.
    private var syllableKaraokeText: Text {
        line.syllables.enumerated().reduce(Text("")) { partial, element in
            let (idx, syl) = element
            let prefix = (idx == 0 || syl.isPartOfWord) ? "" : " "
            let isSung = currentTime >= syl.startTime
            let color: Color = isSung ? .white : .white.opacity(0.46)
            return partial + Text(prefix + syl.text).foregroundColor(color)
        }
    }
}

/// Exact 3-dot Beautiful Lyrics `.Interlude` pulsing indicator.
private struct InterludeDotsView: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 9) {
            ForEach(0..<3, id: \.self) { i in
                let threshold = Double(i) / 3.0
                let fill = min(1.0, max(0.28, (progress - threshold) * 3.0))
                Circle()
                    .fill(Color.white.opacity(0.85 * fill))
                    .frame(width: 10, height: 10)
                    .scaleEffect(0.85 + fill * 0.28)
                    .shadow(color: .white.opacity(fill * 0.55), radius: 6)
            }
        }
    }
}
