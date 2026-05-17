import Foundation
import Network
import Darwin

// Unix-domain-socket listener. One JSON Event per line, sender → app.
// Responses (prompt answers) go back over the same connection that sent the
// prompt, via ReplyHandle which the app caches keyed by (source, promptId).

final class SocketServer {
    /// Handle the app gets per incoming event. Holds a weak ref to the
    /// originating connection so prompt answers route back to the right
    /// sender without us keeping the connection alive longer than needed.
    final class ReplyHandle {
        fileprivate weak var connection: NWConnection?

        init(_ c: NWConnection) { self.connection = c }

        func send(_ response: Response) {
            guard let conn = connection else { return }
            do {
                var data = try JSONEncoder().encode(response)
                data.append(WireConstants.lineDelimiter)
                conn.send(content: data, completion: .contentProcessed { err in
                    if let err = err {
                        NSLog("SocketServer: send response failed: \(err)")
                    }
                })
            } catch {
                NSLog("SocketServer: encode response failed: \(error)")
            }
        }
    }

    typealias EventCallback = (Event, ReplyHandle) -> Void

    private let path: String
    private let onEvent: EventCallback
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.local.dynamic-island.socket")

    init(path: String = WireConstants.defaultSocketPath,
         onEvent: @escaping EventCallback) {
        self.path = path
        self.onEvent = onEvent
    }

    func start() throws {
        try ensureDirectoryExists()
        unlinkIfStale()

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.unix(path: path)

        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.chmodSocket()
                NSLog("dynamic-island: socket ready at \(self?.path ?? "?")")
            case .failed(let err):
                NSLog("dynamic-island: listener failed: \(err)")
            case .cancelled:
                NSLog("dynamic-island: listener cancelled")
            default:
                break
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        _ = path.withCString { Darwin.unlink($0) }
    }

    // MARK: - Connection plumbing

    private func accept(_ conn: NWConnection) {
        let reply = ReplyHandle(conn)
        conn.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled:
                conn.cancel()
            default:
                break
            }
        }
        conn.start(queue: queue)
        receiveLoop(conn, reply: reply, buffer: Data())
    }

    private func receiveLoop(_ conn: NWConnection,
                             reply: ReplyHandle,
                             buffer: Data) {
        conn.receive(minimumIncompleteLength: 1,
                     maximumLength: WireConstants.maxMessageBytes) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            var buf = buffer
            if let chunk = data, !chunk.isEmpty {
                buf.append(chunk)
                while let nlIndex = buf.firstIndex(of: WireConstants.lineDelimiter) {
                    let line = buf.subdata(in: buf.startIndex..<nlIndex)
                    buf.removeSubrange(buf.startIndex...nlIndex)
                    if !line.isEmpty {
                        self.dispatch(line: line, reply: reply)
                    }
                }
                // Cap the buffer so a peer dribbling unterminated bytes
                // can't make us hold unbounded memory.
                if buf.count > WireConstants.maxMessageBytes {
                    NSLog("dynamic-island: oversized inbound message; dropping connection")
                    conn.cancel()
                    return
                }
            }
            if isComplete || error != nil {
                conn.cancel()
                return
            }
            self.receiveLoop(conn, reply: reply, buffer: buf)
        }
    }

    private func dispatch(line: Data, reply: ReplyHandle) {
        do {
            let event = try JSONDecoder().decode(Event.self, from: line)
            let cb = self.onEvent
            DispatchQueue.main.async {
                cb(event, reply)
            }
        } catch {
            if let s = String(data: line, encoding: .utf8) {
                NSLog("dynamic-island: decode failed (\(error)): \(s.prefix(200))")
            } else {
                NSLog("dynamic-island: decode failed: \(error)")
            }
        }
    }

    // MARK: - Filesystem helpers

    private func ensureDirectoryExists() throws {
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private func chmodSocket() {
        _ = path.withCString { Darwin.chmod($0, 0o600) }
    }

    /// If the socket file exists from a previous crashed run, unlink it.
    /// We detect "stale" by trying to connect — if no one is listening, the
    /// connect fails with ECONNREFUSED and we know it's safe to remove.
    private func unlinkIfStale() {
        guard FileManager.default.fileExists(atPath: path) else { return }

        let probe = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard probe >= 0 else { return }
        defer { _ = Darwin.close(probe) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = path.utf8CString
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= capacity else { return }

        withUnsafeMutablePointer(to: &addr.sun_path) { tuplePtr in
            tuplePtr.withMemoryRebound(to: CChar.self, capacity: capacity) { cptr in
                _ = pathBytes.withUnsafeBufferPointer { buf in
                    memcpy(cptr, buf.baseAddress, buf.count)
                }
            }
        }

        let result = withUnsafePointer(to: &addr) { addrPtr -> Int32 in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddrPtr in
                Darwin.connect(probe,
                               sockAddrPtr,
                               socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        if result != 0 {
            _ = path.withCString { Darwin.unlink($0) }
        }
        // If connect succeeded another instance is already listening —
        // NWListener.start() will then fail with EADDRINUSE and we surface
        // that to the user via stateUpdateHandler.
    }
}
