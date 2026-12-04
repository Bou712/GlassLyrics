import Foundation

final class LyricsService {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Fetches synced (or plain fallback) lyrics for a specific track from LRCLIB.
    func fetchLyrics(for track: Track) async -> LyricsDocument {
        // 1. Exact metadata match via /api/get
        if let exact = await fetchExact(track: track) {
            return LyricsParser.parse(
                syncedLyrics: exact.syncedLyrics,
                plainLyrics: exact.plainLyrics,
                trackDuration: exact.duration ?? track.duration,
                instrumental: exact.instrumental ?? false
            )
        }

        // 2. Fallback to /api/search with cleaned title + primary artist
        let primaryArtist = track.artist.components(separatedBy: ",").first ?? track.artist
        let cleanedTitle = cleanTrackTitle(track.title)
        let results = await searchSongs(query: "\(cleanedTitle) \(primaryArtist)")

        if let best = results.first(where: { $0.syncedLyrics != nil }) ?? results.first {
            return LyricsParser.parse(
                syncedLyrics: best.syncedLyrics,
                plainLyrics: best.plainLyrics,
                trackDuration: best.duration ?? track.duration,
                instrumental: best.instrumental ?? false
            )
        }

        return LyricsDocument(lines: [], isSynced: false, isInstrumental: false, plainLyrics: nil)
    }

    /// Searches LRCLIB for songs matching a user query.
    func searchSongs(query: String) async -> [LRCLibTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.setValue("GlassLyrics/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }
            let decoded = try JSONDecoder().decode([LRCLibTrack].self, from: data)
            // Prioritize tracks that have synced lyrics
            return decoded.sorted { lhs, rhs in
                (lhs.syncedLyrics != nil ? 1 : 0) > (rhs.syncedLyrics != nil ? 1 : 0)
            }
        } catch {
            return []
        }
    }

    /// Looks up high-res album artwork from iTunes Search API for standalone searched songs.
    func fetchArtworkURL(title: String, artist: String) async -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(title) \(artist)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = components.url else { return nil }

        do {
            let (data, _) = try await session.data(from: url)
            let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
            guard let art100 = decoded.results.first?.artworkUrl100 else { return nil }
            let highRes = art100.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            return URL(string: highRes)
        } catch {
            return nil
        }
    }

    private func fetchExact(track: Track) async -> LRCLibTrack? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist.components(separatedBy: ",").first ?? track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("GlassLyrics/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(LRCLibTrack.self, from: data)
        } catch {
            return nil
        }
    }

    private func cleanTrackTitle(_ title: String) -> String {
        // Strip common remaster/feat suffixes to improve search hit rate
        let patterns = [
            #"\s*\([^)]*remaster[^)]*\)"#,
            #"\s*-\s*.*remaster.*$"#,
            #"\s*\(feat\.[^)]*\)"#,
            #"\s*\[[^\]]*\]"#
        ]
        var result = title
        for pattern in patterns {
            result = result.replacingOccurrences(
                of: pattern,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ITunesSearchResponse: Codable {
    let results: [ITunesTrack]
}

private struct ITunesTrack: Codable {
    let artworkUrl100: String?
}
