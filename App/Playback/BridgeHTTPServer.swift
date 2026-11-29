import Foundation
import Network
import Darwin

/// Short-lived, token-scoped HLS delivery. No provider URL is exposed by this server.
final class BridgeHTTPServer: @unchecked Sendable {
    struct Address: Sendable, Identifiable {
        let interface: String
        let host: String
        var id: String { interface + host }
    }
    enum Failure: Error { case noLocalNetwork, listenerFailed }
    enum TimingEvent: Hashable, Sendable { case playlistRequested, segmentRequested, segmentResponseSent }
    private let queue = DispatchQueue(label: "Harbor.HLSDelivery")
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var active = true
    private let directory: URL
    private let token: String
    private let localHosts: Set<String>
    var onRequest: (@Sendable (Bool, Bool) -> Void)?
    var onTimingEvent: (@Sendable (TimingEvent, TimeInterval) -> Void)?
    private var observedTimingEvents: Set<TimingEvent> = []

    init(directory: URL, token: String, addresses: [Address]) {
        self.directory = directory; self.token = token
        localHosts = Set(addresses.map(\.host) + ["127.0.0.1", "::1"])
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    let parameters = NWParameters.tcp
                    parameters.prohibitedInterfaceTypes = [.cellular]
                    let listener = try NWListener(using: parameters, on: .any)
                    self.listener = listener
                    var resumed = false
                    listener.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            guard !resumed else { return }; resumed = true
                            if let port = listener.port { continuation.resume(returning: port.rawValue) }
                            else { continuation.resume(throwing: Failure.listenerFailed) }
                        case .failed:
                            if !resumed { resumed = true; continuation.resume(throwing: Failure.listenerFailed) }
                        case .cancelled:
                            if !resumed { resumed = true; continuation.resume(throwing: CancellationError()) }
                        default: break
                        }
                    }
                    listener.newConnectionHandler = { [weak self] in self?.accept($0) }
                    listener.start(queue: queue)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            active = false; listener?.cancel(); listener = nil
            for connection in connections.values { connection.cancel() }
            connections.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        guard active, connections.count < 16 else { connection.cancel(); return }
        let id = UUID()
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.connections.removeValue(forKey: id) }
            if case .cancelled = state { self?.connections.removeValue(forKey: id) }
        }
        connection.start(queue: queue)
        receive(connection, id: id, accumulated: Data())
        queue.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.connections.removeValue(forKey: id)?.cancel()
        }
    }

    private func receive(_ connection: NWConnection, id: UUID, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] bytes, _, complete, error in
            guard let self, self.active else { connection.cancel(); return }
            var request = accumulated
            if let bytes { request.append(bytes) }
            guard request.count <= 8192 else { self.respond(connection, status: 431); return }
            if request.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.serve(request, connection: connection)
            } else if complete || error != nil { connection.cancel() }
            else { self.receive(connection, id: id, accumulated: request) }
        }
    }

    private func serve(_ bytes: Data, connection: NWConnection) {
        guard let text = String(data: bytes, encoding: .utf8),
              let first = text.components(separatedBy: "\r\n").first else { respond(connection, status: 400); return }
        let fields = first.split(separator: " ")
        guard fields.count == 3, ["GET", "HEAD"].contains(String(fields[0])), fields[2] == "HTTP/1.1" || fields[2] == "HTTP/1.0" else {
            respond(connection, status: 405); return
        }
        let path = String(fields[1]), prefix = "/" + token + "/"
        guard path.hasPrefix(prefix) else { respond(connection, status: 404); return }
        let filename = String(path.dropFirst(prefix.count))
        if filename == "health" {
            respond(connection, status: 200, body: Data("Harbor HLS delivery ready\n".utf8), head: fields[0] == "HEAD")
            return
        }
        guard filename == "index.m3u8" || filename.range(of: "^segment-[0-9]{6,10}\\.ts$", options: .regularExpression) != nil else {
            respond(connection, status: 404); return
        }
        let url = directory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            respond(connection, status: filename == "index.m3u8" ? 503 : 404); return
        }
        var remote = ""
        if case .hostPort(let host, _) = connection.endpoint { remote = "\(host)" }
        onRequest?(filename == "index.m3u8", !localHosts.contains(remote))
        let mime = filename.hasSuffix(".m3u8") ? "application/vnd.apple.mpegurl" : "video/mp2t"
        let isGET = fields[0] == "GET", isPlaylist = filename == "index.m3u8"
        func noteRequest() {
            guard isGET else { return }
            noteTiming(isPlaylist ? .playlistRequested : .segmentRequested)
        }
        let sent: (@Sendable () -> Void)?
        if isGET && !isPlaylist {
            sent = { [weak self] in
                self?.noteTiming(.segmentResponseSent)
            }
        } else { sent = nil }
        let ranges = text.components(separatedBy: "\r\n").filter { $0.lowercased().hasPrefix("range:") }
        guard ranges.count <= 1 else { respond(connection, status: 416); return }
        if let range = ranges.first {
            let value = range.dropFirst(6).trimmingCharacters(in: .whitespaces)
            guard value.hasPrefix("bytes="), !value.contains(","), !data.isEmpty else { respond(connection, status: 416); return }
            let pair = value.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            guard pair.count == 2 else { respond(connection, status: 416); return }
            let start: Int, end: Int
            if pair[0].isEmpty, let suffix = Int(pair[1]), suffix > 0 {
                start = max(0, data.count - suffix); end = data.count - 1
            } else if let first = Int(pair[0]), first >= 0, first < data.count {
                start = first
                if pair[1].isEmpty { end = data.count - 1 }
                else if let last = Int(pair[1]), last >= first { end = min(last, data.count - 1) }
                else { respond(connection, status: 416); return }
            } else { respond(connection, status: 416); return }
            noteRequest()
            respond(connection, status: 206, mime: mime, body: data.subdata(in: start..<(end + 1)), head: fields[0] == "HEAD",
                    extra: "Content-Range: bytes \(start)-\(end)/\(data.count)\r\n", sent: sent)
        } else {
            noteRequest()
            respond(connection, status: 200, mime: mime, body: data, head: fields[0] == "HEAD", sent: sent)
        }
    }

    private func noteTiming(_ event: TimingEvent) {
        // Startup needs only the first occurrence. Avoid extra main-actor work
        // and report writes on every segment during a long playback session.
        guard observedTimingEvents.insert(event).inserted else { return }
        onTimingEvent?(event, ProcessInfo.processInfo.systemUptime)
    }

    private func respond(_ connection: NWConnection, status: Int, mime: String = "text/plain", body: Data = Data(), head: Bool = false, extra: String = "", sent: (@Sendable () -> Void)? = nil) {
        let reason = [200: "OK", 206: "Partial Content", 400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed", 416: "Range Not Satisfiable", 431: "Request Header Fields Too Large", 503: "Service Unavailable"][status] ?? "Error"
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(mime)\r\nContent-Length: \(body.count)\r\nAccept-Ranges: bytes\r\nCache-Control: no-store\r\nConnection: close\r\n\(extra)\r\n"
        connection.send(content: Data(header.utf8), completion: .contentProcessed { error in
            guard error == nil, !head, !body.isEmpty else { connection.cancel(); return }
            connection.send(content: body, completion: .contentProcessed { error in
                if error == nil { sent?() }
                connection.cancel()
            })
        })
    }

    static func addresses() -> [Address] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        var result: [Address] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            defer { cursor = pointer.pointee.ifa_next }
            let value = pointer.pointee
            guard let address = value.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  value.ifa_flags & UInt32(IFF_UP) != 0, value.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: value.ifa_name)
            guard !name.hasPrefix("pdp_ip"), !name.hasPrefix("utun") else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(cString: buffer)
            if !result.contains(where: { $0.host == host }) { result.append(Address(interface: name, host: host)) }
        }
        return result.sorted { ($0.interface == "en0" ? 0 : 1, $0.interface) < ($1.interface == "en0" ? 0 : 1, $1.interface) }
    }
}
