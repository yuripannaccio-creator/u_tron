import Foundation
import Network

/// One-shot HTTP listener bound only to 127.0.0.1.
///
/// It exists to capture the OAuth loopback redirect while the app process is
/// active and SFSafariViewController is presented. This is the main iOS
/// behaviour that still has to be proven on Yuri's physical iPhone.
final class LoopbackServer {
    typealias Callback = ([String: String]) -> Void

    private let queue = DispatchQueue(label: "com.yuripannaccio.utron.loopback")
    private var listener: NWListener?
    private var startContinuation: CheckedContinuation<UInt16, Error>?
    private var callback: Callback?

    func start(preferredPort: UInt16 = 1455, callback: @escaping Callback) async throws -> UInt16 {
        self.callback = callback
        do {
            return try await startListener(port: preferredPort)
        } catch {
            // The registered redirect URI may use a different loopback port.
            // Port 0 asks iOS for a currently free port; path stays fixed.
            return try await startListener(port: 0)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        callback = nil
        if let continuation = startContinuation {
            startContinuation = nil
            continuation.resume(throwing: LoopbackError.cancelled)
        }
    }

    private func startListener(port: UInt16) async throws -> UInt16 {
        stopListenerOnly()

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(rawValue: port) ?? .any
        )

        let listener = try NWListener(using: parameters)
        self.listener = listener

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }

        return try await withCheckedThrowingContinuation { continuation in
            startContinuation = continuation
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    guard let continuation = self.startContinuation else { return }
                    self.startContinuation = nil
                    if let actualPort = listener.port?.rawValue {
                        continuation.resume(returning: actualPort)
                    } else {
                        continuation.resume(throwing: LoopbackError.missingPort)
                    }
                case .failed(let error):
                    guard let continuation = self.startContinuation else { return }
                    self.startContinuation = nil
                    continuation.resume(throwing: error)
                case .cancelled:
                    guard let continuation = self.startContinuation else { return }
                    self.startContinuation = nil
                    continuation.resume(throwing: LoopbackError.cancelled)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    private func stopListenerOnly() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }

            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let query = Self.parseCallbackQuery(from: request)
            let isCallback = query != nil

            let body = isCallback
                ? "<!doctype html><html lang=\"it\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>U_tron</title><body style=\"background:#050505;color:#fff;font-family:-apple-system,sans-serif;text-align:center;padding:48px 24px\"><h1 style=\"color:#ff2020\">U_TRON</h1><p>Accesso ricevuto. Puoi tornare all'app.</p></body></html>"
                : "<!doctype html><html lang=\"it\"><meta charset=\"utf-8\"><title>U_tron</title><body>Callback non valida.</body></html>"
            let status = isCallback ? "200 OK" : "400 Bad Request"
            let response = """
            HTTP/1.1 \(status)\r
            Content-Type: text/html; charset=utf-8\r
            Content-Length: \(body.utf8.count)\r
            Connection: close\r
            Cache-Control: no-store\r
            \r
            \(body)
            """

            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
                if let query {
                    self.callback?(query)
                }
            })
        }
    }

    private static func parseCallbackQuery(from request: String) -> [String: String]? {
        guard let firstLine = request.split(separator: "\r\n", maxSplits: 1).first else {
            return nil
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else { return nil }

        let target = String(parts[1])
        guard let components = URLComponents(string: "http://127.0.0.1\(target)"),
              components.path == "/auth/callback" else {
            return nil
        }

        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        return query
    }
}

enum LoopbackError: LocalizedError {
    case missingPort
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingPort:
            return "Porta loopback non disponibile."
        case .cancelled:
            return "Ascolto callback annullato."
        }
    }
}
