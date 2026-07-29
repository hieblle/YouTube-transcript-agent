# YTScribe — Projektkontext für Claude Code

## Was das ist

macOS-Menüleisten-App (SwiftUI, macOS 13+): YouTube-Link einfügen → `yt-dlp` lädt das
Transkript in der **Originalsprache** → Ablage als strukturierte Markdown-Notiz in einem
frei wählbaren Ordner (Ziel: Obsidian-Vault). Optional erzeugt ein **lokal laufendes
Ollama-Modell** eine Zusammenfassung mit Kernpunkten, Highlights und Learnings.

Alles läuft lokal, keine Cloud-Dienste, keine API-Keys.

## ⚠️ Wichtigster Punkt zuerst

**Dieser Code wurde noch nie kompiliert.** Er entstand in einer Linux-Cloud-Umgebung ohne
Swift-Toolchain und ohne SwiftUI/AppKit. Er ist sorgfältig manuell geprüft, aber der erste
`swift build` ist der eigentliche Test.

**Erste Aufgabe in dieser Session:**

```bash
swift build 2>&1 | tee build.log
```

Compilerfehler beheben, bis es durchläuft, dann `swift run` und die App real ausprobieren.
Erst danach neue Features bauen.

Wahrscheinliche Fehlerquellen (dort zuerst schauen):
- SwiftUI-API-Verfügbarkeit unter macOS 13 (`MenuBarExtra`, `TextField(axis:)`, `.lineLimit(1...4)`)
- `ShapeStyle`-Typkonflikte in ternären `.foregroundStyle(…)`-Ausdrücken
- Concurrency-Warnungen an den `@Sendable`-Closures zwischen `ProcessRunner` und `TranscriptStore`

## Umgebung des Nutzers

- macOS, Apple Silicon
- `yt-dlp` per Homebrew installiert
- **Ollama läuft bereits lokal** (Standard-Port 11434), ein Gemma-Modell ist geladen.
  Der Modellname muss nirgends eingetragen werden — die App holt die Liste live von
  `/api/tags` und zeigt sie im Dropdown.
- Nutzt Obsidian, schreibt und liest Deutsch
- Schaut viele englischsprachige Videos, will die Notizen aber auf Deutsch

## Aufbau

```
Sources/YTScribe/
  App/
    YTScribeApp.swift     @main, MenuBarExtra, AppDelegate (setActivationPolicy(.accessory))
    AppSettings.swift     Alle Einstellungen, UserDefaults-gestützt, @MainActor
    TranscriptJob.swift   Job-Modell + YouTubeURL-Helfer (Link-Erkennung, Video-ID)
    TranscriptStore.swift Job-Queue und Pipeline: Metadaten → Untertitel → Summary → Datei
  Core/
    ProcessRunner.swift   Async-Wrapper um Process, sammelt stdout/stderr threadsicher
    ToolLocator.swift     Findet yt-dlp (Homebrew-Pfade, dann Login-Shell)
    YtDlpClient.swift     Metadaten (--dump-single-json) + Untertitel-Download
    VideoMetadata.swift   Decodable für die yt-dlp-JSON-Ausgabe
    SubtitleParser.swift  WebVTT/SRT/json3 → Segmente → Absätze
    OllamaClient.swift    /api/tags und /api/chat
    Summarizer.swift      Prompts + Map-Reduce für lange Transkripte
    MarkdownBuilder.swift Erzeugt die fertige Notiz
    NoteWriter.swift      Dateiname-Template, Bereinigung, kollisionsfreies Schreiben
  Views/
    MenuBarPanel.swift    Hauptpanel: Eingabe, Modellwahl, Job-Verlauf
    SettingsPane.swift    Einstellungen
Scripts/build_app.sh      Baut und installiert YTScribe.app
```

## Designentscheidungen (bitte beibehalten)

- **Originalsprache, keine Rückübersetzung.** Reihenfolge: Metadaten-Feld `language` →
  vom Kanal hochgeladene Untertitel → automatische Spur. Bei automatischen Spuren wird
  gezielt die `<lang>-orig`-Variante angefragt, weil YouTube sonst übersetzte Captions
  liefert. Logik in `YtDlpClient.resolveLanguage`.
- **Rolling-Caption-Dubletten entfernen.** YouTubes Auto-Untertitel wiederholen die
  Vorzeile in jedem Cue. `SubtitleParser` hält ein Fenster der letzten sechs Zeilen und
  verwirft Wiederholungen. Ohne das ist das Transkript doppelt so lang und unlesbar.
- **Map-Reduce für lange Videos.** Transkripte über `chunkCharacters` werden abschnittsweise
  zusammengefasst und danach zu einer Notiz verdichtet, damit auch kleine Modelle mit
  begrenztem Kontext funktionieren.
- **Nie überschreiben.** `NoteWriter` nummeriert bei Namenskollision durch.
- **Alle Texte in der Oberfläche sind auf Deutsch.** Bitte so weiterführen.

## Konventionen

- Commits als `hieblle <leon@dbrains.academy>`, **nicht** als Claude, und keine
  Co-Authored-By-Zeile.
- Entwicklungsbranch: `claude/youtube-transcript-mac-app-wcuy76`. Nicht auf `main` pushen.
- Commit-Nachrichten auf Deutsch, wie die bestehenden.

## Backlog, nach Priorität

1. **Build zum Laufen bringen** und die App einmal real gegen ein echtes Video testen.
2. **Whisper-Fallback**: Videos ohne Untertitel (kleine Kanäle, Podcasts) scheitern
   aktuell komplett. Audio per yt-dlp ziehen, lokal mit `whisper.cpp` oder `mlx-whisper`
   transkribieren. Größte echte Funktionslücke.
3. **Sprache der Zusammenfassung wählbar** (Originalsprache / Deutsch / Englisch). Aktuell
   antwortet das Modell in der Sprache des Transkripts — der Nutzer will bei englischen
   Videos deutsche Notizen. Kleiner Eingriff in `Summarizer`, großer Alltagsnutzen.
4. **Prompt-Presets** statt eines einzelnen Prompts: Kernpunkte, Kursgliederung mit
   Lernzielen, Übungsfragen, Zitate mit Zeitmarken, Blogpost-Entwurf. Im Panel als
   Dropdown neben der Modellwahl.
5. **Autostart bei Anmeldung** (`SMAppService.mainApp`) plus globaler Hotkey (z. B. ⌥⌘Y).
   Ohne Autostart wird eine Menüleisten-App erfahrungsgemäß nicht dauerhaft genutzt.
6. **Unit-Tests** für `SubtitleParser` (Rolling-Captions, Karaoke-Tags, json3),
   `Summarizer.chunk` und `NoteWriter.sanitize`. Diese Teile hängen nur an Foundation
   und sind gut testbar.
7. **Transkript-Cache + „Neu zusammenfassen"**, damit Modell- und Prompt-Vergleiche
   keinen erneuten Download brauchen.
8. **Duplikat-Erkennung** über `video_id` im Frontmatter statt stiller Durchnummerierung.
9. **Playlists und Kanäle** als Batch (aktuell ist `--no-playlist` fest gesetzt).
10. **Streaming der Zusammenfassung** ins Panel (`stream: true`), damit die Wartezeit bei
    langen Videos sichtbar wird.
11. **Obsidian-Feinschliff**: Öffnen per `obsidian://`, Kanal als Wikilink, optional
    Unterordner pro Kanal, freie Template-Datei.
12. **yt-dlp-Aktualisierung** aus den Einstellungen heraus (403-Fehler kommen von
    veralteten Versionen), Log-Ansicht pro Job, App-Icon.

## Nützliche Befehle

```bash
swift build                        # kompilieren
swift run                          # App direkt starten (ohne Bundle)
./Scripts/build_app.sh             # YTScribe.app nach ./dist bauen
./Scripts/build_app.sh --install --run
```
