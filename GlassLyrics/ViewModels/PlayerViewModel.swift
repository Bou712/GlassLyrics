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
    @Published var palette: ArtworkPalette = .defaultPalette
    @Published var lyrics: LyricsDocument = LyricsDocument(lines: [], isSynced: false, isInstrumental: false, plainLyrics: nil)
    @Published var currentTime: TimeInterval = 0
    @Published var isPlaying: Bool = false
    @Published var isLoadingLyrics: Bool = false
    @Published var statusMessage: String?

    // UI & Visual preferences
    @Published var isCinemaMode: Bool = false
    @Published var lyricFontScale: Double = 1.0 {
        didSet { UserDefaults.standard.set(lyricFontScale, forKey: "pref_font_scale") }
    }
    @Published var blurIntensity: Double = 1.0 {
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
        guard !lyrics.lines.isEmpty else { return nil }
        // Slight 0.15s lookahead feels snappier for singing along
        let t = currentTime + 0.15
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

            // Avoid jitter if already closely synced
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
        let fetched = await lyricsService.fetchLyrics(for: track)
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
                withAnimation(.easeInOut(duration: 1.0)) {
                    palette = extracted
                }
            }
        } catch {
            // Keep existing palette gracefully
        }
    }

    // MARK: - 60fps Local Time Interpolation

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
        [00:00.50]<00:00.50>Welcome <00:01.10>to <00:01.40>GlassLyrics
        [00:03.20]<00:03.20>Beautiful <00:03.85>synced <00:04.40>lyrics <00:05.00>in <00:05.35>liquid <00:05.85>glass
        [00:07.60]<00:07.60>Connect <00:08.20>Spotify <00:08.90>in <00:09.20>Settings
        [00:10.80]<00:10.80>Or <00:11.15>tap <00:11.55>Search <00:12.15>to <00:12.50>play <00:12.95>any <00:13.45>song <00:14.00>right <00:14.55>now
        [00:16.50]<00:16.50>Tap <00:16.95>any <00:17.35>line <00:17.85>to <00:18.20>jump <00:18.70>straight <00:19.30>there
        [00:21.20]<00:21.20>Double <00:21.75>tap <00:22.25>for <00:22.65>Cinema <00:23.30>Mode
        """
        currentTrack = Track(
            id: "demo-glasslyrics",
            title: "GlassLyrics Preview",
            artist: "Connect Spotify or Search Any Song",
            album: "Liquid Glass Experience",
            duration: 28,
            artworkURL: nil,
            source: .standalone
        )
        lyrics = LyricsParser.parse(syncedLyrics: demoLRC, plainLyrics: nil, trackDuration: 28)
        currentTime = 0
        lastSyncedProgress = 0
        lastSyncDate = Date()
        isPlaying = true
    }

    private func loadPreferences() {
        let savedScale = UserDefaults.standard.double(forKey: "pref_font_scale")
        if savedScale > 0 { lyricFontScale = savedScale }

        let savedBlur = UserDefaults.standard.object(forKey: "pref_blur_intensity") as? Double
        if let savedBlur { blurIntensity = savedBlur }

        if UserDefaults.standard.object(forKey: "pref_glow_enabled") != nil {
            glowEnabled = UserDefaults.standard.bool(forKey: "pref_glow_enabled")
        }
        if UserDefaults.standard.object(forKey: "pref_keep_awake") != nil {
            keepScreenAwake = UserDefaults.standard.bool(forKey: "pref_keep_awake")
        }
    }
}
