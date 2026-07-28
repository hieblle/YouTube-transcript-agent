import AppKit
import SwiftUI

struct MenuBarPanel: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case transcript = "Transkript"
        case settings = "Einstellungen"
        var id: String { rawValue }
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: TranscriptStore

    @State private var tab: Tab = .transcript
    @State private var urlInput: String = ""
    @State private var summarize: Bool = true
    @State private var inlineMessage: String?
    @FocusState private var urlFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            Group {
                switch tab {
                case .transcript:
                    transcriptTab
                case .settings:
                    SettingsPane()
                }
            }
            .frame(maxWidth: .infinity)

            Divider()
            footer
        }
        .frame(width: 420)
        .onAppear {
            summarize = settings.summarizeByDefault
            if settings.pasteFromClipboardOnOpen { pasteFromClipboard(silent: true) }
            Task { await store.refreshEnvironment() }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Image(systemName: "text.bubble.fill")
                .foregroundStyle(.red)
            Text("YTScribe")
                .font(.headline)
            Spacer()
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Transcript tab

    private var transcriptTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                TextField("YouTube-Link einfügen …", text: $urlInput, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .focused($urlFieldFocused)
                    .onSubmit(start)

                HStack(spacing: 8) {
                    Button {
                        pasteFromClipboard(silent: false)
                    } label: {
                        Label("Einfügen", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                    .help("Link aus der Zwischenablage übernehmen")

                    Spacer()

                    Button(action: start) {
                        Label("Transkript holen", systemImage: "arrow.down.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            summaryControls

            if let inlineMessage {
                Text(inlineMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !store.ytDlpAvailable {
                Label(store.ytDlpStatus, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()
            jobList
        }
        .padding(12)
    }

    private var summaryControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $summarize) {
                Text("Zusammenfassung mit lokalem Modell")
            }
            .toggleStyle(.switch)

            if summarize {
                HStack(spacing: 8) {
                    Picker("Modell", selection: $settings.ollamaModel) {
                        if store.availableModels.isEmpty {
                            Text("Keine Modelle gefunden").tag(settings.ollamaModel)
                        } else {
                            ForEach(store.availableModels) { model in
                                Text(model.displayName).tag(model.name)
                            }
                        }
                    }
                    .labelsHidden()

                    Button {
                        Task { await store.refreshModels() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Modelle neu laden")
                }

                if let error = store.modelLoadError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var jobList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Verlauf")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if store.jobs.contains(where: { !$0.stage.isActive }) {
                    Button("Aufräumen") { store.clearFinished() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }

            if store.jobs.isEmpty {
                Text("Noch nichts geladen. Link einfügen und loslegen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(store.jobs) { job in
                            JobRow(job: job)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                let folder = settings.outputFolder
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(folder)
            } label: {
                Label("Ordner", systemImage: "folder")
            }
            .buttonStyle(.borderless)
            .help(settings.outputFolder.path)

            Spacer()

            Button("Beenden") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .keyboardShortcut("q")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Actions

    private func start() {
        let count = store.enqueue(rawInput: urlInput, summarize: summarize)
        guard count > 0 else {
            inlineMessage = "Kein gültiger Link erkannt."
            return
        }
        let nonYouTube = YouTubeURL.extractAll(from: urlInput).filter { !YouTubeURL.isYouTube($0) }
        inlineMessage = nonYouTube.isEmpty
            ? nil
            : "Hinweis: \(nonYouTube.count) Link(s) sind kein YouTube – yt-dlp versucht es trotzdem."
        urlInput = ""
    }

    private func pasteFromClipboard(silent: Bool) {
        let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        let links = YouTubeURL.extractAll(from: clipboard)
        guard !links.isEmpty else {
            if !silent { inlineMessage = "In der Zwischenablage steht kein Link." }
            return
        }
        // Do not clobber something the user is already typing.
        guard urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        urlInput = links.joined(separator: "\n")
        inlineMessage = nil
        urlFieldFocused = true
    }
}

struct JobRow: View {
    let job: TranscriptJob

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            icon
                .frame(width: 16)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(job.title)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(job.stage.isActive ? "\(job.stage.label) · \(job.detail)" : job.detail)
                    .font(.caption)
                    .foregroundStyle(job.stage == .failed ? Color.orange : Color.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let outputURL = job.outputURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([outputURL])
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Im Finder zeigen")

                Button {
                    NSWorkspace.shared.open(outputURL)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.borderless)
                .help("Notiz öffnen")
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }

    @ViewBuilder
    private var icon: some View {
        switch job.stage {
        case .finished:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        default:
            ProgressView().controlSize(.small)
        }
    }
}
