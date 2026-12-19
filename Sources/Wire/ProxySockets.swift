import Foundation
#if canImport(Darwin)
import Darwin
private let streamType = SOCK_STREAM
private let sendFlags: Int32 = 0
#else
import Glibc
private let streamType = Int32(SOCK_STREAM.rawValue)
private let sendFlags = Int32(MSG_NOSIGNAL)
#endif

// A worker owns each descriptor for its entire lifetime. Stop only interrupts
// sockets, so a concurrent close cannot accidentally target a reused descriptor.
final class ProxySocket {
    let fd: Int32
    init(_ descriptor: Int32) throws {
        guard descriptor >= 0 else { throw ProxyError.unavailable }
        fd = descriptor
        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        let length = socklen_t(MemoryLayout.size(ofValue: timeout))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, length)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, length)
    }

    deinit { close(fd) }
    func interrupt() { _ = shutdown(fd, Int32(SHUT_RDWR)) }

    func localPort() throws -> UInt16 {
        var addr = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard result == 0 else { throw ProxyError.unavailable }
        return UInt16(bigEndian: addr.sin_port)
    }

    static func listenLocal(_ port: UInt16) throws -> ProxySocket {
        let listener = try ProxySocket(socket(AF_INET, streamType, 0))
        var one: Int32 = 1
        setsockopt(listener.fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let length = socklen_t(MemoryLayout<sockaddr_in>.size)
        #if canImport(Darwin)
        addr.sin_len = UInt8(length)
        #endif
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener.fd, $0, length) }
        }
        guard result == 0, listen(listener.fd, 32) == 0 else { throw ProxyError.unavailable }
        return listener
    }

    static func dial(_ host: String, port: UInt16, loopback: Bool = false) throws -> ProxySocket {
        var hints = addrinfo()
        hints.ai_socktype = streamType
        hints.ai_family = loopback ? AF_INET : AF_UNSPEC
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(loopback ? "127.0.0.1" : host, String(port), &hints, &list) == 0,
              let first = list else { throw ProxyError.unavailable }
        defer { freeaddrinfo(first) }
        var cursor = list
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        while let node = cursor, ProcessInfo.processInfo.systemUptime < deadline {
            let info = node.pointee
            cursor = info.ai_next
            guard let addr = info.ai_addr else { continue }
            if !loopback {
                let bytes: [UInt8]
                switch info.ai_family {
                case AF_INET:
                    var ip = UnsafeRawPointer(addr).load(as: sockaddr_in.self).sin_addr
                    bytes = withUnsafeBytes(of: &ip) { Array($0) }
                case AF_INET6:
                    var ip = UnsafeRawPointer(addr).load(as: sockaddr_in6.self).sin6_addr
                    bytes = withUnsafeBytes(of: &ip) { Array($0) }
                default: continue
                }
                guard WebRequest.publicIP(bytes) else { continue }
            }
            // Connect to exactly the address checked above, without a second DNS lookup.
            guard let s = try? ProxySocket(socket(info.ai_family, streamType, 0)),
                  fcntl(s.fd, F_SETFL, O_NONBLOCK) == 0 else { continue }
            if connect(s.fd, addr, info.ai_addrlen) != 0 {
                guard errno == EINPROGRESS else { continue }
                var event = pollfd(fd: s.fd, events: Int16(POLLOUT), revents: 0)
                var error: Int32 = 0
                var size = socklen_t(MemoryLayout<Int32>.size)
                guard poll(&event, 1, 3000) > 0,
                      getsockopt(s.fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0, error == 0 else { continue }
            }
            if fcntl(s.fd, F_SETFL, 0) == 0 { return s }
        }
        throw ProxyError.unavailable
    }

    func read(_ count: Int = 32768) throws -> Data {
        var buffer = Data(count: count)
        let n = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, count, 0) }
        guard n >= 0 else { throw ProxyError.unavailable }
        buffer.count = n
        return buffer
    }

    func sendAll(_ data: Data) throws {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < bytes.count {
                let n = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, sendFlags)
                guard n > 0 else { throw ProxyError.unavailable }
                offset += n
            }
        }
    }

    // One bounded buffer per read. A slow writer stops further reads.
    static func relay(_ a: ProxySocket, _ b: ProxySocket, bidirectional: Bool = true) throws {
        let peers = [a, b]
        var events = peers.map { pollfd(fd: $0.fd, events: Int16(POLLIN), revents: 0) }
        if !bidirectional { events[1].fd = -1 }
        while events.contains(where: { $0.fd >= 0 }) {
            let result = poll(&events, 2, 90000)
            if result < 0 && errno == EINTR { continue }
            guard result > 0 else { throw ProxyError.unavailable }
            for i in 0...1 where events[i].revents != 0 {
                let data = try peers[i].read()
                if data.isEmpty {
                    events[i].fd = -1
                    _ = shutdown(peers[1-i].fd, Int32(SHUT_WR))
                } else {
                    try peers[1-i].sendAll(data)
                }
            }
        }
    }
}
