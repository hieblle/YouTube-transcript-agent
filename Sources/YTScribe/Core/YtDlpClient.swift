import Foundation

enum TranscriptError: LocalizedError {
    case ytDlpNotFound
    case invalidURL(String)
    case metadataUnreadable(String)
    case noSubtitles(available: [String])
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .ytDlpNotFound:
            return "yt-dlp wurde nicht gefunden. Installiere es mit `brew install yt-dlp` oder trage den Pfad in den Einstellungen ein."
        case .invalidURL(let value):
            return "Das sieht nicht nach einer gültigen URL aus: \(value)"
        case .metadataUnreadable(let detail):
            return "Video-Infos konnten nicht gelesen werden. \(detail)"
        case .noSubtitles(let available):
            if available.isEmpty {
                return "Für dieses Video gibt es keine Untertitel."
            }
            return "Keine Untertitel in der gewünschten Sprache. Verfügbar: \(available.prefix(12).joined(separator: ", "))"
        case .emptyTranscript:
            return "Die Untertiteldatei war leer."
        }
    }
}

/// Result of a transcript download.
struct TranscriptResult {
    let metadata: VideoMetadata
    let language: String
    let isAutomatic: Bool
    let segments: [TranscriptSegment]
    var plainText: String { SubtitleParser.plainText(from: segments) }
}

/// Thin wrapper around the yt-dlp binary.
struct YtDlpClient {
    let executablePath: String

    init(preferredPath: String?) throws {
        guard let path = ToolLocator.locate("yt-dlp", preferred: preferredPath) else {
            throw TranscriptError.ytDlpNotFound
        }
        self.executablePath = path
    }

    func version() async -> String? {
        let output = try? await ProcessRunner.run(executable: executablePath, arguments: ["--version"])
        let value = output?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty ?? true) ? nil : value
    }

    // MARK: - Metadata

    func metadata(for url: String, cookiesFromBrowser: String?) async throws -> VideoMetadata {
        var arguments = [
            "--dump-single-json",
            "--no-playlist",
            "--no-warnings",
            "--skip-download",
            "--no-progress"
        ]
        arguments.append(contentsOf: cookieArguments(cookiesFromBrowser))
        arguments.append(url)

        let output = try await ProcessRunner.run(executable: executablePath, arguments: arguments)
        guard output.status == 0 else {
            throw TranscriptError.metadataUnreadable(shortError(output.stderr))
        }
        guard let data = output.stdout.data(using: .utf8) else {
            throw TranscriptError.metadataUnreadable("Leere Antwort von yt-dlp.")
        }
        do {
            return try JSONDecoder().decode(VideoMetadata.self, from: data)
        } catch {
            throw TranscriptError.metadataUnreadable(error.localizedDescription)
        }
    }

    // MARK: - Transcript

    /// Downloads the transcript in the original language of the video.
    /// `languageOverride` forces a specific language code (e.g. `en`).
    func transcript(
        for url: String,
        metadata: VideoMetadata,
        languageOverride: String?,
        cookiesFromBrowser: String?,
        progress: @escaping @Sendable (String) -> Void
    ) async throws -> TranscriptResult {
        let choice = try resolveLanguage(metadata: metadata, override: languageOverride)

        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("YTScribe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDirectory) }

        var arguments = [
            "--skip-download",
            "--no-playlist",
            "--no-warnings",
            "--newline",
            choice.isAutomatic ? "--write-auto-subs" : "--write-subs",
            "--sub-langs", choice.requestedLanguages.joined(separator: ","),
            "--sub-format", "vtt/srt/json3/best",
            "-o", workDirectory.appendingPathComponent("sub").path
        ]
        arguments.append(contentsOf: cookieArguments(cookiesFromBrowser))
        arguments.append(url)

        let output = try await ProcessRunner.run(
            executable: executablePath,
            arguments: arguments,
            workingDirectory: workDirectory,
            onProgressLine: { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("[info]") || trimmed.hasPrefix("[download]") else { return }
                progress(trimmed)
            }
        )
        guard output.status == 0 else {
            throw ProcessError.nonZeroExit(tool: "yt-dlp", status: output.status, stderr: output.stderr)
        }

        guard let subtitleFile = try pickSubtitleFile(in: workDirectory) else {
            throw TranscriptError.noSubtitles(available: metadata.manualLanguages + metadata.automaticLanguages)
        }

        let segments = try SubtitleParser.parse(fileAt: subtitleFile)
        guard !segments.isEmpty else { throw TranscriptError.emptyTranscript }

        return TranscriptResult(
            metadata: metadata,
            language: choice.language,
            isAutomatic: choice.isAutomatic,
            segments: segments
        )
    }

    // MARK: - Helpers

    private struct LanguageChoice {
        let language: String
        let isAutomatic: Bool
        let requestedLanguages: [String]
    }

    /// Picks the original language of the video: the metadata language first,
    /// then creator uploaded subtitles, then YouTube's ASR track. YouTube marks
    /// the untranslated ASR track as `<lang>-orig` whenever translations exist.
    private func resolveLanguage(metadata: VideoMetadata, override: String?) throws -> LanguageChoice {
        let manual = metadata.manualLanguages
        let automatic = metadata.automaticLanguages

        if let override, !override.trimmingCharacters(in: .whitespaces).isEmpty {
            let wanted = override.trimmingCharacters(in: .whitespaces).lowercased()
            if let match = bestMatch(for: wanted, in: manual) {
                return LanguageChoice(language: match, isAutomatic: false, requestedLanguages: [match])
            }
            if let match = bestMatch(for: wanted, in: automatic) {
                return LanguageChoice(
                    language: match,
                    isAutomatic: true,
                    requestedLanguages: automaticCandidates(for: match, in: automatic)
                )
            }
            throw TranscriptError.noSubtitles(available: manual + automatic)
        }

        let preferred = metadata.language?.lowercased()

        if let preferred, let match = bestMatch(for: preferred, in: manual) {
            return LanguageChoice(language: match, isAutomatic: false, requestedLanguages: [match])
        }
        if let preferred, let match = bestMatch(for: preferred, in: automatic) {
            return LanguageChoice(
                language: match,
                isAutomatic: true,
                requestedLanguages: automaticCandidates(for: match, in: automatic)
            )
        }
        // No language hint: creator subtitles win, otherwise the ASR track that
        // is explicitly flagged as the original one.
        if let first = manual.first {
            return LanguageChoice(language: first, isAutomatic: false, requestedLanguages: [first])
        }
        if let original = automatic.first(where: { $0.hasSuffix("-orig") }) ?? automatic.first {
            return LanguageChoice(
                language: original,
                isAutomatic: true,
                requestedLanguages: automaticCandidates(for: original, in: automatic)
            )
        }
        throw TranscriptError.noSubtitles(available: [])
    }

    private func bestMatch(for wanted: String, in available: [String]) -> String? {
        if let exact = available.first(where: { $0.lowercased() == wanted }) { return exact }
        let base = wanted.components(separatedBy: "-").first ?? wanted
        if let original = available.first(where: { $0.lowercased() == base + "-orig" }) { return original }
        if let baseMatch = available.first(where: { $0.lowercased() == base }) { return baseMatch }
        return available.first(where: { $0.lowercased().hasPrefix(base + "-") })
    }

    /// Prefer the `-orig` ASR track, but let yt-dlp fall back to the plain one.
    private func automaticCandidates(for language: String, in available: [String]) -> [String] {
        let base = language.replacingOccurrences(of: "-orig", with: "")
        var candidates: [String] = []
        if available.contains(base + "-orig") { candidates.append(base + "-orig") }
        if available.contains(base) { candidates.append(base) }
        if candidates.isEmpty { candidates.append(language) }
        return candidates
    }

    private func pickSubtitleFile(in directory: URL) throws -> URL? {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let ranking = ["vtt": 0, "srt": 1, "json3": 2, "json": 3]
        return files
            .filter { ranking.keys.contains($0.pathExtension.lowercased()) }
            .sorted { (ranking[$0.pathExtension.lowercased()] ?? 9) < (ranking[$1.pathExtension.lowercased()] ?? 9) }
            .first
    }

    private func cookieArguments(_ browser: String?) -> [String] {
        guard let browser, !browser.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return ["--cookies-from-browser", browser.trimmingCharacters(in: .whitespaces)]
    }

    private func shortError(_ stderr: String) -> String {
        let lines = stderr
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return String((lines.last ?? "Unbekannter Fehler").prefix(300))
    }
}
