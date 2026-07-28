import Foundation

/// The subset of `yt-dlp -J` we actually care about.
struct VideoMetadata: Decodable {
    struct SubtitleTrack: Decodable {
        let ext: String?
        let name: String?
    }

    struct Chapter: Decodable {
        let title: String?
        let startTime: Double?
        let endTime: Double?

        enum CodingKeys: String, CodingKey {
            case title
            case startTime = "start_time"
            case endTime = "end_time"
        }
    }

    let id: String
    let title: String?
    let description: String?
    let duration: Double?
    let uploadDate: String?
    let uploader: String?
    let channel: String?
    let channelURL: String?
    let uploaderURL: String?
    let webpageURL: String?
    let thumbnail: String?
    let language: String?
    let viewCount: Int?
    let tags: [String]?
    let chapters: [Chapter]?
    let subtitles: [String: [SubtitleTrack]]?
    let automaticCaptions: [String: [SubtitleTrack]]?

    enum CodingKeys: String, CodingKey {
        case id, title, description, duration, uploader, channel, thumbnail, language, tags, chapters, subtitles
        case uploadDate = "upload_date"
        case channelURL = "channel_url"
        case uploaderURL = "uploader_url"
        case webpageURL = "webpage_url"
        case viewCount = "view_count"
        case automaticCaptions = "automatic_captions"
    }

    var displayTitle: String {
        let value = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? id : value
    }

    var channelName: String? {
        let value = (channel ?? uploader)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty ?? true) ? nil : value
    }

    var channelLink: String? {
        channelURL ?? uploaderURL
    }

    var sourceURL: String {
        webpageURL ?? "https://www.youtube.com/watch?v=\(id)"
    }

    /// `20240131` -> `2024-01-31`
    var formattedUploadDate: String? {
        guard let uploadDate, uploadDate.count == 8 else { return uploadDate }
        let year = uploadDate.prefix(4)
        let month = uploadDate.dropFirst(4).prefix(2)
        let day = uploadDate.dropFirst(6).prefix(2)
        return "\(year)-\(month)-\(day)"
    }

    var formattedDuration: String? {
        guard let duration, duration > 0 else { return nil }
        return TimeFormat.clock(duration)
    }

    /// Subtitle languages that were uploaded by the creator (highest quality).
    var manualLanguages: [String] {
        (subtitles ?? [:]).keys.filter { $0 != "live_chat" }.sorted()
    }

    /// Languages YouTube generated automatically.
    var automaticLanguages: [String] {
        (automaticCaptions ?? [:]).keys.sorted()
    }
}

enum TimeFormat {
    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
