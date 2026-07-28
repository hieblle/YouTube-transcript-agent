import Foundation

struct TranscriptJob: Identifiable {
    enum Stage: Equatable {
        case queued
        case metadata
        case downloading
        case summarizing
        case writing
        case finished
        case failed

        var label: String {
            switch self {
            case .queued: return "Wartet"
            case .metadata: return "Video-Infos"
            case .downloading: return "Transkript"
            case .summarizing: return "Zusammenfassung"
            case .writing: return "Speichern"
            case .finished: return "Fertig"
            case .failed: return "Fehler"
            }
        }

        var isActive: Bool {
            switch self {
            case .finished, .failed: return false
            default: return true
            }
        }
    }

    let id = UUID()
    let url: String
    let createdAt: Date
    var title: String
    var stage: Stage = .queued
    var detail: String = ""
    var outputURL: URL?
    var errorMessage: String?
    var summarize: Bool

    init(url: String, summarize: Bool, createdAt: Date = Date()) {
        self.url = url
        self.summarize = summarize
        self.createdAt = createdAt
        self.title = YouTubeURL.videoID(from: url).map { "Video \($0)" } ?? url
    }
}

/// Small helpers for recognising YouTube links.
enum YouTubeURL {
    static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http") {
            // Bare video ids are handy when copying from the YouTube app.
            if text.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
                return "https://www.youtube.com/watch?v=\(text)"
            }
            text = "https://" + text
        }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url.absoluteString
    }

    /// Splits a pasted blob into the individual links it contains.
    static func extractAll(from raw: String) -> [String] {
        raw
            .components(separatedBy: CharacterSet(charactersIn: " \n\t\r"))
            .compactMap { normalize($0) }
    }

    static func isYouTube(_ raw: String) -> Bool {
        guard let host = URL(string: raw)?.host?.lowercased() else { return false }
        return host.contains("youtube.com") || host.contains("youtu.be")
    }

    static func videoID(from raw: String) -> String? {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return nil }
        if host.contains("youtu.be") {
            let id = url.lastPathComponent
            return id.isEmpty ? nil : id
        }
        if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "v" })?.value {
            return value
        }
        let components = url.pathComponents
        if let index = components.firstIndex(where: { $0 == "shorts" || $0 == "live" || $0 == "embed" }),
           components.indices.contains(index + 1) {
            return components[index + 1]
        }
        return nil
    }
}
