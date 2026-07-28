import Foundation
import SwiftUI

/// All user preferences, backed by UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    // MARK: Output

    @Published var outputFolder: URL {
        didSet { storeFolderBookmark(outputFolder) }
    }
    @Published var fileNameTemplate: String { didSet { defaults.set(fileNameTemplate, forKey: Keys.fileNameTemplate) } }
    @Published var extraTagsRaw: String { didSet { defaults.set(extraTagsRaw, forKey: Keys.extraTags) } }

    // MARK: Note layout

    @Published var includeFrontmatter: Bool { didSet { defaults.set(includeFrontmatter, forKey: Keys.includeFrontmatter) } }
    @Published var includeThumbnail: Bool { didSet { defaults.set(includeThumbnail, forKey: Keys.includeThumbnail) } }
    @Published var includeChapters: Bool { didSet { defaults.set(includeChapters, forKey: Keys.includeChapters) } }
    @Published var includeDescription: Bool { didSet { defaults.set(includeDescription, forKey: Keys.includeDescription) } }
    @Published var includeTimestamps: Bool { didSet { defaults.set(includeTimestamps, forKey: Keys.includeTimestamps) } }

    // MARK: yt-dlp

    @Published var ytDlpPath: String { didSet { defaults.set(ytDlpPath, forKey: Keys.ytDlpPath) } }
    @Published var languageOverride: String { didSet { defaults.set(languageOverride, forKey: Keys.languageOverride) } }
    @Published var cookiesFromBrowser: String { didSet { defaults.set(cookiesFromBrowser, forKey: Keys.cookiesFromBrowser) } }

    // MARK: Ollama

    @Published var summarizeByDefault: Bool { didSet { defaults.set(summarizeByDefault, forKey: Keys.summarizeByDefault) } }
    @Published var ollamaHost: String { didSet { defaults.set(ollamaHost, forKey: Keys.ollamaHost) } }
    @Published var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: Keys.ollamaModel) } }
    @Published var temperature: Double { didSet { defaults.set(temperature, forKey: Keys.temperature) } }
    @Published var contextWindow: Int { didSet { defaults.set(contextWindow, forKey: Keys.contextWindow) } }
    @Published var chunkCharacters: Int { didSet { defaults.set(chunkCharacters, forKey: Keys.chunkCharacters) } }
    @Published var requestTimeout: Double { didSet { defaults.set(requestTimeout, forKey: Keys.requestTimeout) } }
    @Published var summaryPrompt: String { didSet { defaults.set(summaryPrompt, forKey: Keys.summaryPrompt) } }

    // MARK: Behaviour

    @Published var pasteFromClipboardOnOpen: Bool { didSet { defaults.set(pasteFromClipboardOnOpen, forKey: Keys.pasteFromClipboard) } }
    @Published var revealInFinderWhenDone: Bool { didSet { defaults.set(revealInFinderWhenDone, forKey: Keys.revealInFinder) } }
    @Published var openNoteWhenDone: Bool { didSet { defaults.set(openNoteWhenDone, forKey: Keys.openNote) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.outputFolder = Self.resolveFolderBookmark(defaults: defaults) ?? Self.defaultFolder
        self.fileNameTemplate = defaults.string(forKey: Keys.fileNameTemplate) ?? "{date} {title}"
        self.extraTagsRaw = defaults.string(forKey: Keys.extraTags) ?? ""

        self.includeFrontmatter = defaults.object(forKey: Keys.includeFrontmatter) as? Bool ?? true
        self.includeThumbnail = defaults.object(forKey: Keys.includeThumbnail) as? Bool ?? true
        self.includeChapters = defaults.object(forKey: Keys.includeChapters) as? Bool ?? true
        self.includeDescription = defaults.object(forKey: Keys.includeDescription) as? Bool ?? false
        self.includeTimestamps = defaults.object(forKey: Keys.includeTimestamps) as? Bool ?? true

        self.ytDlpPath = defaults.string(forKey: Keys.ytDlpPath) ?? ""
        self.languageOverride = defaults.string(forKey: Keys.languageOverride) ?? ""
        self.cookiesFromBrowser = defaults.string(forKey: Keys.cookiesFromBrowser) ?? ""

        self.summarizeByDefault = defaults.object(forKey: Keys.summarizeByDefault) as? Bool ?? true
        self.ollamaHost = defaults.string(forKey: Keys.ollamaHost) ?? "http://127.0.0.1:11434"
        self.ollamaModel = defaults.string(forKey: Keys.ollamaModel) ?? ""
        self.temperature = defaults.object(forKey: Keys.temperature) as? Double ?? 0.3
        self.contextWindow = defaults.object(forKey: Keys.contextWindow) as? Int ?? 8192
        self.chunkCharacters = defaults.object(forKey: Keys.chunkCharacters) as? Int ?? 14000
        self.requestTimeout = defaults.object(forKey: Keys.requestTimeout) as? Double ?? 600
        self.summaryPrompt = defaults.string(forKey: Keys.summaryPrompt) ?? Summarizer.defaultSummaryPrompt

        self.pasteFromClipboardOnOpen = defaults.object(forKey: Keys.pasteFromClipboard) as? Bool ?? true
        self.revealInFinderWhenDone = defaults.object(forKey: Keys.revealInFinder) as? Bool ?? false
        self.openNoteWhenDone = defaults.object(forKey: Keys.openNote) as? Bool ?? false
    }

    var extraTags: [String] {
        extraTagsRaw
            .components(separatedBy: CharacterSet(charactersIn: ",\n "))
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty }
    }

    func resetSummaryPrompt() {
        summaryPrompt = Summarizer.defaultSummaryPrompt
    }

    // MARK: - Folder bookmark

    private static var defaultFolder: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return documents.appendingPathComponent("YouTube Transkripte", isDirectory: true)
    }

    private static func resolveFolderBookmark(defaults: UserDefaults) -> URL? {
        guard let data = defaults.data(forKey: Keys.outputFolderBookmark) else {
            if let path = defaults.string(forKey: Keys.outputFolderPath) {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return nil
        }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        return url
    }

    private func storeFolderBookmark(_ url: URL) {
        defaults.set(url.path, forKey: Keys.outputFolderPath)
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(data, forKey: Keys.outputFolderBookmark)
        }
    }

    private enum Keys {
        static let outputFolderBookmark = "outputFolderBookmark"
        static let outputFolderPath = "outputFolderPath"
        static let fileNameTemplate = "fileNameTemplate"
        static let extraTags = "extraTags"
        static let includeFrontmatter = "includeFrontmatter"
        static let includeThumbnail = "includeThumbnail"
        static let includeChapters = "includeChapters"
        static let includeDescription = "includeDescription"
        static let includeTimestamps = "includeTimestamps"
        static let ytDlpPath = "ytDlpPath"
        static let languageOverride = "languageOverride"
        static let cookiesFromBrowser = "cookiesFromBrowser"
        static let summarizeByDefault = "summarizeByDefault"
        static let ollamaHost = "ollamaHost"
        static let ollamaModel = "ollamaModel"
        static let temperature = "temperature"
        static let contextWindow = "contextWindow"
        static let chunkCharacters = "chunkCharacters"
        static let requestTimeout = "requestTimeout"
        static let summaryPrompt = "summaryPrompt"
        static let pasteFromClipboard = "pasteFromClipboardOnOpen"
        static let revealInFinder = "revealInFinderWhenDone"
        static let openNote = "openNoteWhenDone"
    }
}
