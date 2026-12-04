import Combine
import SwiftUI
import UIKit

@MainActor
final class PlayerViewModel: ObservableObject {
    // Services
    var authManager = SpotifyAuthManager()
    private lazy var spotifyService = SpotifyService(authManager: authManager)
    private let lyricsService = LyricsService()

    // Playback state
    @Published var currentTrack: Track?
    @Published var artworkImage: UIImage?
    @Published var blurredArtworkImage: UIImage?
    @Published var palette: ArtworkPalette = .defaultPalette
    @Published var lyrics: LyricsDocument = LyricsDocument(lines: [], syncType: .staticText, isInstrumental: false, plainLyrics: nil)
    @Published var currentTime: TimeInterval = 0
    @Published var isPlaying: Bool = false
    @Published var isLoadingLyrics: Bool = false
    @Published var statusMessage: String?

    // UI & Visual preferences
    @Published var isCinemaMode: Bool = false
    @Published var showPlaybackControls: Bool = false
    @Published var lyricFontScale: Double = 1.0 {
        didSet { UserDefaults.standard.set(lyricFontScale, forKey: "pref_font_scale") }
    }
    @Published var blurIntensity: Double = 0.4 {
        didSet { UserDefaults.standard.set(blurIntensity, forKey: "pref_blur_intensity") }
    }
    @Published var glowEnabled: Bool = true {
        didSet { UserDefaults.standard.set(glowEnabled, forKey: "pref_glow_enabled") }
    }
    @Published var keepScreenAwake: Bool = true {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: "pref_keep_awake")
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
    }

    // Internal timers
    private var pollTimer: Timer?
    private var interpolationTimer: Timer?
    private var lastSyncDate: Date = Date()
    private var lastSyncedProgress: TimeInterval = 0
    private var cancellables = Set<AnyCancellable>()

    init() {
        loadPreferences()
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwake

        authManager.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        authManager.$isAuthenticated
            .receive(on: RunLoop.main)
            .sink { [weak self] authenticated in
                guard let self else { return }
                if authenticated {
                    self.startSpotifyPolling()
                } else {
                    self.stopSpotifyPolling()
                }
            }
            .store(in: &cancellables)

        startInterpolationTimer()

        if !authManager.isAuthenticated {
            loadDemoTrack()
        }
    }

    deinit {
        pollTimer?.invalidate()
        interpolationTimer?.invalidate()
    }

    var activeLineIndex: Int? {
        guard lyrics.isSynced, !lyrics.lines.isEmpty else { return nil }
        let t = currentTime + 0.12
        for i in stride(from: lyrics.lines.count - 1, through: 0, by: -1) {
            if t >= lyrics.lines[i].startTime {
                return i
            }
        }
        return nil
    }

    func handleIncomingURL(_ url: URL) {
        if url.scheme == "glasslyrics" {
            Task {
                await authManager.handleCallback(url: url)
            }
        }
    }

    // MARK: - Playback Controls

    func togglePlayPause() {
        if currentTrack?.source == .spotify && authManager.isAuthenticated {
            let wasPlaying = isPlaying
            isPlaying.toggle()
            lastSyncedProgress = currentTime
            lastSyncDate = Date()
            Task {
                do {
                    try await spotifyService.togglePlayPause(currentlyPlaying: wasPlaying)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    await pollSpotifyOnce()
                } catch {
                    statusMessage = error.localizedDescription
                    isPlaying = wasPlaying
                }
            }
        } else {
            isPlaying.toggle()
            lastSyncedProgress = currentTime
            lastSyncDate = Date()
        }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, currentTrack?.duration ?? time))
        currentTime = clamped
        lastSyncedProgress = clamped
        lastSyncDate = Date()

        if currentTrack?.source == .spotify && authManager.isAuthenticated {
            Task {
                do {
                    try await spotifyService.seek(to: clamped)
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    func nextTrack() {
        guard currentTrack?.source == .spotify && authManager.isAuthenticated else { return }
        Task {
            do {
                try await spotifyService.nextTrack()
                try? await Task.sleep(nanoseconds: 500_000_000)
                await pollSpotifyOnce()
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    func previousTrack() {
        guard currentTrack?.source == .spotify && authManager.isAuthenticated else { return }
        Task {
            do {
                try await spotifyService.previousTrack()
                try? await Task.sleep(nanoseconds: 500_000_000)
                await pollSpotifyOnce()
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Search / Standalone Mode

    func searchSongs(query: String) async -> [LRCLibTrack] {
        await lyricsService.searchSongs(query: query)
    }

    func loadSearchedSong(_ item: LRCLibTrack) {
        stopSpotifyPolling()
        let duration = item.duration ?? 210
        let track = Track(
            id: "lrclib-\(item.id)",
            title: item.trackName,
            artist: item.artistName,
            album: item.albumName ?? "Single",
            duration: duration,
            artworkURL: nil,
            source: .standalone
        )

        currentTrack = track
        currentTime = 0
        lastSyncedProgress = 0
        lastSyncDate = Date()
        isPlaying = true
        statusMessage = nil

        lyrics = LyricsParser.parse(
            syncedLyrics: item.syncedLyrics,
            plainLyrics: item.plainLyrics,
            trackDuration: duration,
            instrumental: item.instrumental ?? false
        )

        Task {
            if let artURL = await lyricsService.fetchArtworkURL(title: item.trackName, artist: item.artistName) {
                let updated = Track(
                    id: track.id,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration,
                    artworkURL: artURL,
                    source: .standalone
                )
                if currentTrack?.id == track.id {
                    currentTrack = updated
                    await loadArtwork(from: artURL)
                }
            } else {
                artworkImage = nil
                blurredArtworkImage = nil
                withAnimation(.easeInOut(duration: 0.8)) {
                    palette = .defaultPalette
                }
            }
        }
    }

    func resumeSpotifySync() {
        guard authManager.isAuthenticated else { return }
        statusMessage = nil
        startSpotifyPolling()
    }

    // MARK: - Spotify Polling

    func startSpotifyPolling() {
        stopSpotifyPolling()
        Task { await pollSpotifyOnce() }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.pollSpotifyOnce()
            }
        }
    }

    func stopSpotifyPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollSpotifyOnce() async {
        guard authManager.isAuthenticated else { return }
        do {
            guard let snapshot = try await spotifyService.fetchCurrentlyPlaying() else {
                if currentTrack?.source == .spotify {
                    isPlaying = false
                }
                return
            }

            let trackChanged = currentTrack?.id != snapshot.track.id
            currentTrack = snapshot.track
            isPlaying = snapshot.isPlaying
            lastSyncedProgress = snapshot.progress
            lastSyncDate = snapshot.timestamp
            statusMessage = nil

            if trackChanged || abs(currentTime - snapshot.progress) > 0.65 {
                currentTime = snapshot.progress
            }

            if trackChanged {
                Task { await fetchLyricsForCurrentTrack(snapshot.track) }
                if let artURL = snapshot.track.artworkURL {
                    Task { await loadArtwork(from: artURL) }
                }
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func fetchLyricsForCurrentTrack(_ track: Track) async {
        isLoadingLyrics = true
        let token = try? await authManager.validAccessToken()
        let fetched = await lyricsService.fetchLyrics(for: track, spotifyAccessToken: token)
        if currentTrack?.id == track.id {
            lyrics = fetched
            isLoadingLyrics = false
        }
    }

    private func loadArtwork(from url: URL) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let image = UIImage(data: data) {
                artworkImage = image
                let extracted = ColorExtractor.extractPalette(from: image)
                let blurred = await Task.detached(priority: .userInitiated) {
                    BlurredArtworkBuilder.makeBlurredCircleArt(from: image)
                }.value

                withAnimation(.easeInOut(duration: 0.9)) {
                    palette = extracted
                    blurredArtworkImage = blurred
                }
            }
        } catch {
            // Keep existing artwork/palette gracefully
        }
    }

    // MARK: - Local Time Interpolation

    private func startInterpolationTimer() {
        interpolationTimer?.invalidate()
        interpolationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, let track = self.currentTrack else { return }
                let elapsed = Date().timeIntervalSince(self.lastSyncDate)
                let projected = self.lastSyncedProgress + elapsed
                if projected <= track.duration {
                    self.currentTime = projected
                } else {
                    self.currentTime = track.duration
                    if track.source == .standalone {
                        self.isPlaying = false
                    }
                }
            }
        }
    }

    // MARK: - Demo Preview Track

    func loadDemoTrack() {
        let demoLRC = """
        [00:00.50]<00:00.50>Welcome <00:01.00>to <00:01.25>GlassLyrics
        [00:03.00]<00:03.00>Beautiful <00:03.65>Lyrics <00:04.25>redesigned <00:05.00>for <00:05.35>iPhone
        [00:07.20]<00:07.20>Connect <00:07.85>Spotify <00:08.55>in <00:08.90>Settings
        [00:10.50]<00:10.50>Or <00:10.85>tap <00:11.20>Search <00:11.80>to <00:12.10>play <00:12.55>any <00:12.95>song
        [00:14.80]<00:14.80>Tap <00:15.20>the <00:15.50>cover <00:15.95>art <00:16.35>to <00:16.65>play <00:17.10>or <00:17.40>pause
        [00:19.20]<00:19.20>Double <00:19.70>tap <00:20.15>lyrics <00:20.75>for <00:21.10>Cinema <00:21.75>Mode
        """
        currentTrack = Track(
            id: "demo-glasslyrics",
            title: "GlassLyrics",
            artist: "Connect Spotify or Search Any Song",
            album: "Beautiful Lyrics for iPhone",
            duration: 26,
            artworkURL: nil,
            source: .standalone
        )
        lyrics = LyricsParser.parse(syncedLyrics: demoLRC, plainLyrics: nil, trackDuration: 26)
        currentTime = 0
        lastSyncedProgress = 0
        lastSyncDate = Date()
        isPlaying = true
    }

    private func loadPreferences() {
        let savedScale = UserDefaults.standard.double(forKey: "pref_font_scale")
        if savedScale > 0 { lyricFontScale = savedScale }

        if let savedBlur = UserDefaults.standard.object(forKey: "pref_blur_intensity") as? Double {
            blurIntensity = savedBlur
        }
        if UserDefaults.standard.object(forKey: "pref_glow_enabled") != nil {
            glowEnabled = UserDefaults.standard.bool(forKey: "pref_glow_enabled")
        }
        if UserDefaults.standard.object(forKey: "pref_keep_awake") != nil {
            keepScreenAwake = UserDefaults.standard.bool(forKey: "pref_keep_awake")
        }
    }
}
