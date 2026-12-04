import SwiftUI

struct MainView: View {
    @EnvironmentObject private var viewModel: PlayerViewModel
    @State private var showSearch = false
    @State private var showSettings = false

    var body: some View {
        ZStack {
            SwirlingGlassBackground(
                artwork: viewModel.artworkImage,
                palette: viewModel.palette,
                isPlaying: viewModel.isPlaying
            )

            VStack(spacing: 0) {
                if !viewModel.isCinemaMode {
                    topHeader
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let status = viewModel.statusMessage, !viewModel.isCinemaMode {
                    statusBanner(status)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                        .transition(.opacity)
                }

                LyricsView()
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            viewModel.isCinemaMode.toggle()
                        }
                    }

                if !viewModel.isCinemaMode {
                    bottomDock
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            if viewModel.isCinemaMode {
                VStack {
                    HStack {
                        Spacer()
                        GlassIconButton(systemName: "arrow.down.right.and.arrow.up.left", size: 38, iconSize: 14) {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                                viewModel.isCinemaMode = false
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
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

    private var topHeader: some View {
        HStack(spacing: 12) {
            GlassAlbumArt(
                image: viewModel.artworkImage,
                accent: viewModel.palette.accent,
                size: 48
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(viewModel.currentTrack?.title ?? "Nothing Playing")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if viewModel.currentTrack?.source == .spotify {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                            .shadow(color: .green.opacity(0.8), radius: 4)
                    }
                }

                Text(viewModel.currentTrack?.artist ?? "Search a song or connect Spotify")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                GlassIconButton(systemName: "magnifyingglass", size: 38, iconSize: 15) {
                    showSearch = true
                }

                GlassIconButton(systemName: "sparkles.tv", size: 38, iconSize: 14) {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        viewModel.isCinemaMode = true
                    }
                }

                GlassIconButton(systemName: "slider.horizontal.3", size: 38, iconSize: 15) {
                    showSettings = true
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .liquidGlass(cornerRadius: 24, tintOpacity: 0.08)
    }

    private func statusBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(viewModel.palette.accent)
            Text(message)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.statusMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .liquidGlass(cornerRadius: 16, tintOpacity: 0.1)
    }

    private var bottomDock: some View {
        VStack(spacing: 12) {
            if viewModel.authManager.isAuthenticated && viewModel.currentTrack?.source == .standalone {
                Button {
                    viewModel.resumeSpotifySync()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text("Return to Live Spotify Sync")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlass(cornerRadius: 16, tintOpacity: 0.14)
                }
                .buttonStyle(GlassPressStyle())
            }

            VStack(spacing: 12) {
                if let track = viewModel.currentTrack {
                    GlassProgressBar(
                        currentTime: viewModel.currentTime,
                        duration: max(track.duration, 1),
                        accent: viewModel.palette.accent
                    ) { newTime in
                        viewModel.seek(to: newTime)
                    }
                }

                HStack(spacing: 28) {
                    GlassIconButton(
                        systemName: "backward.fill",
                        size: 44,
                        iconSize: 16
                    ) {
                        if viewModel.currentTrack?.source == .spotify {
                            viewModel.previousTrack()
                        } else {
                            viewModel.seek(to: max(0, viewModel.currentTime - 10))
                        }
                    }

                    GlassIconButton(
                        systemName: viewModel.isPlaying ? "pause.fill" : "play.fill",
                        size: 56,
                        iconSize: 22,
                        isActive: true
                    ) {
                        viewModel.togglePlayPause()
                    }

                    GlassIconButton(
                        systemName: "forward.fill",
                        size: 44,
                        iconSize: 16
                    ) {
                        if viewModel.currentTrack?.source == .spotify {
                            viewModel.nextTrack()
                        } else {
                            viewModel.seek(to: viewModel.currentTime + 10)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .liquidGlass(cornerRadius: 28, tintOpacity: 0.08)
        }
    }
}
