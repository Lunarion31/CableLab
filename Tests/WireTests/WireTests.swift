import XCTest
@testable import Wire

final class WireTests: XCTestCase {
    func testEncoding() throws {
        let data = Data(repeating: 9, count: 65537)
        let bytes = try Frame(.echo, data).encoded()
        XCTAssertEqual(bytes.prefix(8), Data([67,76,1,5,0,1,0,1]))
        let (kind, size) = try Frame.header(bytes.prefix(8))
        XCTAssertEqual(size, data.count)
        XCTAssertEqual(try Frame(kind, bytes.dropFirst(8)).reply(), Frame(.echoed, data))
    }

    func testLimits() throws {
        let frame = Frame(.echo, Data(count: Frame.limit))
        XCTAssertEqual(try Frame.header(frame.encoded().prefix(8)).1, Frame.limit)
        XCTAssertThrowsError(try Frame(.echo, Data(count: Frame.limit + 1)).encoded())
        for header: [UInt8] in [[67], [67,76,1,3,255,255,255,255],
                                [67,76,2,3,0,0,0,0], [67,76,1,99,0,0,0,0]] {
            XCTAssertThrowsError(try Frame.header(Data(header)))
        }
    }

    func testDirection() throws {
        XCTAssertEqual(try Frame(.ping).reply(), Frame(.pong))
        XCTAssertThrowsError(try Frame(.pong).reply())
        XCTAssertThrowsError(try Frame(.ping, Data([1])).reply())
    }
}

private final class Fragmented: ByteStream {
    var input = Data()
    func read(upTo count: Int) async throws -> Data {
        let bytes = input.prefix(min(count, 3))
        input.removeFirst(bytes.count)
        return bytes
    }
    func write(_ bytes: Data) async throws { input.append(bytes) }
}

extension WireTests {
    func testStream() async throws {
        let stream = Fragmented()
        let first = Frame(.echo, Data(count: 17))
        stream.input = try first.encoded() + Frame(.ping).encoded() + first.encoded().dropLast()
        let a = try await stream.receive()
        let b = try await stream.receive()
        XCTAssertEqual(a, first)
        XCTAssertEqual(b, Frame(.ping))
        do {
            _ = try await stream.receive()
            XCTFail("Accepted truncated frame")
        } catch WireError.disconnected {}
    }
}
