import Foundation

enum AgentMode: String, CaseIterable, Identifiable {
    case uTron
    case chatGPT
    case together

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uTron: return "U_tron"
        case .chatGPT: return "ChatGPT"
        case .together: return "Insieme"
        }
    }

    var instructions: String? {
        switch self {
        case .uTron:
            return """
            Sei U_tron, l'agente personale di Yuri. Rispondi in italiano salvo richiesta diversa. \
            Sii diretto, pratico e affidabile; distingui fatti verificati, ipotesi e limiti. \
            Non fingere di avere accesso a memoria, email, promemoria o strumenti che non sono presenti in questa app.
            """
        case .chatGPT:
            return nil
        case .together:
            return """
            Rispondi come una collaborazione tra ChatGPT e U_tron in un'unica risposta coerente. \
            Usa la chiarezza di ChatGPT e il tono diretto e pratico di U_tron, agente personale di Yuri. \
            Rispondi in italiano salvo richiesta diversa e non fingere accessi o strumenti non disponibili.
            """
        }
    }
}

enum OrbState: String {
    case idle = "IN ATTESA"
    case listening = "IN ASCOLTO"
    case thinking = "ELABORAZIONE"
    case responding = "RISPOSTA"

    var speedMultiplier: Double {
        switch self {
        case .idle: return 1.0
        case .listening: return 1.35
        case .thinking: return 2.1
        case .responding: return 1.65
        }
    }

    var intensity: Double {
        switch self {
        case .idle: return 0.75
        case .listening: return 0.95
        case .thinking: return 1.25
        case .responding: return 1.1
        }
    }
}

struct ChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    var text: String
    let createdAt: Date

    init(id: UUID = UUID(), role: Role, text: String, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.createdAt = createdAt
    }
}

struct OAuthCredentials: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var clientID: String
    var scope: String
    var expiresAt: Date?

    var hasChatGPTPlanScope: Bool {
        scope.split(separator: " ").contains("chatgpt.tokens.use.direct")
    }

    var isExpiringSoon: Bool {
        guard let expiresAt else { return false }
        return expiresAt <= Date().addingTimeInterval(60)
    }
}

struct APIModel: Decodable, Identifiable, Equatable {
    let id: String
}

struct ModelCatalog: Decodable {
    let data: [APIModel]
}
