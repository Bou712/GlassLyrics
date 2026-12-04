import SwiftUI

struct MainView: View {
    @EnvironmentObject private var viewModel: PlayerViewModel
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showPlayPauseFlash = false

    var body: some View {
        ZStack {
            // Edge-to-edge Beautiful Lyrics 4-circle rotating blurred cover art background
            SwirlingGlassBackground(
                blurredArt: viewModel.blurredArtworkImage,
                palette: viewModel.palette,
                isPlaying: viewModel.isPlaying
            )

            // Main frameless content
            VStack(spacing: 0) {
                if !viewModel.isCinemaMode {
                    framelessHeader
                        .padding(.horizontal, 22)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let status = viewModel.statusMessage, !viewModel.isCinemaMode {
                    statusBanner(status)
                        .padding(.horizontal, 22)
                        .padding(.bottom, 6)
                        .transition(.opacity)
                }

                LyricsView()
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                            viewModel.isCinemaMode.toggle()
                        }
                    }
            }

            // Minimal floating bottom-right glass pill & optional slim playback bar (exact Beautiful Lyrics aesthetic)
            VStack(spacing: 10) {
                Spacer()

                if viewModel.authManager.isAuthenticated && viewModel.currentTrack?.source == .standalone && !viewModel.isCinemaMode {
                    Button {
                        viewModel.resumeSpotifySync()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 7, height: 7)
                            Text("Return to Spotify")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.7))
                    }
                    .buttonStyle(GlassPressStyle())
                }

                if viewModel.showPlaybackControls && !viewModel.isCinemaMode {
                    slimPlaybackBar
                        .padding(.horizontal, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if !viewModel.isCinemaMode {
                    HStack {
                        Spacer()
                        floatingCornerPill
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                }
            }

            // Subtle exit Cinema Mode button in top-right
            if viewModel.isCinemaMode {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                                viewModel.isCinemaMode = false
                            }
                        } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Color.black.opacity(0.32)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showSearch) {
            SearchView()
                .environmentObject(viewModel)
                .presentationDetents([.large])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(viewModel)
                .presentationDetents([.large])
                .presentationBackground(.ultraThinMaterial)
        }
    }

    // MARK: - Frameless Beautiful Lyrics Header (No bulky box!)

    private var framelessHeader: some View {
        HStack(spacing: 14) {
            // Tapping cover art toggles play/pause (just like Beautiful Lyrics cover hover controls)
            Button {
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
                viewModel.togglePlayPause()
                withAnimation(.easeOut(duration: 0.15)) {
                    showPlayPauseFlash = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    withAnimation(.easeIn(duration: 0.25)) {
                        showPlayPauseFlash = false
                    }
                }
            } label: {
                ZStack {
                    GlassAlbumArt(
                        image: viewModel.artworkImage,
                        accent: viewModel.palette.accent,
                        size: 58
                    )

                    if showPlayPauseFlash || !viewModel.isPlaying {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.38))
                            .frame(width: 58, height: 58)
                            .overlay {
                                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .transition(.opacity)
                    }
                }
            }
            .buttonStyle(GlassPressStyle())

            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.currentTrack?.title ?? "Nothing Playing")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.22), radius: 4, y: 1)

                Text(viewModel.currentTrack?.artist ?? "Connect Spotify or Search")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Minimal Floating Bottom-Right Pill (Exact Screenshot 1 style)

    private var floatingCornerPill: some View {
        HStack(spacing: 4) {
            pillButton(
                systemName: viewModel.showPlaybackControls ? "chevron.down" : "playpause.fill",
                isSelected: viewModel.showPlaybackControls
            ) {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    viewModel.showPlaybackControls.toggle()
                }
            }

            pillButton(systemName: "magnifyingglass", isSelected: false) {
                showSearch = true
            }

            pillButton(systemName: "slider.horizontal.3", isSelected: false) {
                showSettings = true
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                }
                .overlay {
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
        }
    }

    private func pillButton(systemName: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? .white : .white.opacity(0.82))
                .frame(width: 34, height: 32)
                .background {
                    if isSelected {
                        Circle().fill(Color.white.opacity(0.22))
                    }
                }
        }
        .buttonStyle(GlassPressStyle())
    }

    // MARK: - Expandable Slim Floating Playback Bar

    private var slimPlaybackBar: some View {
        VStack(spacing: 10) {
            if let track = viewModel.currentTrack {
                GlassProgressBar(
                    currentTime: viewModel.currentTime,
                    duration: max(track.duration, 1),
                    accent: .white
                ) { newTime in
                    viewModel.seek(to: newTime)
                }
            }

            HStack(spacing: 32) {
                Button {
                    if viewModel.currentTrack?.source == .spotify {
                        viewModel.previousTrack()
                    } else {
                        viewModel.seek(to: max(0, viewModel.currentTime - 10))
                    }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(GlassPressStyle())

                Button {
                    viewModel.togglePlayPause()
                } label: {
                    Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.18)))
                }
                .buttonStyle(GlassPressStyle())

                Button {
                    if viewModel.currentTrack?.source == .spotify {
                        viewModel.nextTrack()
                    } else {
                        viewModel.seek(to: viewModel.currentTime + 10)
                    }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(GlassPressStyle())
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .liquidGlass(cornerRadius: 24, tintOpacity: 0.06)
    }

    private func statusBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.85))
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.statusMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.32)))
    }
}
