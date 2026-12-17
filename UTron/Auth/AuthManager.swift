import Foundation

struct SafariPresentation: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var credentials: OAuthCredentials?
    @Published private(set) var isAuthenticating = false
    @Published var safariPresentation: SafariPresentation?
    @Published var errorMessage: String?
    @Published private(set) var statusMessage = "Non collegato"

    private enum KeychainAccount {
        static let credentials = "oauth-credentials"
        static let hostID = "agent-host-id"
        static let issuedClientID = "issued-client-id"
    }

    private struct PendingAuthorization {
        let state: String
        let nonce: String
        let codeVerifier: String
        let redirectURI: String
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let idToken: String?
        let scope: String?
        let expiresIn: TimeInterval?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case idToken = "id_token"
            case scope
            case expiresIn = "expires_in"
        }
    }

    private let authorizeURL = URL(string: "https://auth.openai.com/api/accounts/authorize")!
    private let tokenURL = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
    private let resource = "https://api.openai.com/v1"
    private let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"

    private let loopbackServer = LoopbackServer()
    private var pending: PendingAuthorization?
    private let hostID: String

    init() {
        if let stored = KeychainStore.load(String.self, account: KeychainAccount.hostID) {
            hostID = stored
        } else {
            let generated = "urn:uuid:\(UUID().uuidString.lowercased())"
            hostID = generated
            try? KeychainStore.save(generated, account: KeychainAccount.hostID)
        }

        credentials = KeychainStore.load(OAuthCredentials.self, account: KeychainAccount.credentials)
        if credentials?.hasChatGPTPlanScope == true {
            statusMessage = "ChatGPT Plus collegato"
        }
    }

    var isConnected: Bool {
        credentials?.hasChatGPTPlanScope == true
    }

    func beginSignIn() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        errorMessage = nil
        statusMessage = "Preparazione accesso…"

        do {
            let verifier = try PKCE.makeVerifier()
            let state = UUID().uuidString
            let nonce = UUID().uuidString

            // Start listening before presenting Safari. The app process stays
            // active behind SFSafariViewController, which is essential here.
            let port = try await loopbackServer.start { [weak self] query in
                Task { @MainActor in
                    await self?.handleCallback(query)
                }
            }
            let redirectURI = "http://127.0.0.1:\(port)/auth/callback"
            pending = PendingAuthorization(
                state: state,
                nonce: nonce,
                codeVerifier: verifier,
                redirectURI: redirectURI
            )

            let savedClientID = KeychainStore.load(String.self, account: KeychainAccount.issuedClientID)
            var queryItems = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: savedClientID ?? "dynamic_agent_client"),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "scope", value: scopes),
                URLQueryItem(name: "resource", value: resource),
                URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "nonce", value: nonce),
                URLQueryItem(name: "ext_agent_host_id", value: hostID)
            ]
            if savedClientID == nil {
                queryItems.append(URLQueryItem(name: "agent_name_hint", value: "U_tron"))
            }

            var components = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
            components.queryItems = queryItems
            guard let url = components.url else { throw AuthError.invalidAuthorizationURL }

            statusMessage = "Completa l'accesso a ChatGPT"
            safariPresentation = SafariPresentation(url: url)
        } catch {
            fail(error)
        }
    }

    func cancelSignIn() {
        guard isAuthenticating else { return }
        loopbackServer.stop()
        pending = nil
        safariPresentation = nil
        isAuthenticating = false
        statusMessage = isConnected ? "ChatGPT Plus collegato" : "Non collegato"
    }

    func signOut() {
        KeychainStore.delete(account: KeychainAccount.credentials)
        credentials = nil
        statusMessage = "Non collegato"
        errorMessage = nil
    }

    func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        guard let current = credentials else { throw AuthError.notConnected }
        if forceRefresh || current.isExpiringSoon {
            return try await refreshAccessToken().accessToken
        }
        return current.accessToken
    }

    @discardableResult
    func refreshAccessToken() async throws -> OAuthCredentials {
        guard let current = credentials else { throw AuthError.notConnected }
        guard let refreshToken = current.refreshToken, !refreshToken.isEmpty else {
            throw AuthError.missingRefreshToken
        }

        let response = try await postTokenForm([
            "grant_type": "refresh_token",
            "client_id": current.clientID,
            "refresh_token": refreshToken,
            "resource": resource
        ])

        let scope = response.scope ?? current.scope
        guard scope.split(separator: " ").contains("chatgpt.tokens.use.direct") else {
            throw AuthError.planScopeMissing
        }

        let updated = OAuthCredentials(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken ?? current.refreshToken,
            idToken: response.idToken ?? current.idToken,
            clientID: current.clientID,
            scope: scope,
            expiresAt: response.expiresIn.map { Date().addingTimeInterval($0) }
        )
        try KeychainStore.save(updated, account: KeychainAccount.credentials)
        credentials = updated
        statusMessage = "ChatGPT Plus collegato"
        return updated
    }

    private func handleCallback(_ query: [String: String]) async {
        safariPresentation = nil
        loopbackServer.stop()

        guard let pending else {
            fail(AuthError.missingPendingAuthorization)
            return
        }
        self.pending = nil

        do {
            if let error = query["error"], !error.isEmpty {
                let description = query["error_description"] ?? error
                throw AuthError.authorizationFailed(description)
            }
            guard query["state"] == pending.state else {
                throw AuthError.stateMismatch
            }
            guard let code = query["code"], !code.isEmpty else {
                throw AuthError.missingAuthorizationCode
            }

            let savedClientID = KeychainStore.load(String.self, account: KeychainAccount.issuedClientID)
            guard let issuedClientID = query["client_id"] ?? savedClientID,
                  !issuedClientID.isEmpty else {
                throw AuthError.missingIssuedClientID
            }

            statusMessage = "Verifica accesso…"
            let response = try await postTokenForm([
                "grant_type": "authorization_code",
                "client_id": issuedClientID,
                "code": code,
                "code_verifier": pending.codeVerifier,
                "redirect_uri": pending.redirectURI,
                "resource": resource
            ])

            let scope = response.scope ?? ""
            guard scope.split(separator: " ").contains("chatgpt.tokens.use.direct") else {
                throw AuthError.planScopeMissing
            }

            if let idToken = response.idToken {
                try IDTokenValidator.validateClaims(
                    idToken: idToken,
                    expectedAudience: issuedClientID,
                    expectedNonce: pending.nonce
                )
            }

            let newCredentials = OAuthCredentials(
                accessToken: response.accessToken,
                refreshToken: response.refreshToken,
                idToken: response.idToken,
                clientID: issuedClientID,
                scope: scope,
                expiresAt: response.expiresIn.map { Date().addingTimeInterval($0) }
            )
            try KeychainStore.save(newCredentials, account: KeychainAccount.credentials)
            try KeychainStore.save(issuedClientID, account: KeychainAccount.issuedClientID)
            credentials = newCredentials
            isAuthenticating = false
            statusMessage = "ChatGPT Plus collegato"
        } catch {
            fail(error)
        }
    }

    private func postTokenForm(_ fields: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formURLEncoded(fields)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.invalidTokenResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AuthError.tokenEndpointFailed(
                status: http.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func fail(_ error: Error) {
        loopbackServer.stop()
        pending = nil
        safariPresentation = nil
        isAuthenticating = false
        errorMessage = error.localizedDescription
        statusMessage = isConnected ? "ChatGPT Plus collegato" : "Non collegato"
    }

    private static func formURLEncoded(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let body = fields
            .sorted { $0.key < $1.key }
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }
}

enum AuthError: LocalizedError {
    case invalidAuthorizationURL
    case missingPendingAuthorization
    case authorizationFailed(String)
    case stateMismatch
    case missingAuthorizationCode
    case missingIssuedClientID
    case planScopeMissing
    case invalidTokenResponse
    case tokenEndpointFailed(status: Int, body: String)
    case notConnected
    case missingRefreshToken

    var errorDescription: String? {
        switch self {
        case .invalidAuthorizationURL:
            return "URL di accesso non valido."
        case .missingPendingAuthorization:
            return "Sessione di accesso non trovata. Riprova."
        case .authorizationFailed(let description):
            return "Accesso non completato: \(description)"
        case .stateMismatch:
            return "Verifica state fallita. Accesso annullato per sicurezza."
        case .missingAuthorizationCode:
            return "Callback senza codice di autorizzazione."
        case .missingIssuedClientID:
            return "Callback senza client_id emesso da OpenAI."
        case .planScopeMissing:
            return "OpenAI non ha concesso il permesso chatgpt.tokens.use.direct: il piano Plus non può essere usato da questa app."
        case .invalidTokenResponse:
            return "Risposta token non valida."
        case .tokenEndpointFailed(let status, let body):
            let detail = body.isEmpty ? "" : " \(body.prefix(240))"
            return "Scambio token fallito (HTTP \(status)).\(detail)"
        case .notConnected:
            return "Collega prima il tuo account ChatGPT Plus."
        case .missingRefreshToken:
            return "Sessione scaduta e refresh token assente. Accedi di nuovo."
        }
    }
}
