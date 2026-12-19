import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

final class WebProxy {
    enum Role {
        case desktop(bridge: UInt16)
        case phone
    }

    let boundPort: UInt16
    private let role: Role
    private let secret: Data
    private let source: DispatchSourceRead
    private let lock = NSLock()
    private var running = true
    private var active: [ObjectIdentifier: ProxySocket] = [:]
    private let slots = DispatchSemaphore(value: 32)
    private let destination: (WebRequest) throws -> ProxySocket
    private let report: (String) -> Void

    init(role: Role, port: UInt16, code: String,
         destination: @escaping (WebRequest) throws -> ProxySocket = {
             try ProxySocket.dial($0.host, port: $0.port)
         }, report: @escaping (String) -> Void = { _ in }) throws {
        guard code.utf8.count == 8, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw ProxyError.invalid
        }
        self.role = role
        self.secret = Data(code.utf8)
        self.destination = destination
        self.report = report
        let listener = try ProxySocket.listenLocal(port)
        boundPort = try listener.localPort()
        guard fcntl(listener.fd, F_SETFL, O_NONBLOCK) == 0 else { throw ProxyError.unavailable }
        source = DispatchSource.makeReadSource(fileDescriptor: listener.fd,
                                               queue: DispatchQueue(label: "CableLab.accept"))
        source.setEventHandler { [weak self] in
            guard let self, let client = try? ProxySocket(accept(listener.fd, nil, nil)),
                  fcntl(client.fd, F_SETFL, 0) == 0, self.slots.wait(timeout: .now()) == .success else { return }
            Thread.detachNewThread {
                defer { self.slots.signal() }
                self.handle(client)
            }
        }
        source.setCancelHandler { withExtendedLifetime(listener) {} }
        source.resume()
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        running = false
        source.cancel()
        for socket in active.values { socket.interrupt() }
    }

    deinit { stop() }

    private func register(_ socket: ProxySocket) throws {
        lock.lock()
        defer { lock.unlock() }
        guard running else { throw ProxyError.stopped }
        active[ObjectIdentifier(socket)] = socket
    }

    private func release(_ socket: ProxySocket) {
        lock.lock()
        active[ObjectIdentifier(socket)] = nil
        lock.unlock()
    }

    static func checkCode(_ code: String, port: UInt16) throws {
        let bridge = try ProxySocket.dial("127.0.0.1", port: port, loopback: true)
        try authenticate(bridge, secret: Data(code.utf8))
    }

    private static func authenticate(_ bridge: ProxySocket, secret: Data) throws {
        guard secret.count == 8 else { throw ProxyError.invalid }
        try bridge.sendAll(secret)
        guard try bridge.read(1) == Data([1]) else { throw ProxyError.invalid }
    }

    private func handle(_ client: ProxySocket) {
        var started = false
        do {
            try register(client)
            defer { release(client) }
            switch role {
            case .desktop(let port):
                let bridge = try ProxySocket.dial("127.0.0.1", port: port, loopback: true)
                try register(bridge)
                defer { release(bridge) }
                try Self.authenticate(bridge, secret: secret)
                started = true
                report("Phone accepted browser connection")
                try ProxySocket.relay(client, bridge)
            case .phone:
                var code = Data()
                while code.count < secret.count {
                    let chunk = try client.read(secret.count - code.count)
                    guard !chunk.isEmpty else { return }
                    code.append(chunk)
                }
                guard code == secret else { return }
                try client.sendAll(Data([1]))
                var buffer = Data()
                let delimiter = Data("\r\n\r\n".utf8)
                while buffer.range(of: delimiter) == nil {
                    guard buffer.count < 32768 else { throw ProxyError.invalid }
                    let chunk = try client.read(32768 - buffer.count)
                    guard !chunk.isEmpty else { return }
                    buffer.append(chunk)
                }
                guard let end = buffer.range(of: delimiter) else { return }
                let request = try WebRequest(header: buffer.prefix(upTo: end.lowerBound))
                let remote = try destination(request)
                try register(remote)
                defer { release(remote) }
                started = true
                report("Forwarding web traffic")
                if request.port == 443 {
                    try client.sendAll(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
                    try remote.sendAll(buffer.suffix(from: end.upperBound))
                    try ProxySocket.relay(client, remote)
                } else {
                    try remote.sendAll(request.initial)
                    try ProxySocket.relay(remote, client, bidirectional: false)
                }
            }
        } catch {
            if !started {
                try? client.sendAll(Data("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".utf8))
                report("Connection failed. Check code, bridge and destination.")
            }
        }
    }
}
