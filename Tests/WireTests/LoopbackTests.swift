#if canImport(Network)
import Foundation
import Network
import XCTest
@testable import Wire

final class LoopbackTests: XCTestCase {
    func testRealTCP() async throws {
        let settings = Channel.parameters()
        settings.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: settings)
        defer { listener.cancel() }
        let ready = expectation(description: "Listening")
        let echoed = expectation(description: "Echo received")
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.fulfill() }
            if case .failed(let error) = state { XCTFail("\(error)") }
        }
        listener.newConnectionHandler = { connection in
            let server = Channel(connection)
            server.start()
            Task {
                defer { connection.cancel() }
                do {
                    let request = try await server.receive()
                    try await server.write(request.reply().encoded())
                } catch { XCTFail("\(error)") }
            }
        }
        listener.start(queue: .global())
        await fulfillment(of: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port)
        let client = Channel(NWConnection(host: "127.0.0.1", port: port, using: Channel.parameters()))
        client.start()
        defer { client.connection.cancel() }
        Task {
            defer { echoed.fulfill() }
            do {
                let bytes = Data(repeating: 42, count: Frame.limit)
                let response = try await client.exchange(Frame(.echo, bytes), expecting: .echoed)
                XCTAssertEqual(response, bytes)
            } catch { XCTFail("\(error)") }
        }
        await fulfillment(of: [echoed], timeout: 10)
    }
}
#endif
