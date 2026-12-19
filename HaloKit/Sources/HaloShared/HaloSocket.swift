import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Where the app listens and how clients reach it.
public enum HaloSocket {
    /// `~/Library/Application Support/Halo/halo.sock`. A Unix socket path must be under 104 bytes.
    public static var path: String {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Halo", isDirectory: true)
        return base.appendingPathComponent("halo.sock").path
    }

    public static let maxMessageBytes = 64 * 1024

    /// Sends one request and returns immediately. Never throws and never blocks for long: hooks must
    /// not slow the agent down, and it's fine for this to do nothing when Halo isn't running.
    @discardableResult
    public static func send(_ request: HaloRequest, path: String = HaloSocket.path, timeout: TimeInterval = 0.2) -> Bool {
        guard var data = try? JSONEncoder().encode(request) else { return false }
        data.append(0x0A)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        guard var address = sockaddrUnix(path) else { return false }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard connected else { return false }
        return data.withUnsafeBytes { buffer in
            write(fd, buffer.baseAddress, buffer.count) == buffer.count
        }
    }

    public static func sockaddrUnix(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }
}
