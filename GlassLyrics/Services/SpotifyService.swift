import Foundation

enum SpotifyError: LocalizedError {
    case notAuthenticated
    case requestFailed(Int)
    case premiumRequired

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Connect Spotify in Settings to sync live playback."
        case .requestFailed(let code):
            return "Spotify API returned status \(code)."
        case .premiumRequired:
            return "Playback controls require Spotify Premium."
        }
    }
}

struct SpotifyPlaybackSnapshot {
    let track: Track
    let progress: TimeInterval
    let isPlaying: Bool
    let timestamp: Date
}

final class SpotifyService {
    private let authManager: SpotifyAuthManager
    private let session: URLSession

    init(authManager: SpotifyAuthManager, session: URLSession = .shared) {
        self.authManager = authManager
        self.session = session
    }

    func fetchCurrentlyPlaying() async throws -> SpotifyPlaybackSnapshot? {
        let token = try await authManager.validAccessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }

        if http.statusCode == 204 {
            return nil
        }
        if http.statusCode == 401 {
            throw SpotifyError.notAuthenticated
        }
        guard (200...299).contains(http.statusCode) else {
            throw SpotifyError.requestFailed(http.statusCode)
        }

        let payload = try JSONDecoder().decode(SpotifyCurrentlyPlayingResponse.self, from: data)
        guard let item = payload.item else { return nil }

        let artwork = item.album.images.first.flatMap { URL(string: $0.url) }
        let artists = item.artists.map(\.name).joined(separator: ", ")

        let track = Track(
            id: item.id,
            title: item.name,
            artist: artists,
            album: item.album.name,
            duration: Double(item.durationMs) / 1000.0,
            artworkURL: artwork,
            source: .spotify
        )

        return SpotifyPlaybackSnapshot(
            track: track,
            progress: Double(payload.progressMs ?? 0) / 1000.0,
            isPlaying: payload.isPlaying,
            timestamp: Date()
        )
    }

    func togglePlayPause(currentlyPlaying: Bool) async throws {
        let endpoint = currentlyPlaying ? "pause" : "play"
        try await sendPlayerCommand(path: endpoint, method: "PUT")
    }

    func nextTrack() async throws {
        try await sendPlayerCommand(path: "next", method: "POST")
    }

    func previousTrack() async throws {
        try await sendPlayerCommand(path: "previous", method: "POST")
    }

    func seek(to seconds: TimeInterval) async throws {
        let ms = max(0, Int(seconds * 1000))
        try await sendPlayerCommand(path: "seek?position_ms=\(ms)", method: "PUT")
    }

    private func sendPlayerCommand(path: String, method: String) async throws {
        let token = try await authManager.validAccessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/\(path)")!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 403 {
            throw SpotifyError.premiumRequired
        }
        guard (200...299).contains(http.statusCode) else {
            throw SpotifyError.requestFailed(http.statusCode)
        }
    }
}

private struct SpotifyCurrentlyPlayingResponse: Codable {
    let isPlaying: Bool
    let progressMs: Int?
    let item: SpotifyTrackItem?

    enum CodingKeys: String, CodingKey {
        case isPlaying = "is_playing"
        case progressMs = "progress_ms"
        case item
    }
}

private struct SpotifyTrackItem: Codable {
    let id: String
    let name: String
    let durationMs: Int
    let artists: [SpotifyArtist]
    let album: SpotifyAlbum

    enum CodingKeys: String, CodingKey {
        case id, name, artists, album
        case durationMs = "duration_ms"
    }
}

private struct SpotifyArtist: Codable {
    let name: String
}

private struct SpotifyAlbum: Codable {
    let name: String
    let images: [SpotifyImage]
}

private struct SpotifyImage: Codable {
    let url: String
}
