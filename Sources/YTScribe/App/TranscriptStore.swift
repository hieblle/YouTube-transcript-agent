import AppKit
import Foundation
import UserNotifications

/// Owns the job queue and drives the download → summarise → save pipeline.
@MainActor
final class TranscriptStore: ObservableObject {
    @Published private(set) var jobs: [TranscriptJob] = []
    @Published private(set) var isBusy = false
    @Published var availableModels: [OllamaModel] = []
    @Published var modelLoadError: String?
    @Published var ytDlpStatus: String = "Wird geprüft …"
    @Published var ytDlpAvailable = false

    private let settings: AppSettings
    private var queue: [TranscriptJob.ID] = []
    private var isDraining = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    // MARK: - Queue

    /// Accepts one or many links; every link becomes its own job.
    @discardableResult
    func enqueue(rawInput: String, summarize: Bool) -> Int {
        let links = YouTubeURL.extractAll(from: rawInput)
        guard !links.isEmpty else { return 0 }

        for link in links {
            let job = TranscriptJob(url: link, summarize: summarize)
            jobs.insert(job, at: 0)
            queue.append(job.id)
        }
        trimHistory()
        Task { await drain() }
        return links.count
    }

    func clearFinished() {
        jobs.removeAll { !$0.stage.isActive }
    }

    private func trimHistory() {
        let finished = jobs.filter { !$0.stage.isActive }
        guard finished.count > 30 else { return }
        let keep = Set(finished.prefix(30).map(\.id))
        jobs.removeAll { !$0.stage.isActive && !keep.contains($0.id) }
    }

    private func drain() async {
        guard !isDraining else { return }
        isDraining = true
        isBusy = true
        defer {
            isDraining = false
            isBusy = false
        }

        while !queue.isEmpty {
            let id = queue.removeFirst()
            guard jobs.contains(where: { $0.id == id }) else { continue }
            await process(id)
        }
    }

    // MARK: - Pipeline

    private func process(_ id: TranscriptJob.ID) async {
        do {
            update(id) { $0.stage = .metadata; $0.detail = "Video-Infos werden gelesen …" }

            let client = try YtDlpClient(preferredPath: settings.ytDlpPath)
            guard let job = findJob(id) else { return }

            let cookies = settings.cookiesFromBrowser
            let metadata = try await client.metadata(for: job.url, cookiesFromBrowser: cookies)
            update(id) { $0.title = metadata.displayTitle }

            update(id) { $0.stage = .downloading; $0.detail = "Untertitel werden geladen …" }
            let languageOverride = settings.languageOverride
            let transcript = try await client.transcript(
                for: job.url,
                metadata: metadata,
                languageOverride: languageOverride,
                cookiesFromBrowser: cookies,
                progress: { [weak self] line in
                    Task { @MainActor in self?.update(id) { $0.detail = line } }
                }
            )

            var summary: String?
            if job.summarize {
                update(id) { $0.stage = .summarizing; $0.detail = "Modell wird geladen …" }
                summary = try await makeSummary(for: transcript, jobID: id)
            }

            update(id) { $0.stage = .writing; $0.detail = "Datei wird geschrieben …" }
            let now = Date()
            let markdown = MarkdownBuilder(
                result: transcript,
                summary: summary,
                options: .init(
                    includeFrontmatter: settings.includeFrontmatter,
                    includeThumbnail: settings.includeThumbnail,
                    includeChapters: settings.includeChapters,
                    includeDescription: settings.includeDescription,
                    includeTimestamps: settings.includeTimestamps,
                    extraTags: settings.extraTags
                ),
                createdAt: now
            ).build()

            let baseName = NoteWriter.fileName(
                template: settings.fileNameTemplate,
                metadata: metadata,
                date: now
            )
            let fileURL = try NoteWriter.write(
                content: markdown,
                to: settings.outputFolder,
                baseName: baseName
            )

            update(id) {
                $0.stage = .finished
                $0.outputURL = fileURL
                $0.detail = fileURL.lastPathComponent
            }

            if settings.revealInFinderWhenDone {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
            if settings.openNoteWhenDone {
                NSWorkspace.shared.open(fileURL)
            }
            notify(title: "Transkript gespeichert", body: fileURL.lastPathComponent)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            update(id) {
                $0.stage = .failed
                $0.errorMessage = message
                $0.detail = message
            }
            notify(title: "Transkript fehlgeschlagen", body: message)
        }
    }

    private func makeSummary(for transcript: TranscriptResult, jobID: TranscriptJob.ID) async throws -> String? {
        let model = settings.ollamaModel.trimmingCharacters(in: .whitespaces)
        guard !model.isEmpty else {
            update(jobID) { $0.detail = "Kein Ollama-Modell gewählt – Zusammenfassung übersprungen." }
            return nil
        }

        let summarizer = Summarizer(
            client: OllamaClient(host: settings.ollamaHost),
            model: model,
            temperature: settings.temperature,
            contextWindow: settings.contextWindow,
            chunkCharacters: settings.chunkCharacters,
            timeout: settings.requestTimeout
        )

        return try await summarizer.summarize(
            transcript: transcript.plainText,
            title: transcript.metadata.displayTitle,
            userPrompt: settings.summaryPrompt,
            progress: { [weak self] message in
                Task { @MainActor in self?.update(jobID) { $0.detail = message } }
            }
        )
    }

    // MARK: - Environment checks

    func refreshEnvironment() async {
        if let client = try? YtDlpClient(preferredPath: settings.ytDlpPath) {
            ytDlpAvailable = true
            let version = await client.version()
            ytDlpStatus = "yt-dlp \(version ?? "gefunden") · \(client.executablePath)"
        } else {
            ytDlpAvailable = false
            ytDlpStatus = "yt-dlp nicht gefunden – `brew install yt-dlp`"
        }
        await refreshModels()
    }

    func refreshModels() async {
        do {
            let models = try await OllamaClient(host: settings.ollamaHost).availableModels()
            availableModels = models
            modelLoadError = models.isEmpty ? "Ollama läuft, aber es sind keine Modelle installiert." : nil
            if settings.ollamaModel.isEmpty, let first = models.first {
                settings.ollamaModel = first.name
            }
        } catch {
            availableModels = []
            modelLoadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Helpers

    private func findJob(_ id: TranscriptJob.ID) -> TranscriptJob? {
        jobs.first { $0.id == id }
    }

    private func update(_ id: TranscriptJob.ID, _ mutate: (inout TranscriptJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&jobs[index])
    }

    private func notify(title: String, body: String) {
        // UNUserNotificationCenter needs a real bundle; skip it when the binary
        // is started directly via `swift run`.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { notificationSettings in
            let status = notificationSettings.authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
