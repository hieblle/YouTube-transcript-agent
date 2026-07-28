import Foundation

/// Builds the summary section of the note using a local Ollama model.
/// Long transcripts are summarised chunk by chunk and then merged, so even a
/// small model with a modest context window can handle a two hour video.
struct Summarizer {
    let client: OllamaClient
    let model: String
    let temperature: Double
    let contextWindow: Int
    let chunkCharacters: Int
    let timeout: TimeInterval

    static let defaultSystemPrompt = """
    Du bist ein präziser Analyst, der YouTube-Transkripte zu Notizen verdichtet.
    Antworte immer in der Sprache des Transkripts.
    Erfinde nichts: Nutze ausschließlich Inhalte aus dem Transkript.
    Antworte in sauberem Markdown ohne einleitende Floskeln.
    """

    static let defaultSummaryPrompt = """
    Erstelle aus dem folgenden Transkript eine Notiz mit genau dieser Struktur:

    ### Kurzfassung
    Drei bis fünf Sätze, die das Video auf den Punkt bringen.

    ### Kernpunkte
    - 5 bis 10 Stichpunkte mit den wichtigsten Aussagen und Argumenten.

    ### Highlights
    - 3 bis 6 besonders interessante Momente, Zitate oder überraschende Aussagen.

    ### Learnings
    - 3 bis 7 konkrete, umsetzbare Erkenntnisse.

    ### Offene Fragen
    - Bis zu 3 Punkte, die das Video aufwirft, aber nicht beantwortet. Weglassen, falls es keine gibt.

    Verwende die Überschriften exakt wie oben (Ebene 3).
    """

    /// - Parameter progress: reports the current chunk while working.
    func summarize(
        transcript: String,
        title: String,
        userPrompt: String,
        progress: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let instruction = userPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultSummaryPrompt
            : userPrompt

        let chunks = Self.chunk(transcript, maxCharacters: max(4000, chunkCharacters))

        if chunks.count <= 1 {
            progress("Zusammenfassung wird erzeugt …")
            return try await client.chat(
                model: model,
                system: Self.defaultSystemPrompt,
                user: """
                Video: \(title)

                \(instruction)

                --- TRANSKRIPT ---
                \(transcript)
                """,
                temperature: temperature,
                contextWindow: contextWindow,
                timeout: timeout
            )
        }

        var notes: [String] = []
        for (index, chunk) in chunks.enumerated() {
            progress("Abschnitt \(index + 1)/\(chunks.count) wird analysiert …")
            let partial = try await client.chat(
                model: model,
                system: Self.defaultSystemPrompt,
                user: """
                Video: \(title)
                Das ist Abschnitt \(index + 1) von \(chunks.count) eines längeren Transkripts.

                Fasse NUR diesen Abschnitt in dichten Stichpunkten zusammen (max. 12 Punkte).
                Halte Fakten, Zahlen, Namen und markante Zitate fest. Keine Einleitung, keine Wiederholung der Aufgabe.

                --- ABSCHNITT ---
                \(chunk)
                """,
                temperature: temperature,
                contextWindow: contextWindow,
                timeout: timeout
            )
            notes.append("## Abschnitt \(index + 1)\n\(partial)")
        }

        progress("Zusammenfassung wird zusammengeführt …")
        return try await client.chat(
            model: model,
            system: Self.defaultSystemPrompt,
            user: """
            Video: \(title)

            Unten stehen Notizen zu allen Abschnitten des Videos.

            \(instruction)

            Beziehe dich auf das gesamte Video, nicht auf einzelne Abschnitte, und nenne die Abschnittsnummern nicht.

            --- NOTIZEN ---
            \(notes.joined(separator: "\n\n"))
            """,
            temperature: temperature,
            contextWindow: contextWindow,
            timeout: timeout
        )
    }

    /// Splits on paragraph boundaries so no sentence is cut in half.
    static func chunk(_ text: String, maxCharacters: Int) -> [String] {
        guard text.count > maxCharacters else { return [text] }

        var chunks: [String] = []
        var current = ""
        for paragraph in text.components(separatedBy: "\n\n") {
            if current.isEmpty {
                current = paragraph
            } else if current.count + paragraph.count + 2 <= maxCharacters {
                current += "\n\n" + paragraph
            } else {
                chunks.append(current)
                current = paragraph
            }

            // A single paragraph larger than the limit gets split hard.
            while current.count > maxCharacters {
                let cutIndex = current.index(current.startIndex, offsetBy: maxCharacters)
                chunks.append(String(current[current.startIndex..<cutIndex]))
                current = String(current[cutIndex...])
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
