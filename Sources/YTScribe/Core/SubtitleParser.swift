import Foundation

/// One caption cue reduced to "text starting at second X".
struct TranscriptSegment {
    let start: Double
    let text: String
}

/// A block of consecutive segments, used to render readable paragraphs.
struct TranscriptParagraph {
    let start: Double
    let text: String
}

/// Converts the subtitle files yt-dlp produces (vtt / srt / json3) into clean text.
enum SubtitleParser {
    static func parse(fileAt url: URL) throws -> [TranscriptSegment] {
        let raw = try String(contentsOf: url, encoding: .utf8)
        switch url.pathExtension.lowercased() {
        case "json3", "json":
            return parseJSON3(raw)
        case "srt":
            return parseCueBased(raw, decimalSeparator: ",")
        default:
            return parseCueBased(raw, decimalSeparator: ".")
        }
    }

    // MARK: - WebVTT / SRT

    private static func parseCueBased(_ raw: String, decimalSeparator: Character) -> [TranscriptSegment] {
        var segments: [TranscriptSegment] = []
        var currentStart: Double?
        var currentLines: [String] = []
        // YouTube's auto captions repeat the previous line in every cue to fake
        // a rolling caption. We keep a short window of recent lines to drop those.
        var recentLines: [String] = []

        func flush() {
            defer {
                currentStart = nil
                currentLines = []
            }
            guard let start = currentStart else { return }
            var kept: [String] = []
            for line in currentLines {
                let cleaned = clean(line)
                guard !cleaned.isEmpty else { continue }
                guard !recentLines.contains(cleaned) else { continue }
                kept.append(cleaned)
                recentLines.append(cleaned)
                if recentLines.count > 6 { recentLines.removeFirst() }
            }
            guard !kept.isEmpty else { return }
            segments.append(TranscriptSegment(start: start, text: kept.joined(separator: " ")))
        }

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.contains("-->") {
                flush()
                currentStart = parseTimestamp(
                    String(line.components(separatedBy: "-->").first ?? ""),
                    decimalSeparator: decimalSeparator
                )
                continue
            }

            if line.isEmpty {
                flush()
                continue
            }

            // Everything before a cue timing line is header noise: the WEBVTT
            // signature, NOTE and STYLE blocks or the numeric SRT index.
            guard currentStart != nil else { continue }

            currentLines.append(line)
        }
        flush()

        return segments
    }

    private static func parseTimestamp(_ value: String, decimalSeparator: Character) -> Double? {
        let normalized = value
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: String(decimalSeparator), with: ".")
        let parts = normalized.components(separatedBy: ":")
        guard !parts.isEmpty else { return nil }
        var seconds = 0.0
        for part in parts {
            guard let value = Double(part) else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }

    // MARK: - json3

    private static func parseJSON3(_ raw: String) -> [TranscriptSegment] {
        guard let data = raw.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let events = root["events"] as? [[String: Any]] else { return [] }

        var segments: [TranscriptSegment] = []
        for event in events {
            guard let segs = event["segs"] as? [[String: Any]] else { continue }
            let startMs = (event["tStartMs"] as? Double) ?? 0
            let text = segs.compactMap { $0["utf8"] as? String }.joined()
            let cleaned = clean(text)
            guard !cleaned.isEmpty else { continue }
            segments.append(TranscriptSegment(start: startMs / 1000, text: cleaned))
        }
        return segments
    }

    // MARK: - Cleanup

    private static func clean(_ line: String) -> String {
        var text = line
        // Inline karaoke timing tags: <00:00:01.234><c>word</c>
        text = text.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: .regularExpression
        )
        // Positioning payloads that sometimes leak into the text line.
        text = text.replacingOccurrences(
            of: "align:[a-z]+ position:[0-9]+%",
            with: "",
            options: .regularExpression
        )
        let entities = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&#160;": " "
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Presentation helpers

    /// Groups segments into readable paragraphs of roughly `targetLength`
    /// characters, breaking early on long pauses between cues.
    static func paragraphs(from segments: [TranscriptSegment], targetLength: Int = 700) -> [TranscriptParagraph] {
        var result: [TranscriptParagraph] = []
        var buffer: [String] = []
        var start: Double = 0
        var previousStart: Double?

        func flush() {
            guard !buffer.isEmpty else { return }
            result.append(TranscriptParagraph(start: start, text: buffer.joined(separator: " ")))
            buffer = []
        }

        for segment in segments {
            if buffer.isEmpty {
                start = segment.start
            } else if let previousStart, segment.start - previousStart > 12 {
                flush()
                start = segment.start
            }
            buffer.append(segment.text)
            previousStart = segment.start

            let length = buffer.reduce(0) { $0 + $1.count + 1 }
            if length >= targetLength, segment.text.hasSuffixSentenceEnd || length >= targetLength + 400 {
                flush()
            }
        }
        flush()
        return result
    }

    static func plainText(from segments: [TranscriptSegment]) -> String {
        paragraphs(from: segments, targetLength: 900)
            .map(\.text)
            .joined(separator: "\n\n")
    }
}

private extension String {
    var hasSuffixSentenceEnd: Bool {
        guard let last = trimmingCharacters(in: .whitespaces).last else { return false }
        return ".!?…".contains(last)
    }
}
