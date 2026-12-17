import Foundation

/// Reasonable local claim checks for the technical proof.
///
/// TODO(security): complete cryptographic signature validation against
/// OpenAI's JWKS before treating the ID token as a fully verified identity
/// assertion. This type deliberately does not claim to verify the signature.
/// The access token is still obtained directly from OpenAI over HTTPS and is
/// the credential used for inference; no identity decision in this prototype
/// depends solely on unverified ID-token claims.
enum IDTokenValidator {
    static func validateClaims(
        idToken: String,
        expectedAudience: String,
        expectedNonce: String
    ) throws {
        let parts = idToken.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let payloadData = Data(base64URLString: String(parts[1])),
              let claims = try? JSONDecoder().decode(Claims.self, from: payloadData) else {
            throw IDTokenError.malformed
        }

        guard let issuer = claims.iss,
              let issuerURL = URL(string: issuer),
              issuerURL.scheme == "https",
              issuerURL.host == "auth.openai.com" else {
            throw IDTokenError.invalidIssuer
        }

        let acceptedAudiences = [expectedAudience, "dynamic_agent_client"]
        guard claims.aud.values.contains(where: acceptedAudiences.contains) else {
            throw IDTokenError.invalidAudience
        }

        guard let expiration = claims.exp,
              Date(timeIntervalSince1970: expiration) > Date() else {
            throw IDTokenError.expired
        }

        guard claims.nonce == expectedNonce else {
            throw IDTokenError.invalidNonce
        }
    }

    private struct Claims: Decodable {
        let iss: String?
        let aud: Audience
        let exp: TimeInterval?
        let nonce: String?
    }

    private struct Audience: Decodable {
        let values: [String]

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(String.self) {
                values = [value]
            } else {
                values = try container.decode([String].self)
            }
        }
    }
}

enum IDTokenError: LocalizedError {
    case malformed
    case invalidIssuer
    case invalidAudience
    case expired
    case invalidNonce

    var errorDescription: String? {
        switch self {
        case .malformed:
            return "ID token non leggibile."
        case .invalidIssuer:
            return "Issuer dell'ID token non valido."
        case .invalidAudience:
            return "Audience dell'ID token non valida."
        case .expired:
            return "ID token scaduto."
        case .invalidNonce:
            return "Nonce dell'ID token non valido."
        }
    }
}
