import Foundation

struct Track: Identifiable, Equatable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let artworkURL: URL?
    let source: TrackSource

    enum TrackSource: Equatable {
        case spotify
        case standalone
    }
}

struct LyricWord: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String
    let words: [LyricWord]
    let isInstrumental: Bool

    var hasWordTiming: Bool {
        !words.isEmpty
    }
}

struct LyricsDocument: Equatable {
    let lines: [LyricLine]
    let isSynced: Bool
    let isInstrumental: Bool
    let plainLyrics: String?
}

struct LRCLibTrack: Codable, Identifiable {
    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?
}
