import Foundation

/// Writes the finished note into the folder the user picked.
enum NoteWriter {
    /// Placeholders supported in the filename template.
    static let templateHelp = "{date}, {title}, {channel}, {id}"

    static func fileName(template: String, metadata: VideoMetadata, date: Date) -> String {
        let raw = template.trimmingCharacters(in: .whitespaces).isEmpty ? "{title}" : template
        let filled = raw
            .replacingOccurrences(of: "{date}", with: MarkdownBuilder.dateFormatter.string(from: date))
            .replacingOccurrences(of: "{title}", with: metadata.displayTitle)
            .replacingOccurrences(of: "{channel}", with: metadata.channelName ?? "")
            .replacingOccurrences(of: "{id}", with: metadata.id)
        let safe = sanitize(filled)
        return safe.isEmpty ? metadata.id : safe
    }

    /// Strips characters that macOS, Finder or Obsidian dislike in file names.
    static func sanitize(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|#^[]")
        var cleaned = name
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .components(separatedBy: .controlCharacters)
            .joined()
            .replacingOccurrences(of: "[ ]{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Leading dots hide the file, trailing dots break some tools.
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        while cleaned.hasSuffix(".") { cleaned.removeLast() }
        if cleaned.count > 120 {
            cleaned = String(cleaned.prefix(120)).trimmingCharacters(in: .whitespaces)
        }
        return cleaned
    }

    /// Writes `content` to `folder`, never overwriting an existing note.
    @discardableResult
    static func write(content: String, to folder: URL, baseName: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var target = folder.appendingPathComponent(baseName).appendingPathExtension("md")
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder
                .appendingPathComponent("\(baseName) \(counter)")
                .appendingPathExtension("md")
            counter += 1
        }

        try content.write(to: target, atomically: true, encoding: .utf8)
        return target
    }
}
