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

struct LyricSyllable: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
    let isPartOfWord: Bool
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String
    let syllables: [LyricSyllable]
    let backgroundText: String?
    let oppositeAligned: Bool
    let isInstrumental: Bool

    var hasSyllableTiming: Bool {
        !syllables.isEmpty
    }
}

enum LyricsSyncType: Equatable {
    case syllable
    case line
    case staticText
}

struct LyricsDocument: Equatable {
    let lines: [LyricLine]
    let syncType: LyricsSyncType
    let isInstrumental: Bool
    let plainLyrics: String?

    var isSynced: Bool {
        syncType == .syllable || syncType == .line
    }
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
