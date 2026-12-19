import Foundation
import SwiftUI
import Network

@MainActor
final class Session: ObservableObject {
    @Published var status = "Starting"
    @Published var connected = false
    @Published var result = ""
    @Published var completed = 0
    private var channel: Channel?
    private var deadline = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func attach(_ link: Channel) async {
        guard channel == nil else { link.connection.cancel(); return }
        channel = link
        status = "Handshaking"
        link.start()
        deadline = now + 6
        let watchdog = Task {
            while !Task.isCancelled {
                if now >= deadline {
                    link.connection.cancel()
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer {
            watchdog.cancel()
            link.connection.cancel()
            channel = nil
            connected = false
            #if os(macOS)
            job = nil
            #endif
        }
        do {
            #if os(macOS)
            let reply = try await link.exchange(Frame(.hello), expecting: .welcome)
            guard reply.isEmpty else { throw WireError.unexpected }
            #else
            let request = try await link.receive()
            guard request == Frame(.hello) else { throw WireError.unexpected }
            try await link.write(Frame(.welcome).encoded())
            #endif
            connected = true
            status = "Connected"
            while !Task.isCancelled {
                deadline = now + 25
                #if os(macOS)
                if let job {
                    try await perform(job, on: link)
                    self.job = nil
                } else {
                    _ = try await link.exchange(Frame(.ping), expecting: .pong)
                    for _ in 0..<10 {
                        if job != nil { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                }
                #else
                let request = try await link.receive()
                let response: Frame
                if request == Frame(.fetch) {
                    status = "Fetching example.com"
                    response = await fetchExample()
                    status = "Connected"
                } else {
                    response = try request.reply()
                }
                try await link.write(response.encoded())
                #endif
                completed += 1
            }
        } catch {
            status = "Disconnected (\(error)) · retrying"
            #if os(macOS)
            if job != nil { result = "Interrupted. Run again after reconnecting." }
            #endif
        }
    }

    #if os(macOS)
    enum Job { case latency, throughput, fetch }
    @Published var job: Job?

    func run() async {
        while !Task.isCancelled {
            let connection = NWConnection(host: "127.0.0.1", port: 23456, using: Channel.parameters())
            await attach(Channel(connection))
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func perform(_ job: Job, on link: Channel) async throws {
        result = "Running…"
        switch job {
        case .latency, .throughput:
            let bulk = job == .throughput
            let payload = Data(repeating: 0xa5, count: bulk ? 262144 : 0)
            let rounds = bulk ? 128 : 50
            let start = now
            for _ in 0..<rounds {
                deadline = now + 10
                let reply = try await link.exchange(Frame(bulk ? .echo : .ping, payload),
                                                    expecting: bulk ? .echoed : .pong)
                guard reply == payload else { throw WireError.unexpected }
            }
            let seconds = max(now - start, 0.000001)
            result = bulk
                ? String(format: "%.2f MiB/s aggregate · 32 MiB each way", 64 / seconds)
                : String(format: "%.2f ms mean RTT · 50 samples", seconds * 1000 / Double(rounds))
        case .fetch:
            try await link.write(Frame(.fetch).encoded())
            let reply = try await link.receive()
            guard reply.kind == .response || reply.kind == .failure else { throw WireError.unexpected }
            result = String(decoding: reply.body, as: UTF8.self)
        }
    }
    #else
    private var listener: NWListener?

    func run() async {
        while !Task.isCancelled {
            if listener == nil {
                do {
                    let parameters = Channel.parameters()
                    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 23456)
                    let server = try NWListener(using: parameters)
                    listener = server
                    server.newConnectionHandler = { [weak self] connection in
                        Task { @MainActor in await self?.attach(Channel(connection)) }
                    }
                    server.stateUpdateHandler = { [weak self, weak server] state in
                        Task { @MainActor in
                            guard let self, let server, self.listener === server else { return }
                            switch state {
                            case .ready: self.status = "Listening on loopback"
                            case .failed(let error), .waiting(let error):
                                self.status = "Listener: \(error)"
                                server.cancel()
                                self.listener = nil
                            default: break
                            }
                        }
                    }
                    server.start(queue: .main)
                } catch { status = "Listener: \(error)" }
            }
            try? await Task.sleep(for: .seconds(2))
        }
        listener?.cancel()
        listener = nil
        channel?.connection.cancel()
    }
    #endif
}
