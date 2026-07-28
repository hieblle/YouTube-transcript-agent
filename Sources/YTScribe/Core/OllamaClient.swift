import Foundation

enum OllamaError: LocalizedError {
    case unreachable(String)
    case badResponse(Int, String)
    case emptyAnswer

    var errorDescription: String? {
        switch self {
        case .unreachable(let host):
            return "Ollama ist unter \(host) nicht erreichbar. Läuft `ollama serve`?"
        case .badResponse(let code, let body):
            return "Ollama antwortete mit HTTP \(code). \(String(body.prefix(200)))"
        case .emptyAnswer:
            return "Ollama hat keine Zusammenfassung zurückgegeben."
        }
    }
}

struct OllamaModel: Identifiable, Hashable {
    let name: String
    let sizeBytes: Int64?
    var id: String { name }

    var displayName: String {
        guard let sizeBytes else { return name }
        let gigabytes = Double(sizeBytes) / 1_000_000_000
        return String(format: "%@ (%.1f GB)", name, gigabytes)
    }
}

/// Minimal client for a locally running Ollama instance.
struct OllamaClient {
    let baseURL: URL

    init(host: String) {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        let normalized = trimmed.isEmpty ? "http://127.0.0.1:11434" : trimmed
        self.baseURL = URL(string: normalized) ?? URL(string: "http://127.0.0.1:11434")!
    }

    // MARK: - Models

    func availableModels() async throws -> [OllamaModel] {
        let url = baseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: url)
        request.timeoutInterval = 10

        let received: (Data, URLResponse)
        do {
            received = try await URLSession.shared.data(for: request)
        } catch {
            throw OllamaError.unreachable(baseURL.absoluteString)
        }
        let (data, response) = received
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw OllamaError.badResponse(code, String(data: data, encoding: .utf8) ?? "")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }

        return models.compactMap { entry in
            guard let name = (entry["name"] as? String) ?? (entry["model"] as? String) else { return nil }
            let size = (entry["size"] as? NSNumber)?.int64Value
            return OllamaModel(name: name, sizeBytes: size)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Generation

    private struct ChatRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        struct Options: Encodable {
            let temperature: Double
            let num_ctx: Int
        }
        let model: String
        let messages: [Message]
        let stream: Bool
        let options: Options
    }

    private struct ChatResponse: Decodable {
        struct Message: Decodable { let content: String }
        let message: Message?
    }

    func chat(
        model: String,
        system: String,
        user: String,
        temperature: Double,
        contextWindow: Int,
        timeout: TimeInterval
    ) async throws -> String {
        let url = baseURL.appendingPathComponent("api/chat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = timeout

        let payload = ChatRequest(
            model: model,
            messages: [
                .init(role: "system", content: system),
                .init(role: "user", content: user)
            ],
            stream: false,
            options: .init(temperature: temperature, num_ctx: contextWindow)
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration)

        let received: (Data, URLResponse)
        do {
            received = try await session.data(for: request)
        } catch {
            throw OllamaError.unreachable(baseURL.absoluteString)
        }
        let (data, response) = received
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw OllamaError.badResponse(code, String(data: data, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        let content = decoded.message?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { throw OllamaError.emptyAnswer }
        return content
    }
}
