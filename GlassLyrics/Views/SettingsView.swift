import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var viewModel: PlayerViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var copiedRedirect = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        spotifySection
                        appearanceSection
                        previewSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var spotifySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
                Text("Spotify Live Sync")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Text(viewModel.authManager.isAuthenticated ? "Connected" : "Not Connected")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(viewModel.authManager.isAuthenticated ? .green : .white.opacity(0.6))
            }

            Text("Create a free app at developer.spotify.com, add the Redirect URI below, and paste your Client ID.")
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))

            VStack(alignment: .leading, spacing: 6) {
                Text("Redirect URI")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))

                HStack {
                    Text(SpotifyAuthManager.redirectURI)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = SpotifyAuthManager.redirectURI
                        copiedRedirect = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            copiedRedirect = false
                        }
                    } label: {
                        Text(copiedRedirect ? "Copied!" : "Copy")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.28)))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Spotify Client ID")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))

                TextField("Paste your Client ID here…", text: $viewModel.authManager.clientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.28)))
            }

            if let error = viewModel.authManager.authError {
                Text(error)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.red.opacity(0.95))
            }

            if viewModel.authManager.isAuthenticated {
                Button {
                    viewModel.authManager.signOut()
                } label: {
                    Text("Disconnect Spotify")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.opacity(0.38)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.red.opacity(0.7), lineWidth: 0.9))
                }
                .buttonStyle(GlassPressStyle())
            } else {
                Button {
                    viewModel.authManager.signIn()
                } label: {
                    Text("Connect Spotify")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.green))
                }
                .buttonStyle(GlassPressStyle())
                .disabled(!viewModel.authManager.hasValidClientID)
                .opacity(viewModel.authManager.hasValidClientID ? 1 : 0.45)
            }
        }
        .padding(16)
        .liquidGlass(cornerRadius: 22, tintOpacity: 0.08)
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(viewModel.palette.accent)
                Text("Glass & Lyrics Style")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Lyric Text Size")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                    Spacer()
                    Text("\(Int(viewModel.lyricFontScale * 100))%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                Slider(value: $viewModel.lyricFontScale, in: 0.8...1.35, step: 0.05)
                    .tint(viewModel.palette.accent)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Inactive Line Blur")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                    Spacer()
                    Text(viewModel.blurIntensity == 0 ? "Off" : "\(Int(viewModel.blurIntensity * 100))%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                Slider(value: $viewModel.blurIntensity, in: 0.0...1.5, step: 0.1)
                    .tint(viewModel.palette.accent)
            }

            Toggle(isOn: $viewModel.glowEnabled) {
                Text("Active Line Glow")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
            }
            .tint(viewModel.palette.accent)

            Toggle(isOn: $viewModel.keepScreenAwake) {
                Text("Keep Screen Awake")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
            }
            .tint(viewModel.palette.accent)
        }
        .foregroundStyle(.white)
        .padding(16)
        .liquidGlass(cornerRadius: 22, tintOpacity: 0.08)
    }

    private var previewSection: some View {
        Button {
            viewModel.loadDemoTrack()
            dismiss()
        } label: {
            HStack {
                Image(systemName: "play.rectangle.fill")
                Text("Replay GlassLyrics Demo")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .liquidGlass(cornerRadius: 18, tintOpacity: 0.1)
        }
        .buttonStyle(GlassPressStyle())
    }
}
