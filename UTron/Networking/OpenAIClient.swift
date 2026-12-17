import Foundation

struct OpenAIClient {
    /// Used only until the account catalog has loaded. The UI replaces it
    /// with a model actually returned for the signed-in ChatGPT account.
    static let fallbackModel = "gpt-5-mini"

    private let modelsURL = URL(string: "https://api.openai.com/v1/models")!
    private let responsesURL = URL(string: "https://api.openai.com/v1/responses")!

    func fetchModels(accessToken: String) async throws -> [APIModel] {
        var request = URLRequest(url: modelsURL)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(ModelCatalog.self, from: data).data
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    static func preferredModel(from models: [APIModel]) -> String {
        let preferred = ["gpt-5", "gpt-5-mini", "gpt-4.1", "gpt-4o", "gpt-4o-mini"]
        for candidate in preferred where models.contains(where: { $0.id == candidate }) {
            return candidate
        }
        return models.first?.id ?? fallbackModel
    }

    /// Streams text deltas from the Responses API.
    /// `onDelta` is called on the main actor by the caller-facing wrapper.
    func streamResponse(
        accessToken: String,
        model: String,
        mode: AgentMode,
        history: [ChatMessage],
        onDelta: @MainActor @escaping (String) -> Void
    ) async throws {
        let input = history.suffix(20).map {
            InputMessage(role: $0.role.rawValue, content: $0.text)
        }
        let payload = ResponsesRequest(
            model: model,
            instructions: mode.instructions,
            input: input,
            store: false,
            stream: true
        )

        var request = URLRequest(url: responsesURL)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(payload)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.lines {
                body += line
                if body.count > 2_000 { break }
            }
            throw OpenAIClientError.http(status: http.statusCode, body: body)
        }

        var completed = false
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !json.isEmpty, json != "[DONE]",
                  let data = json.data(using: .utf8),
                  let event = try? JSONDecoder().decode(StreamEvent.self, from: data) else {
                continue
            }

            switch event.type {
            case "response.output_text.delta":
                if let delta = event.delta, !delta.isEmpty {
                    await onDelta(delta)
                }
            case "response.completed":
                completed = true
            case "response.failed", "error":
                let message = event.response?.error?.message
                    ?? event.error?.message
                    ?? "La richiesta è fallita."
                let code = event.response?.error?.code ?? event.error?.code
                throw OpenAIClientError.streamFailed(code: code, message: message)
            default:
                break
            }
        }

        guard completed else {
            throw OpenAIClientError.incompleteStream
        }
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw OpenAIClientError.http(
                status: http.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }
    }

    private struct InputMessage: Encodable {
        let role: String
        let content: String
    }

    private struct ResponsesRequest: Encodable {
        let model: String
        let instructions: String?
        let input: [InputMessage]
        let store: Bool
        let stream: Bool
    }

    private struct StreamEvent: Decodable {
        let type: String
        let delta: String?
        let response: StreamResponse?
        let error: StreamError?
    }

    private struct StreamResponse: Decodable {
        let error: StreamError?
    }

    private struct StreamError: Decodable {
        let code: String?
        let message: String?
    }
}

enum OpenAIClientError: LocalizedError {
    case invalidResponse
    case http(status: Int, body: String)
    case streamFailed(code: String?, message: String)
    case incompleteStream

    var isUnauthorized: Bool {
        if case .http(let status, _) = self { return status == 401 }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Risposta OpenAI non valida."
        case .http(let status, let body):
            let detail = body.isEmpty ? "" : " \(body.prefix(300))"
            return "OpenAI ha risposto HTTP \(status).\(detail)"
        case .streamFailed(let code, let message):
            if let code, !code.isEmpty {
                return "\(message) (\(code))"
            }
            return message
        case .incompleteStream:
            return "Lo streaming si è interrotto prima di response.completed."
        }
    }
}
