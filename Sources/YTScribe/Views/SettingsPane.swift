import AppKit
import SwiftUI

struct SettingsPane: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: TranscriptStore
    @State private var showPromptEditor = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("Ablage") {
                    LabeledRow("Ordner") {
                        HStack(spacing: 6) {
                            Text(settings.outputFolder.path)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.head)
                                .help(settings.outputFolder.path)
                            Spacer()
                            Button("Wählen …", action: chooseFolder)
                                .controlSize(.small)
                        }
                    }
                    LabeledRow("Dateiname") {
                        TextField("{date} {title}", text: $settings.fileNameTemplate)
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("Platzhalter: \(NoteWriter.templateHelp)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    LabeledRow("Extra-Tags") {
                        TextField("z. B. quelle/youtube, inbox", text: $settings.extraTagsRaw)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                section("Notiz-Aufbau") {
                    Toggle("YAML-Frontmatter (Obsidian-Properties)", isOn: $settings.includeFrontmatter)
                    Toggle("Zeitmarken im Transkript", isOn: $settings.includeTimestamps)
                    Toggle("Kapitel-Liste", isOn: $settings.includeChapters)
                    Toggle("Thumbnail", isOn: $settings.includeThumbnail)
                    Toggle("Videobeschreibung", isOn: $settings.includeDescription)
                }

                section("Download") {
                    Text(store.ytDlpStatus)
                        .font(.caption)
                        .foregroundStyle(store.ytDlpAvailable ? Color.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    LabeledRow("yt-dlp Pfad") {
                        TextField("automatisch suchen", text: $settings.ytDlpPath)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledRow("Sprache") {
                        TextField("leer = Originalsprache", text: $settings.languageOverride)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledRow("Cookies") {
                        TextField("leer, oder z. B. safari / chrome", text: $settings.cookiesFromBrowser)
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("Cookies helfen bei Videos mit Altersfreigabe oder Login.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Umgebung neu prüfen") {
                        Task { await store.refreshEnvironment() }
                    }
                    .controlSize(.small)
                }

                section("Ollama") {
                    Toggle("Zusammenfassung standardmäßig aktiv", isOn: $settings.summarizeByDefault)
                    LabeledRow("Host") {
                        TextField("http://127.0.0.1:11434", text: $settings.ollamaHost)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { Task { await store.refreshModels() } }
                    }
                    LabeledRow("Modell") {
                        HStack(spacing: 6) {
                            Picker("", selection: $settings.ollamaModel) {
                                if store.availableModels.isEmpty {
                                    Text("–").tag(settings.ollamaModel)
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
                        }
                    }
                    LabeledRow("Temperatur") {
                        HStack {
                            Slider(value: $settings.temperature, in: 0...1, step: 0.05)
                            Text(String(format: "%.2f", settings.temperature))
                                .font(.caption.monospacedDigit())
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                    LabeledRow("Kontext") {
                        Picker("", selection: $settings.contextWindow) {
                            Text("4k").tag(4096)
                            Text("8k").tag(8192)
                            Text("16k").tag(16384)
                            Text("32k").tag(32768)
                            Text("64k").tag(65536)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    LabeledRow("Abschnittsgröße") {
                        HStack {
                            Slider(
                                value: Binding(
                                    get: { Double(settings.chunkCharacters) },
                                    set: { settings.chunkCharacters = Int($0) }
                                ),
                                in: 4000...40000,
                                step: 1000
                            )
                            Text("\(settings.chunkCharacters / 1000)k")
                                .font(.caption.monospacedDigit())
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                    Text("Längere Transkripte werden in Abschnitte zerlegt und danach zusammengeführt.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Button(showPromptEditor ? "Prompt ausblenden" : "Prompt bearbeiten") {
                        showPromptEditor.toggle()
                    }
                    .controlSize(.small)

                    if showPromptEditor {
                        TextEditor(text: $settings.summaryPrompt)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(height: 160)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color.secondary.opacity(0.3))
                            )
                        Button("Standard-Prompt wiederherstellen") {
                            settings.resetSummaryPrompt()
                        }
                        .controlSize(.small)
                    }
                }

                section("Verhalten") {
                    Toggle("Link beim Öffnen aus Zwischenablage übernehmen", isOn: $settings.pasteFromClipboardOnOpen)
                    Toggle("Nach dem Speichern im Finder zeigen", isOn: $settings.revealInFinderWhenDone)
                    Toggle("Notiz nach dem Speichern öffnen", isOn: $settings.openNoteWhenDone)
                }
            }
            .padding(12)
        }
        .frame(maxHeight: 440)
    }

    // MARK: - Building blocks

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Auswählen"
        panel.message = "Wohin sollen die Transkripte gespeichert werden?"
        panel.directoryURL = settings.outputFolder

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.outputFolder = url
    }
}

/// Label on the left, control on the right — keeps the dense panel readable.
private struct LabeledRow<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)
            content
        }
    }
}
