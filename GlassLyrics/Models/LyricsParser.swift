import Foundation

enum LyricsParser {
    private static let lineTagRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
    )
    private static let wordTagRegex = try! NSRegularExpression(
        pattern: #"<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>\s*([^<]+)"#
    )

    static func parse(
        syncedLyrics: String?,
        plainLyrics: String?,
        trackDuration: TimeInterval,
        instrumental: Bool = false
    ) -> LyricsDocument {
        if instrumental {
            return LyricsDocument(lines: [], isSynced: false, isInstrumental: true, plainLyrics: nil)
        }

        if let synced = syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsedLines = parseLRC(synced, trackDuration: trackDuration)
            if !parsedLines.isEmpty {
                return LyricsDocument(
                    lines: parsedLines,
                    isSynced: true,
                    isInstrumental: false,
                    plainLyrics: plainLyrics
                )
            }
        }

        if let plain = plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let rawLines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            let step = max(2.5, trackDuration / Double(max(rawLines.count, 1)))
            let lines = rawLines.enumerated().map { index, text in
                let start = Double(index) * step
                return LyricLine(
                    startTime: start,
                    endTime: start + step,
                    text: text,
                    words: [],
                    isInstrumental: false
                )
            }

            return LyricsDocument(lines: lines, isSynced: false, isInstrumental: false, plainLyrics: plain)
        }

        return LyricsDocument(lines: [], isSynced: false, isInstrumental: false, plainLyrics: nil)
    }

    private static func parseLRC(_ lrc: String, trackDuration: TimeInterval) -> [LyricLine] {
        struct RawEntry {
            let time: TimeInterval
            let content: String
        }

        var entries: [RawEntry] = []
        let rawLines = lrc.components(separatedBy: .newlines)

        for rawLine in rawLines {
            let nsLine = rawLine as NSString
            let matches = lineTagRegex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.location + matches.last!.range.length
            let content = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)

            for match in matches {
                if let time = extractTime(from: nsLine, match: match) {
                    entries.append(RawEntry(time: time, content: content))
                }
            }
        }

        entries.sort { $0.time < $1.time }

        // Build lines with endTime & optional word-by-word timing
        var result: [LyricLine] = []

        // Add intro instrumental indicator if first lyric starts late (> 5 seconds)
        if let first = entries.first, first.time >= 5.0 {
            result.append(
                LyricLine(
                    startTime: 0,
                    endTime: first.time,
                    text: "",
                    words: [],
                    isInstrumental: true
                )
            )
        }

        for i in 0..<entries.count {
            let entry = entries[i]
            let nextTime: TimeInterval = (i + 1 < entries.count)
                ? entries[i + 1].time
                : max(trackDuration, entry.time + 5.0)

            let words = parseWordTimings(entry.content, lineEndTime: nextTime)
            let cleanText: String
            if !words.isEmpty {
                cleanText = words.map(\.text).joined(separator: " ")
            } else {
                cleanText = stripInlineTags(entry.content)
            }

            if cleanText.isEmpty {
                // Explicit blank timestamp in LRC indicates a pause/interlude
                if nextTime - entry.time >= 4.0 {
                    result.append(
                        LyricLine(
                            startTime: entry.time,
                            endTime: nextTime,
                            text: "",
                            words: [],
                            isInstrumental: true
                        )
                    )
                }
                continue
            }

            // Cap line duration at 12s if there's a long instrumental break before the next line
            let gap = nextTime - entry.time
            if gap > 12.0 {
                let vocalEnd = entry.time + 6.0
                result.append(
                    LyricLine(
                        startTime: entry.time,
                        endTime: vocalEnd,
                        text: cleanText,
                        words: words,
                        isInstrumental: false
                    )
                )
                result.append(
                    LyricLine(
                        startTime: vocalEnd,
                        endTime: nextTime,
                        text: "",
                        words: [],
                        isInstrumental: true
                    )
                )
            } else {
                result.append(
                    LyricLine(
                        startTime: entry.time,
                        endTime: nextTime,
                        text: cleanText,
                        words: words,
                        isInstrumental: false
                    )
                )
            }
        }

        return result
    }

    private static func parseWordTimings(_ content: String, lineEndTime: TimeInterval) -> [LyricWord] {
        let nsContent = content as NSString
        let matches = wordTagRegex.matches(in: content, range: NSRange(location: 0, length: nsContent.length))
        guard !matches.isEmpty else { return [] }

        var rawWords: [(TimeInterval, String)] = []
        for match in matches {
            if let time = extractTime(from: nsContent, match: match) {
                let wordText = nsContent.substring(with: match.range(at: 4))
                    .trimmingCharacters(in: .whitespaces)
                if !wordText.isEmpty {
                    rawWords.append((time, wordText))
                }
            }
        }

        return rawWords.enumerated().map { idx, item in
            let end = (idx + 1 < rawWords.count) ? rawWords[idx + 1].0 : lineEndTime
            return LyricWord(text: item.1, startTime: item.0, endTime: max(end, item.0 + 0.15))
        }
    }

    private static func stripInlineTags(_ text: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return wordTagRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "$4")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func extractTime(from nsString: NSString, match: NSTextCheckingResult) -> TimeInterval? {
        guard match.numberOfRanges >= 3 else { return nil }
        let minStr = nsString.substring(with: match.range(at: 1))
        let secStr = nsString.substring(with: match.range(at: 2))
        guard let minutes = Double(minStr), let seconds = Double(secStr) else { return nil }

        var fraction: Double = 0
        if match.numberOfRanges >= 4 && match.range(at: 3).location != NSNotFound {
            let fracStr = nsString.substring(with: match.range(at: 3))
            if let fracVal = Double(fracStr) {
                fraction = fracVal / pow(10.0, Double(fracStr.count))
            }
        }
        return minutes * 60.0 + seconds + fraction
    }
}
