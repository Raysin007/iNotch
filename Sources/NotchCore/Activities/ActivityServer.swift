import Darwin
import Foundation
import NotchProtocol

/// Listens on the Unix domain socket and feeds requests to the store.
///
/// Plain BSD sockets rather than Network.framework: NWListener can bind a Unix
/// path too, but adds nothing here and inherits the same path length limit
/// (research note 12). The flow is the classic one: socket, bind, listen, then
/// a `DispatchSource` wakes us when a client connects or sends bytes, so no
/// thread ever blocks waiting.
///
/// Wire format: one JSON `Request` per line in, one JSON `Response` per line
/// out (see `WireCoding`). A client may send several lines on one connection.
///
/// Swift note: the C socket functions (`socket`, `bind`, `accept`, `read`) are
/// called directly from Swift through the Darwin module. They return -1 on
/// failure and set the global `errno`, which `String(cString: strerror(errno))`
/// turns into a readable message.
@MainActor
final class ActivityServer {
    let store: ActivityStore
    let path: String

    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var connections: [Int32: Connection] = [:]
    /// All socket work happens on this one serial queue, apart from applying
    /// the request, which hops to the main actor where the store lives.
    private let queue = DispatchQueue(label: "com.notchapp.socket")
    private let log = "socket"

    init(store: ActivityStore, path: String = SocketPath.default) {
        self.store = store
        self.path = path
    }

    // MARK: - Start and stop

    func start() {
        guard listenFD < 0 else { return }

        // The socket file lives in a folder that may not exist yet.
        let directory = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: path) {
            if ActivityServer.canConnect(to: path) {
                NotchLog.error(log, "another iNotch instance is already listening at \(path), activities are off in this copy")
                return
            }
            // A socket file left behind by a crash. Nobody answers, so remove it.
            unlink(path)
            NotchLog.debug(log, "removed stale socket at \(path)")
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            NotchLog.error(log, "socket() failed: \(ActivityServer.errnoText())")
            return
        }

        guard var address = ActivityServer.address(for: path) else {
            NotchLog.error(log, "socket path is too long: \(path)")
            close(fd)
            return
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            NotchLog.error(log, "bind() failed: \(ActivityServer.errnoText())")
            close(fd)
            return
        }
        // Only this user may talk to the app.
        chmod(path, 0o600)

        guard listen(fd, 16) == 0 else {
            NotchLog.error(log, "listen() failed: \(ActivityServer.errnoText())")
            close(fd)
            unlink(path)
            return
        }

        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let store = self.store
        source.setEventHandler { [weak self, fd, queue] in
            // Runs on `queue`. The descriptor is captured by value, so this
            // handler never touches main actor state directly.
            guard let connection = ActivityServer.acceptClient(listening: fd, queue: queue, store: store) else { return }
            connection.onClose = { [weak self] closed in
                Task { @MainActor [weak self] in
                    // The kernel reuses descriptor numbers, so only forget
                    // this entry if it is still the same connection.
                    if self?.connections[closed] === connection {
                        self?.connections[closed] = nil
                    }
                }
            }
            Task { @MainActor [weak self] in
                self?.connections[connection.fd] = connection
            }
            connection.start()
        }
        source.resume()
        acceptSource = source
        NotchLog.debug(log, "listening at \(path)")
    }

    func stop() {
        guard listenFD >= 0 else { return }
        acceptSource?.cancel()
        acceptSource = nil
        for connection in connections.values { connection.close() }
        connections.removeAll()
        close(listenFD)
        listenFD = -1
        unlink(path)
        NotchLog.debug(log, "stopped")
    }

    // MARK: - Connections

    /// Runs on `queue`. Accepts one waiting client and wraps it in a Connection.
    nonisolated private static func acceptClient(listening: Int32, queue: DispatchQueue, store: ActivityStore) -> Connection? {
        let fd = accept(listening, nil, nil)
        guard fd >= 0 else {
            if errno != EWOULDBLOCK && errno != EAGAIN {
                NotchLog.error("socket", "accept() failed: \(errnoText())")
            }
            return nil
        }
        // Writing to a peer that already hung up would otherwise raise SIGPIPE
        // and kill the whole app. With this option it is just an EPIPE error.
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        NotchLog.debug("socket", "client connected (fd \(fd))")
        return Connection(fd: fd, queue: queue, store: store)
    }

    // MARK: - Helpers

    /// True when something answers at `path`, meaning a live app owns it.
    nonisolated static func canConnect(to path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var address = address(for: path) else { return false }
        defer { close(fd) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }

    /// Fills a `sockaddr_un` with the path, or nil when it does not fit the
    /// fixed 104 byte buffer the kernel gives us.
    nonisolated static func address(for path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in bytes.enumerated() {
                buffer[index] = byte
            }
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    nonisolated static func errnoText() -> String {
        String(cString: strerror(errno))
    }
}

// MARK: - One client

/// One accepted client. Reads lines, applies each request on the main actor
/// in order, writes each response back, and closes when the peer closes.
///
/// Swift note: `@unchecked Sendable` tells the compiler we take responsibility
/// for thread safety ourselves. Here every field is touched only on `queue`,
/// except `store`, which is only used inside a main actor Task.
final class Connection: @unchecked Sendable {
    let fd: Int32
    private let queue: DispatchQueue
    private let store: ActivityStore
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var isClosed = false
    var onClose: ((Int32) -> Void)?

    /// Lines longer than this are not a sane request. Protects against a
    /// client that never sends a newline.
    private static let maxLineBytes = 64 * 1024

    init(fd: Int32, queue: DispatchQueue, store: ActivityStore) {
        self.fd = fd
        self.queue = queue
        self.store = store
    }

    func start() {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.readAvailable()
        }
        source.setCancelHandler { [fd] in
            Darwin.close(fd)
        }
        source.resume()
        self.source = source
    }

    /// Safe to call from any thread; the work moves to `queue`.
    func close() {
        queue.async { [self] in
            closeOnQueue()
        }
    }

    private func closeOnQueue() {
        guard !isClosed else { return }
        isClosed = true
        source?.cancel()
        source = nil
        onClose?(fd)
        NotchLog.debug("socket", "client closed (fd \(fd))")
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 4096)
        let count = read(fd, &chunk, chunk.count)
        if count > 0 {
            buffer.append(contentsOf: chunk[0..<count])
            if buffer.count > Connection.maxLineBytes && !buffer.contains(0x0A) {
                NotchLog.error("socket", "client sent \(buffer.count) bytes without a newline, closing")
                closeOnQueue()
                return
            }
            handleCompleteLines()
        } else if count == 0 {
            // End of stream: the client is finished.
            closeOnQueue()
        } else if errno != EAGAIN && errno != EINTR {
            NotchLog.error("socket", "read() failed: \(ActivityServer.errnoText())")
            closeOnQueue()
        }
    }

    private func handleCompleteLines() {
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if !line.isEmpty { lines.append(line) }
        }
        guard !lines.isEmpty else { return }

        // One Task for the whole batch keeps responses in request order.
        let store = self.store
        Task { @MainActor [weak self] in
            for line in lines {
                let response: Response
                do {
                    let request = try WireCoding.decode(Request.self, from: line)
                    NotchLog.debug("socket", "request \(request.command.rawValue) id=\(request.id ?? "-")")
                    response = store.apply(request)
                } catch {
                    let text = String(decoding: line.prefix(120), as: UTF8.self)
                    NotchLog.error("socket", "bad request line: \(error.localizedDescription) in \(text)")
                    response = .failure("could not read request: \(error.localizedDescription)")
                }
                if !response.ok {
                    NotchLog.error("socket", "request failed: \(response.error ?? "unknown error")")
                }
                self?.send(response)
            }
        }
    }

    private func send(_ response: Response) {
        guard let data = try? WireCoding.encodeLine(response) else { return }
        queue.async { [self] in
            guard !isClosed else { return }
            var offset = 0
            while offset < data.count {
                let written = data.withUnsafeBytes { raw -> Int in
                    write(fd, raw.baseAddress!.advanced(by: offset), data.count - offset)
                }
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    NotchLog.error("socket", "write() failed: \(ActivityServer.errnoText())")
                    closeOnQueue()
                    return
                }
            }
        }
    }
}
