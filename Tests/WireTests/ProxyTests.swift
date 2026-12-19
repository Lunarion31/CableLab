import XCTest
@testable import Wire

final class ProxyTests: XCTestCase {
    func testRestrictions() throws {
        for request in ["CONNECT example.com:22", "CONNECT localhost:443",
                        "CONNECT 127.0.0.1:443", "GET http://user@a.com/", "POST http://a.com/"] {
            XCTAssertThrowsError(try WebRequest(header: Data("\(request) HTTP/1.1".utf8)))
        }
        for ip: [UInt8] in [[127,0,0,1], [10,0,0,1], [169,254,169,254], [192,168,1,1],
                            [172,16,0,1], [100,64,0,1], Array(repeating: 0, count: 16)] {
            XCTAssertFalse(WebRequest.publicIP(ip))
        }
        XCTAssertTrue(WebRequest.publicIP([93,184,216,34]))
    }

    func testHTTP() throws {
        let request = try WebRequest(header: Data("GET http://example.com:80/a?q=2 HTTP/1.1\r\nHost: bad\r\nProxy-Authorization: secret\r\nAccept: */*".utf8))
        XCTAssertEqual(String(decoding: request.initial, as: UTF8.self),
                       "GET /a?q=2 HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\nAccept: */*\r\n\r\n")
    }

    func testWrongCode() throws {
        let phone = try WebProxy(role: .phone, port: 0, code: "12345678")
        let mac = try WebProxy(role: .desktop(bridge: phone.boundPort), port: 0, code: "12345679")
        defer { mac.stop(); phone.stop() }
        let browser = try ProxySocket.dial("", port: mac.boundPort, loopback: true)
        XCTAssertNoThrow(try WebProxy.checkCode("12345678", port: phone.boundPort))
        XCTAssertThrowsError(try WebProxy.checkCode("12345679", port: phone.boundPort))
        XCTAssertTrue(try browser.read().starts(with: Data("HTTP/1.1 502".utf8)))
    }

    func testParallelTunnels() throws {
        let payload = Data(repeating: 0xAF, count: 128 * 1024)
        let origin = try ProxySocket.listenLocal(0)
        let port = try origin.localPort()
        let phone = try WebProxy(role: .phone, port: 0, code: "12345678", destination: { request in
            XCTAssertEqual(request.host, "example.com")
            XCTAssertEqual(request.port, 443)
            return try ProxySocket.dial("", port: port, loopback: true)
        })
        let mac = try WebProxy(role: .desktop(bridge: phone.boundPort), port: 0, code: "12345678")
        defer { mac.stop(); phone.stop() }
        var peers: [(ProxySocket, ProxySocket)] = []
        for _ in 0..<3 {
            let browser = try ProxySocket.dial("", port: mac.boundPort, loopback: true)
            try browser.sendAll(Data("CONNECT example.com:443 HTTP/1.1\r\n".utf8))
            try browser.sendAll(Data("\r\n".utf8) + payload)
            let reply = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
            XCTAssertEqual(try exact(browser, reply.count), reply)
            let server = try ProxySocket(accept(origin.fd, nil, nil))
            peers.append((browser, server))
        }
        for (browser, server) in peers {
            XCTAssertEqual(try exact(server, payload.count), payload)
            try server.sendAll(payload)
            XCTAssertEqual(try exact(browser, payload.count), payload)
        }
        mac.stop()
        for (browser, _) in peers {
            XCTAssertTrue(try browser.read().isEmpty)
        }
    }

    private func exact(_ socket: ProxySocket, _ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            let chunk = try socket.read(count - data.count)
            guard !chunk.isEmpty else { throw ProxyError.unavailable }
            data += chunk
        }
        return data
    }
}
