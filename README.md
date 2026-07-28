# YTScribe

Eine kleine macOS-App, die dauerhaft in der Menüleiste sitzt: YouTube-Link einfügen →
Transkript in der Originalsprache herunterladen → als sauber strukturierte Markdown-Notiz
im Wunschordner ablegen. Auf Wunsch erzeugt ein lokales Ollama-Modell (z. B. `gemma3`,
`qwen3`, `llama3.1`) direkt eine Zusammenfassung mit Kernpunkten, Highlights und Learnings.

Kein Cloud-Dienst, kein API-Key: `yt-dlp` und Ollama laufen beide lokal.

## Features

- **Menüleisten-App** ohne Dock-Icon und ohne Fenster-Ballast (`LSUIElement`)
- **Link einfügen und fertig** – der Link aus der Zwischenablage wird beim Öffnen
  automatisch übernommen; mehrere Links auf einmal werden nacheinander abgearbeitet
- **Originalsprache zuerst**: erst die vom Kanal hochgeladenen Untertitel, sonst die
  automatische Spur in der Originalsprache (`*-orig`), keine Rückübersetzungen
- **Saubere Markdown-Datei** mit YAML-Frontmatter, Info-Callout, Kapitelliste,
  klickbaren Zeitmarken und in Absätze gegliedertem Transkript – Obsidian-tauglich
- **Lokale Zusammenfassung** über Ollama, inklusive Map-Reduce für lange Videos
- **Konfigurierbar**: Zielordner, Dateiname-Template, Tags, Prompt, Modell, Temperatur,
  Kontextfenster, Sprache, Cookies-aus-Browser

## Voraussetzungen

| Was | Wozu | Installation |
| --- | --- | --- |
| macOS 13 Ventura oder neuer | `MenuBarExtra` | – |
| Xcode Command Line Tools | Swift-Compiler | `xcode-select --install` |
| `yt-dlp` | Download der Untertitel | `brew install yt-dlp` |
| Ollama (optional) | Zusammenfassungen | `brew install ollama` + `ollama serve` |

Modell laden, z. B.:

```bash
ollama pull gemma3:12b
```

## Bauen und installieren

```bash
git clone https://github.com/hieblle/YouTube-transcript-agent.git
cd YouTube-transcript-agent
./Scripts/build_app.sh --install --run
```

Das Skript baut ein Release-Binary (nach Möglichkeit universal für Apple Silicon und
Intel), packt es in `YTScribe.app`, signiert ad-hoc, kopiert nach `/Applications` und
startet die App. Ohne Optionen landet das Bundle nur in `./dist`.

Zum Entwickeln reicht:

```bash
swift run
```

Danach erscheint rechts oben in der Menüleiste ein Sprechblasen-Symbol.

> Beim ersten Start fragt macOS eventuell nach der Erlaubnis, auf den gewählten Ordner
> zuzugreifen. Da die App ad-hoc signiert ist, kann Gatekeeper beim ersten Öffnen meckern:
> Rechtsklick auf die App → „Öffnen" → bestätigen.

## Bedienung

1. Auf das Menüleisten-Symbol klicken – ein bereits kopierter YouTube-Link steht schon im Feld.
2. Optional „Zusammenfassung mit lokalem Modell" aktivieren und Modell wählen.
3. **Transkript holen** (oder ⌘↩).
4. Der Verlauf zeigt den Fortschritt; fertige Notizen lassen sich direkt im Finder zeigen
   oder öffnen.

Unterstützte Eingaben: normale Video-Links, `youtu.be`-Kurzlinks, Shorts, Live-Links und
nackte Video-IDs. Mehrere Links durch Zeilenumbruch oder Leerzeichen trennen.

## Aufbau der erzeugten Notiz

```markdown
---
title: "Wie ich meine Notizen organisiere"
source: https://www.youtube.com/watch?v=xxxxxxxxxxx
channel: "Beispielkanal"
channel_url: https://www.youtube.com/@beispiel
video_id: xxxxxxxxxxx
duration: "18:42"
published: 2025-11-03
language: de
transcript_source: auto
created: 2026-07-28
tags:
  - youtube
  - transkript
---

# Wie ich meine Notizen organisiere

> [!info] Video
> **Kanal:** [Beispielkanal](…) · **Dauer:** 18:42 · **Veröffentlicht:** 2025-11-03 · **Sprache:** de (auto)
> **Link:** …

## Zusammenfassung

### Kurzfassung
### Kernpunkte
### Highlights
### Learnings
### Offene Fragen

## Kapitel

- [00:00](…) Intro

## Transkript

**[00:12](…)**

Absatzweise gegliederter Text mit klickbaren Zeitmarken …
```

Frontmatter, Zeitmarken, Kapitel, Thumbnail und Beschreibung lassen sich einzeln
abschalten. Die Zeitmarken sind Links, die im Browser an der richtigen Stelle starten.

## Einstellungen im Detail

**Ablage** – Zielordner (z. B. direkt ein Obsidian-Vault), Dateiname-Template mit den
Platzhaltern `{date}`, `{title}`, `{channel}`, `{id}` und zusätzliche Tags fürs Frontmatter.
Bestehende Dateien werden nie überschrieben, sondern durchnummeriert.

**Download** – Pfad zu `yt-dlp` (leer = automatisch suchen, inkl. Homebrew-Pfaden und
Login-Shell), feste Sprache statt Originalsprache und `--cookies-from-browser` für
Videos mit Altersfreigabe oder Login.

**Ollama** – Host, Modell (wird live von `/api/tags` geladen), Temperatur, Kontextfenster,
Abschnittsgröße und ein frei editierbarer Prompt. Transkripte, die größer als die
Abschnittsgröße sind, werden stückweise analysiert und anschließend zu einer Notiz
zusammengeführt – so kommen auch kleine Modelle mit zweistündigen Videos klar.

**Verhalten** – Zwischenablage beim Öffnen übernehmen, nach dem Speichern im Finder
zeigen bzw. die Notiz öffnen.

## Fehlerbehebung

| Meldung | Ursache / Lösung |
| --- | --- |
| „yt-dlp nicht gefunden" | `brew install yt-dlp`, oder den Pfad aus `which yt-dlp` in die Einstellungen eintragen |
| „Keine Untertitel in der gewünschten Sprache" | Sprachfeld leeren (Originalsprache) oder einen der angezeigten Codes eintragen |
| „Ollama ist nicht erreichbar" | `ollama serve` starten, Host prüfen |
| Download bricht mit HTTP 403 ab | `yt-dlp` aktualisieren (`brew upgrade yt-dlp`), ggf. Cookies-Browser setzen |

## Projektstruktur

```
Sources/YTScribe/
  App/      Einstiegspunkt, Einstellungen, Job-Warteschlange
  Core/     yt-dlp, Untertitel-Parser, Ollama, Markdown, Dateiablage
  Views/    Menüleisten-Panel und Einstellungen
Scripts/build_app.sh   Baut YTScribe.app
```
