import Foundation

final class LyricsService {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Fetches lyrics using Beautiful Lyrics' own API first (for Spotify tracks),
    /// then falls back to strict-verified LRCLIB lookup so it never displays the wrong song.
    func fetchLyrics(for track: Track, spotifyAccessToken: String? = nil) async -> LyricsDocument {
        // 1. Try Beautiful Lyrics API directly (exact same provider as Spicetify Beautiful Lyrics!)
        if track.source == .spotify, let token = spotifyAccessToken {
            if let beautifulDoc = await fetchFromBeautifulLyricsAPI(spotifyTrackID: track.id, accessToken: token) {
                return beautifulDoc
            }
        }

        // 2. Exact metadata match via LRCLIB /api/get
        if let exact = await fetchExactFromLRCLIB(track: track) {
            return LyricsParser.parse(
                syncedLyrics: exact.syncedLyrics,
                plainLyrics: exact.plainLyrics,
                trackDuration: exact.duration ?? track.duration,
                instrumental: exact.instrumental ?? false
            )
        }

        // 3. Strict-verified LRCLIB search (prevents showing a completely different song!)
        let primaryArtist = track.artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? track.artist
        let cleanedTitle = cleanTrackTitle(track.title)
        let results = await searchSongs(query: "\(cleanedTitle) \(primaryArtist)")

        let matchingResults = results.filter { candidate in
            isGoodMatch(candidate: candidate, expectedTitle: cleanedTitle, expectedArtist: primaryArtist)
        }

        if let best = matchingResults.first(where: { $0.syncedLyrics != nil }) ?? matchingResults.first {
            return LyricsParser.parse(
                syncedLyrics: best.syncedLyrics,
                plainLyrics: best.plainLyrics,
                trackDuration: best.duration ?? track.duration,
                instrumental: best.instrumental ?? false
            )
        }

        return LyricsDocument(lines: [], syncType: .staticText, isInstrumental: false, plainLyrics: nil)
    }

    /// Queries Beautiful Lyrics' official backend for Syllable / Line / Static lyrics.
    private func fetchFromBeautifulLyricsAPI(spotifyTrackID: String, accessToken: String) async -> LyricsDocument? {
        guard let encodedID = spotifyTrackID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://beautiful-lyrics.socalifornian.live/lyrics/\(encodedID)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 8

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return LyricsParser.parseBeautifulLyricsJSON(data)
        } catch {
            return nil
        }
    }

    /// Searches LRCLIB for songs matching a user query.
    func searchSongs(query: String) async -> [LRCLibTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.setValue("GlassLyrics/1.1 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }
            let decoded = try JSONDecoder().decode([LRCLibTrack].self, from: data)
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

    private func fetchExactFromLRCLIB(track: Track) async -> LRCLibTrack? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist.components(separatedBy: ",").first ?? track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("GlassLyrics/1.1 (iOS)", forHTTPHeaderField: "User-Agent")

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

    private func isGoodMatch(candidate: LRCLibTrack, expectedTitle: String, expectedArtist: String) -> Bool {
        let normCandTitle = normalize(cleanTrackTitle(candidate.trackName))
        let normExpTitle = normalize(expectedTitle)
        let normCandArtist = normalize(candidate.artistName)
        let normExpArtist = normalize(expectedArtist)

        let titleMatches = normCandTitle == normExpTitle
            || normCandTitle.contains(normExpTitle)
            || normExpTitle.contains(normCandTitle)

        let artistMatches = normCandArtist == normExpArtist
            || normCandArtist.contains(normExpArtist)
            || normExpArtist.contains(normCandArtist)

        return titleMatches && artistMatches
    }

    private func normalize(_ str: String) -> String {
        str.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]"#, with: "", options: .regularExpression)
    }

    private func cleanTrackTitle(_ title: String) -> String {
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
