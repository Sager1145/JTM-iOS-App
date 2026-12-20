#if DEBUG
import Foundation
import Network
import RailPresentation
import os

/// The direct localhost control server (Phase AC): any tool on this Mac can
/// drive the running DEBUG app over HTTP — no file polling, no launch env.
///
/// - Binds **127.0.0.1 only** (`NWListener` on a loopback endpoint), so it is
///   unreachable from any other machine.
/// - Preferred port is `AppControl.httpDefaultPort` (28765); when taken it
///   retries on an ephemeral port and reports the real port through
///   `onReady` (the host records it in `ready.json`).
/// - Every request needs `X-RailControl-Token: <per-launch token>`; the token
///   lives in `ready.json` beside the port, the same trust boundary as the
///   container files the file transport uses.
/// - Endpoints: `GET /health`, `GET /telemetry`, `GET /state`, `POST /command`, `GET /screenshot`.
///   `/command` runs through the host's existing queue and dispatcher (the
///   shared-store guard included); this type only moves bytes.
///
/// The wire handling is deliberately minimal HTTP/1.1: one request per
/// connection, `Content-Length` bodies (no chunked requests). curl and the
/// Python CLI both speak that; the responses close the connection.
final class AppControlHTTPServer: @unchecked Sendable {
    typealias CommandHandler = @Sendable (AppControlRequest) async -> AppControlResult
    typealias ScreenshotHandler = @Sendable () async throws -> Data
    typealias ReadyHandler = @Sendable (Int) -> Void

    private let token: String
    private let commandHandler: CommandHandler
    private let screenshotHandler: ScreenshotHandler
    private let onReady: ReadyHandler
    private let queue = DispatchQueue(label: "railmap.app-control.http")
    private let log = Logger(subsystem: RailSignpost.subsystem, category: "app-control-http")
    private var listener: NWListener?
    private var retriedEphemeral = false

    init(token: String, command: @escaping CommandHandler,
         screenshot: @escaping ScreenshotHandler, onReady: @escaping ReadyHandler) {
        self.token = token
        self.commandHandler = command
        self.screenshotHandler = screenshot
        self.onReady = onReady
    }

    func start(preferredPort: Int) {
        queue.async { [weak self] in self?.listen(portValue: preferredPort) }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
        }
    }

    private func listen(portValue: Int) {
        // `NWEndpoint.Port(rawValue:)` is failable and rejects 0; `.any` is
        // the ephemeral spelling. (`NWListener(using:on:)` alone would bind
        // the wildcard, so the local endpoint is pinned to loopback.)
        let port: NWEndpoint.Port = portValue == 0 ? NWEndpoint.Port.any
            : NWEndpoint.Port(rawValue: UInt16(clamping: portValue)) ?? NWEndpoint.Port.any
        do {
            let parameters = NWParameters(tls: nil)
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: port)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    if let actual = listener.port?.rawValue {
                        self.log.notice("app-control HTTP listening on 127.0.0.1:\(actual, privacy: .public)")
                        self.onReady(Int(actual))
                    }
                case .failed(let error):
                    self.log.error("app-control HTTP listen failed: \(error.localizedDescription, privacy: .public)")
                    listener.cancel()
                    if portValue != 0, !self.retriedEphemeral {
                        self.retriedEphemeral = true
                        self.listen(portValue: 0)
                    }
                default: break
                }
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            log.error("app-control HTTP listener refused: \(error.localizedDescription, privacy: .public)")
            if portValue != 0, !retriedEphemeral {
                retriedEphemeral = true
                listen(portValue: 0)
            }
        }
    }

    // MARK: connection handling

    /// Mutable receive buffer handed to the (sendable) receive completion;
    /// touched only on this server's serial queue.
    private final class BufferBox: @unchecked Sendable { var data = Data() }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        let buffer = BufferBox()
        @Sendable func receiveMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
                guard let self else { connection.cancel(); return }
                if let data, !data.isEmpty { buffer.data.append(data) }
                if let request = Self.parse(buffer.data) {
                    self.respond(to: request, on: connection)
                    return
                }
                if error != nil || isComplete || buffer.data.count > (1 << 21) {
                    self.send(self.errorResponse(400, "malformed or oversized HTTP request"), on: connection)
                    return
                }
                receiveMore()
            }
        }
        receiveMore()
    }

    private struct HTTPRequest {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    /// A complete request (headers plus the `Content-Length` body) or nil
    /// while the rest is still on its way.
    private static func parse(_ buffer: Data) -> HTTPRequest? {
        guard let separator = buffer.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) else { return nil }
        guard let head = String(data: buffer[..<separator.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        let bodyStart = separator.upperBound
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard buffer.count >= bodyStart + length else { return nil }
        return HTTPRequest(
            method: String(parts[0]).uppercased(), path: String(parts[1]), headers: headers,
            body: buffer[bodyStart..<(bodyStart + length)])
    }

    // MARK: routing

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        guard Self.constantTimeEqual(request.headers[AppControl.httpTokenHeader.lowercased()] ?? "", token) else {
            send(errorResponse(401, "missing or wrong \(AppControl.httpTokenHeader)"), on: connection)
            return
        }
        let commandHandler = self.commandHandler
        let screenshotHandler = self.screenshotHandler
        Task {
            let (status, contentType, body): (Int, String, Data)
            switch (request.method, Self.route(request.path)) {
            case ("GET", "health"):
                (status, contentType, body) = (200, "application/json", Self.json(["ok": true]))
            case ("GET", "telemetry"):
                // Read the ring directly, even while a long command owns the main actor.
                let query = URLComponents(string: request.path)?.queryItems
                let after = query?.first { $0.name == "after" }?.value.flatMap(Int.init) ?? 0
                let snapshot = RailTrace.snapshot(after: after)
                do {
                    (status, contentType, body) = (200, "application/json", try JSONEncoder().encode(snapshot))
                } catch {
                    (status, contentType, body) = (500, "application/json", Self.json(["error": "trace encoding failed"]))
                }
            case ("GET", "state"):
                let trips = request.path.contains("trips=true")
                let result = await commandHandler(AppControlRequest(
                    id: Self.generatedID("state"), command: "state",
                    args: trips ? [:] : ["trips": .bool(false)]))
                (status, contentType, body) = (Self.httpStatus(result.status), "application/json", Self.encode(result))
            case ("POST", "command"):
                switch Self.commandRequest(request.body) {
                case .success(let appRequest):
                    let result = await commandHandler(appRequest)
                    (status, contentType, body) = (Self.httpStatus(result.status), "application/json", Self.encode(result))
                case .failure(let error):
                    (status, contentType, body) = (400, "application/json", Self.json(["error": error.message]))
                }
            case ("GET", "screenshot"):
                do {
                    let png = try await screenshotHandler()
                    (status, contentType, body) = (200, "image/png", png)
                } catch {
                    (status, contentType, body) = (500, "application/json", Self.json(["error": String(describing: error)]))
                }
            default:
                (status, contentType, body) = (404, "application/json", Self.json([
                    "error": "no such route", "routes": ["GET /health", "GET /telemetry", "GET /state", "POST /command", "GET /screenshot"],
                ]))
            }
            self.send(Self.response(status: status, contentType: contentType, body: body), on: connection)
        }
    }

    private static func route(_ path: String) -> String {
        String(path.split(separator: "?").first ?? "").drop(while: { $0 == "/" }).split(separator: "/").first.map(String.init) ?? ""
    }

    private struct BodyError: Error { var message: String }

    private static func commandRequest(_ body: Data) -> Result<AppControlRequest, BodyError> {
        struct Payload: Decodable {
            var id: String?
            var command: String
            var args: [String: AppControlJSON]?
        }
        do {
            let payload = try JSONDecoder().decode(Payload.self, from: body)
            let id = payload.id.flatMap { AppControl.isValidRequestID($0) ? $0 : nil } ?? generatedID("http")
            return .success(AppControlRequest(id: id, command: payload.command, args: payload.args ?? [:]))
        } catch {
            return .failure(BodyError(message: "POST /command body must be {id?, command, args?}: \(error.localizedDescription)"))
        }
    }

    static func generatedID(_ prefix: String) -> String {
        "\(prefix)-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(6))"
    }

    private static func httpStatus(_ status: AppControlResult.Status) -> Int {
        switch status {
        case .ok: 200
        case .running: 202
        case .rejected: 400
        case .timeout: 504
        case .failed: 500
        }
    }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    private static func encode(_ result: AppControlResult) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(result)) ?? Data("{}".utf8)
    }

    private func errorResponse(_ status: Int, _ message: String) -> Data {
        Self.response(status: status, contentType: "application/json", body: Self.json(["error": message]))
    }

    private static func response(status: Int, contentType: String, body: Data) -> Data {
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized",
                      404: "Not Found", 500: "Internal Server Error", 504: "Gateway Timeout"][status] ?? "OK"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var data = Data(head.utf8)
        data.append(body)
        return data
    }

    private func send(_ data: Data, on connection: NWConnection) {
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// Length-first comparison so a wrong token learns nothing from timing;
    /// a DEBUG loopback nicety, not a security boundary beyond the token.
    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        var diff = a.count ^ b.count
        for index in 0..<max(a.count, b.count) {
            diff |= Int(index < a.count ? a[index] : 0) ^ Int(index < b.count ? b[index] : 0)
        }
        return diff == 0
    }
}
#endif
