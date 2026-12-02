import Darwin
import Foundation
import NotchProtocol

/// Why a request to the app did not get an answer.
enum ClientError: Error {
    /// Nothing is listening at the socket path.
    case cannotConnect
    /// The connection worked but the answer could not be read.
    case badResponse(String)

    var message: String {
        switch self {
        case .cannotConnect:
            return "cannot reach the Notch app. Is it running?"
        case .badResponse(let detail):
            return "unexpected answer from the Notch app: \(detail)"
        }
    }
}

/// Talks to the app over its Unix domain socket: connect, write one JSON line,
/// read one JSON line back, close. A new connection per request keeps the
/// CLI stateless and the code short.
struct NotchClient {
    var path = SocketPath.default

    func send(_ request: Request) throws -> Response {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ClientError.cannotConnect }
        // Swift note: `defer` runs when the enclosing scope ends, whichever
        // way it ends, so the descriptor is closed even when we throw.
        defer { close(fd) }

        // A write to a closed socket must come back as an error, not a signal.
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        // A stuck app must not stall a shell prompt or a git push: give up on
        // a read or write after two seconds. `read` then fails with EAGAIN.
        var limit = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))

        guard var address = NotchClient.address(for: path) else { throw ClientError.cannotConnect }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw ClientError.cannotConnect }

        let line = try WireCoding.encodeLine(request)
        try writeAll(line, to: fd)

        let answer = try readLine(from: fd)
        do {
            return try WireCoding.decode(Response.self, from: answer)
        } catch {
            throw ClientError.badResponse(String(decoding: answer.prefix(200), as: UTF8.self))
        }
    }

    private func writeAll(_ data: Data, to fd: Int32) throws {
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
                throw ClientError.cannotConnect
            }
        }
    }

    /// Reads until the first newline. The app answers each request with
    /// exactly one line, so this is the whole response.
    private func readLine(from fd: Int32) throws -> Data {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                if let newline = buffer.firstIndex(of: 0x0A) {
                    return buffer.subdata(in: buffer.startIndex..<newline)
                }
                if buffer.count > 4 * 1024 * 1024 {
                    throw ClientError.badResponse("answer is too long")
                }
            } else if count == 0 {
                if buffer.isEmpty { throw ClientError.badResponse("the app closed the connection without answering") }
                return buffer
            } else if errno != EINTR {
                throw ClientError.badResponse(String(cString: strerror(errno)))
            }
        }
    }

    static func address(for path: String) -> sockaddr_un? {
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
}
