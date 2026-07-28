import Foundation

/// Renders the final Obsidian friendly markdown note.
struct MarkdownBuilder {
    struct Options {
        var includeFrontmatter: Bool
        var includeThumbnail: Bool
        var includeChapters: Bool
        var includeDescription: Bool
        var includeTimestamps: Bool
        var extraTags: [String]
    }

    let result: TranscriptResult
    let summary: String?
    let options: Options
    let createdAt: Date

    func build() -> String {
        var parts: [String] = []
        if options.includeFrontmatter { parts.append(frontmatter()) }
        parts.append(header())
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("## Zusammenfassung\n\n" + normalizeHeadings(summary))
        }
        if options.includeChapters, let chapters = chapterSection() {
            parts.append(chapters)
        }
        if options.includeDescription, let description = descriptionSection() {
            parts.append(description)
        }
        parts.append(transcriptSection())
        return parts.joined(separator: "\n\n") + "\n"
    }

    // MARK: - Sections

    private func frontmatter() -> String {
        let metadata = result.metadata
        var lines = ["---"]
        lines.append("title: \(yaml(metadata.displayTitle))")
        lines.append("source: \(metadata.sourceURL)")
        if let channel = metadata.channelName { lines.append("channel: \(yaml(channel))") }
        if let link = metadata.channelLink { lines.append("channel_url: \(link)") }
        lines.append("video_id: \(metadata.id)")
        if let duration = metadata.formattedDuration { lines.append("duration: \(yaml(duration))") }
        if let published = metadata.formattedUploadDate { lines.append("published: \(published)") }
        lines.append("language: \(result.language)")
        lines.append("transcript_source: \(result.isAutomatic ? "auto" : "manuell")")
        lines.append("created: \(Self.dateFormatter.string(from: createdAt))")

        var tags = ["youtube", "transkript"]
        tags.append(contentsOf: options.extraTags)
        let unique = NSOrderedSet(array: tags).array as? [String] ?? tags
        lines.append("tags:")
        for tag in unique { lines.append("  - \(tag)") }

        lines.append("---")
        return lines.joined(separator: "\n")
    }

    private func header() -> String {
        let metadata = result.metadata
        var lines = ["# \(metadata.displayTitle)", ""]

        var facts: [String] = []
        if let channel = metadata.channelName {
            if let link = metadata.channelLink {
                facts.append("**Kanal:** [\(channel)](\(link))")
            } else {
                facts.append("**Kanal:** \(channel)")
            }
        }
        if let duration = metadata.formattedDuration { facts.append("**Dauer:** \(duration)") }
        if let published = metadata.formattedUploadDate { facts.append("**Veröffentlicht:** \(published)") }
        facts.append("**Sprache:** \(result.language)\(result.isAutomatic ? " (auto)" : "")")

        lines.append("> [!info] Video")
        lines.append("> " + facts.joined(separator: " · "))
        lines.append("> **Link:** [\(metadata.sourceURL)](\(metadata.sourceURL))")

        if options.includeThumbnail, let thumbnail = metadata.thumbnail, !thumbnail.isEmpty {
            lines.append("")
            lines.append("![Thumbnail|500](\(thumbnail))")
        }
        return lines.joined(separator: "\n")
    }

    private func chapterSection() -> String? {
        guard let chapters = result.metadata.chapters, !chapters.isEmpty else { return nil }
        var lines = ["## Kapitel", ""]
        for chapter in chapters {
            let start = chapter.startTime ?? 0
            let title = chapter.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Kapitel"
            lines.append("- \(timestampLink(start)) \(title)")
        }
        return lines.joined(separator: "\n")
    }

    private func descriptionSection() -> String? {
        let text = result.metadata.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        let quoted = text
            .components(separatedBy: .newlines)
            .map { "> " + $0 }
            .joined(separator: "\n")
        return "## Beschreibung\n\n\(quoted)"
    }

    private func transcriptSection() -> String {
        var lines = ["## Transkript", ""]
        let paragraphs = SubtitleParser.paragraphs(from: result.segments)

        for paragraph in paragraphs {
            if options.includeTimestamps {
                lines.append("**\(timestampLink(paragraph.start))**")
                lines.append("")
            }
            lines.append(paragraph.text)
            lines.append("")
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    // MARK: - Helpers

    private func timestampLink(_ seconds: Double) -> String {
        let label = TimeFormat.clock(seconds)
        let target = "https://www.youtube.com/watch?v=\(result.metadata.id)&t=\(Int(seconds))s"
        return "[\(label)](\(target))"
    }

    /// Models sometimes answer with `#`/`##` headings, which would collide with
    /// the note structure. Push everything down to level three.
    private func normalizeHeadings(_ markdown: String) -> String {
        markdown
            .components(separatedBy: .newlines)
            .map { line -> String in
                guard line.hasPrefix("#") else { return line }
                let hashes = line.prefix(while: { $0 == "#" }).count
                guard hashes < 3 else { return line }
                let rest = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                return "### " + rest
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func yaml(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return "\"\(escaped)\""
    }

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
