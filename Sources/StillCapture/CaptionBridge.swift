#if os(macOS)
import Foundation
import Network
import StillCore

public struct ExtensionReport: Codable, Equatable, Sendable {
    public let inMeeting: Bool
    public let title: String?
    public let rows: [CaptionRow]

    public init(inMeeting: Bool, title: String?, rows: [CaptionRow]) {
        self.inMeeting = inMeeting
        self.title = title
        self.rows = rows
    }
}

public final class CaptionBridge: @unchecked Sendable {
    public static let port: UInt16 = 47_311
    public static let extensionOrigin = "chrome-extension://hfenkeocbjebaodehnmnohbfnojkifbc"
    static let freshness: TimeInterval = 5

    private let queue = DispatchQueue(label: "still.caption-bridge")
    private var listener: NWListener?
    private var latest: (report: ExtensionReport, at: Date)?

    public init() {}

    public func start() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    public func report(now: Date = Date()) -> ExtensionReport? {
        queue.sync {
            guard let latest, now.timeIntervalSince(latest.at) < Self.freshness else { return nil }
            return latest.report
        }
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .incomplete where !done && error == nil && buffer.count < 1_048_576:
                self.receive(on: connection, buffer: buffer)
            case .complete(let request):
                let accepted = self.accept(request)
                self.reply(accepted ? "204 No Content" : "403 Forbidden", origin: request.origin, on: connection)
            default:
                self.reply("400 Bad Request", origin: nil, on: connection)
            }
        }
    }

    private func accept(_ request: HTTPRequest) -> Bool {
        if request.method == "OPTIONS" { return request.origin == Self.extensionOrigin }
        guard request.method == "POST", request.path == "/captions", request.origin == Self.extensionOrigin,
              let report = try? JSONDecoder().decode(ExtensionReport.self, from: request.body)
        else { return false }
        latest = (report, Date())
        return true
    }

    private func reply(_ status: String, origin: String?, on connection: NWConnection) {
        var head = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n"
        if origin == Self.extensionOrigin {
            head += "Access-Control-Allow-Origin: \(Self.extensionOrigin)\r\nAccess-Control-Allow-Methods: POST\r\nAccess-Control-Allow-Headers: Content-Type\r\n"
        }
        connection.send(content: Data((head + "\r\n").utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}

struct HTTPRequest: Equatable {
    enum Parse: Equatable {
        case incomplete
        case complete(HTTPRequest)
        case invalid
    }

    let method: String
    let path: String
    let origin: String?
    let body: Data

    static func parse(_ data: Data) -> Parse {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[..<split.lowerBound], encoding: .utf8) else { return .invalid }
        let lines = head.components(separatedBy: "\r\n")
        let start = lines.first?.split(separator: " ") ?? []
        guard start.count >= 2 else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[split.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(HTTPRequest(method: String(start[0]), path: String(start[1]), origin: headers["origin"], body: Data(body.prefix(length))))
    }
}
#endif
