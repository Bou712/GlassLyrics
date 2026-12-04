import Foundation

enum LyricsParser {
    private static let minimumInterludeDuration: TimeInterval = 2.0
    private static let endInterludeEarlyBy: TimeInterval = 0.25

    private static let lineTagRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
    )
    private static let wordTagRegex = try! NSRegularExpression(
        pattern: #"<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>\s*([^<]+)"#
    )

    // MARK: - Beautiful Lyrics API JSON Parser

    static func parseBeautifulLyricsJSON(_ data: Data) -> LyricsDocument? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = root["Type"] as? String else {
            return nil
        }

        switch type {
        case "Static":
            guard let rawLines = root["Lines"] as? [[String: Any]] else { return nil }
            let lines = rawLines.compactMap { item -> LyricLine? in
                guard let text = item["Text"] as? String, !text.isEmpty else { return nil }
                return LyricLine(
                    startTime: 0,
                    endTime: 0,
                    text: text,
                    syllables: [],
                    backgroundText: nil,
                    oppositeAligned: false,
                    isInstrumental: false
                )
            }
            guard !lines.isEmpty else { return nil }
            return LyricsDocument(
                lines: lines,
                syncType: .staticText,
                isInstrumental: false,
                plainLyrics: lines.map(\.text).joined(separator: "\n")
            )

        case "Line":
            guard let content = root["Content"] as? [[String: Any]] else { return nil }
            var vocals: [LyricLine] = []
            for item in content {
                let itemType = item["Type"] as? String ?? ""
                if itemType == "Vocal",
                   let text = item["Text"] as? String,
                   let start = item["StartTime"] as? Double,
                   let end = item["EndTime"] as? Double {
                    let opposite = (item["OppositeAligned"] as? Bool) ?? false
                    vocals.append(
                        LyricLine(
                            startTime: start,
                            endTime: end,
                            text: text,
                            syllables: [],
                            backgroundText: nil,
                            oppositeAligned: opposite,
                            isInstrumental: false
                        )
                    )
                }
            }
            guard !vocals.isEmpty else { return nil }
            let withInterludes = insertInterludes(into: vocals)
            return LyricsDocument(lines: withInterludes, syncType: .line, isInstrumental: false, plainLyrics: nil)

        case "Syllable":
            guard let content = root["Content"] as? [[String: Any]] else { return nil }
            var vocals: [LyricLine] = []
            for item in content {
                let itemType = item["Type"] as? String ?? ""
                if itemType == "Vocal",
                   let lead = item["Lead"] as? [String: Any],
                   let rawSyllables = lead["Syllables"] as? [[String: Any]],
                   let leadStart = lead["StartTime"] as? Double,
                   let leadEnd = lead["EndTime"] as? Double {
                    let opposite = (item["OppositeAligned"] as? Bool) ?? false
                    let syllables: [LyricSyllable] = rawSyllables.compactMap { s in
                        guard let text = s["Text"] as? String,
                              let start = s["StartTime"] as? Double,
                              let end = s["EndTime"] as? Double else { return nil }
                        let partOfWord = (s["IsPartOfWord"] as? Bool) ?? false
                        return LyricSyllable(
                            text: text,
                            startTime: start,
                            endTime: end,
                            isPartOfWord: partOfWord
                        )
                    }
                    guard !syllables.isEmpty else { continue }

                    var fullText = syllables[0].text
                    for i in 1..<syllables.count {
                        fullText += (syllables[i].isPartOfWord ? "" : " ") + syllables[i].text
                    }

                    // Extract optional background vocals text
                    var bgText: String? = nil
                    if let bgArray = item["Background"] as? [[String: Any]] {
                        let bgParts = bgArray.compactMap { bg -> String? in
                            guard let bgSyls = bg["Syllables"] as? [[String: Any]], !bgSyls.isEmpty else { return nil }
                            var combined = (bgSyls[0]["Text"] as? String) ?? ""
                            for i in 1..<bgSyls.count {
                                let part = (bgSyls[i]["IsPartOfWord"] as? Bool) ?? false
                                let txt = (bgSyls[i]["Text"] as? String) ?? ""
                                combined += (part ? "" : " ") + txt
                            }
                            return combined.isEmpty ? nil : combined
                        }
                        if !bgParts.isEmpty {
                            bgText = bgParts.joined(separator: " ")
                        }
                    }

                    vocals.append(
                        LyricLine(
                            startTime: leadStart,
                            endTime: leadEnd,
                            text: fullText,
                            syllables: syllables,
                            backgroundText: bgText,
                            oppositeAligned: opposite,
                            isInstrumental: false
                        )
                    )
                }
            }
            guard !vocals.isEmpty else { return nil }
            let withInterludes = insertInterludes(into: vocals)
            return LyricsDocument(lines: withInterludes, syncType: .syllable, isInstrumental: false, plainLyrics: nil)

        default:
            return nil
        }
    }

    // MARK: - LRC / Plain Text Parser (LRCLIB Fallback)

    static func parse(
        syncedLyrics: String?,
        plainLyrics: String?,
        trackDuration: TimeInterval,
        instrumental: Bool = false
    ) -> LyricsDocument {
        if instrumental {
            return LyricsDocument(lines: [], syncType: .staticText, isInstrumental: true, plainLyrics: nil)
        }

        if let synced = syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsedLines = parseLRC(synced, trackDuration: trackDuration)
            if !parsedLines.isEmpty {
                let hasSyllables = parsedLines.contains(where: \.hasSyllableTiming)
                return LyricsDocument(
                    lines: parsedLines,
                    syncType: hasSyllables ? .syllable : .line,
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

            let lines = rawLines.map { text in
                LyricLine(
                    startTime: 0,
                    endTime: 0,
                    text: text,
                    syllables: [],
                    backgroundText: nil,
                    oppositeAligned: false,
                    isInstrumental: false
                )
            }

            return LyricsDocument(lines: lines, syncType: .staticText, isInstrumental: false, plainLyrics: plain)
        }

        return LyricsDocument(lines: [], syncType: .staticText, isInstrumental: false, plainLyrics: nil)
    }

    private static func insertInterludes(into vocals: [LyricLine]) -> [LyricLine] {
        var result: [LyricLine] = []

        if let first = vocals.first, first.startTime >= minimumInterludeDuration {
            result.append(
                LyricLine(
                    startTime: 0,
                    endTime: max(0.5, first.startTime - endInterludeEarlyBy),
                    text: "",
                    syllables: [],
                    backgroundText: nil,
                    oppositeAligned: false,
                    isInstrumental: true
                )
            )
        }

        for i in 0..<vocals.count {
            result.append(vocals[i])
            if i + 1 < vocals.count {
                let gap = vocals[i + 1].startTime - vocals[i].endTime
                if gap >= minimumInterludeDuration {
                    result.append(
                        LyricLine(
                            startTime: vocals[i].endTime,
                            endTime: max(vocals[i].endTime + 0.5, vocals[i + 1].startTime - endInterludeEarlyBy),
                            text: "",
                            syllables: [],
                            backgroundText: nil,
                            oppositeAligned: false,
                            isInstrumental: true
                        )
                    )
                }
            }
        }

        return result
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

        var vocals: [LyricLine] = []
        for i in 0..<entries.count {
            let entry = entries[i]
            let nextTime: TimeInterval = (i + 1 < entries.count)
                ? entries[i + 1].time
                : max(trackDuration, entry.time + 5.0)

            let syllables = parseWordTimings(entry.content, lineEndTime: nextTime)
            let cleanText: String
            if !syllables.isEmpty {
                cleanText = syllables.map(\.text).joined(separator: " ")
            } else {
                cleanText = stripInlineTags(entry.content)
            }

            if cleanText.isEmpty { continue }

            let vocalEnd = min(nextTime, entry.time + 8.0)
            vocals.append(
                LyricLine(
                    startTime: entry.time,
                    endTime: vocalEnd,
                    text: cleanText,
                    syllables: syllables,
                    backgroundText: nil,
                    oppositeAligned: false,
                    isInstrumental: false
                )
            )
        }

        return insertInterludes(into: vocals)
    }

    private static func parseWordTimings(_ content: String, lineEndTime: TimeInterval) -> [LyricSyllable] {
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
            return LyricSyllable(
                text: item.1,
                startTime: item.0,
                endTime: max(end, item.0 + 0.15),
                isPartOfWord: false
            )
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
