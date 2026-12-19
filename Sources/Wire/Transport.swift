#if canImport(Network)
import Foundation
import Network

final class Channel: ByteStream {
    let connection: NWConnection

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: nil, tcp: tcp)
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            if case .waiting = state { self?.connection.cancel() }
        }
        connection.start(queue: .global(qos: .userInitiated))
    }

    func read(upTo count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: count) { bytes, _, _, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: bytes ?? Data()) }
            }
        }
    }

    func write(_ bytes: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: bytes, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }
}
#endif
