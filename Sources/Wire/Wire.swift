import Foundation

enum WireError: Error { case invalidHeader, oversized, unexpected, disconnected }

enum Kind: UInt8 {
    case hello = 1, welcome, ping, pong, echo, echoed, fetch, response, failure
}

struct Frame: Equatable {
    static let limit = 512 * 1024
    static let headerSize = 8
    let kind: Kind
    let body: Data

    init(_ kind: Kind, _ body: Data = Data()) {
        self.kind = kind
        self.body = body
    }

    func encoded() throws -> Data {
        guard body.count <= Self.limit else { throw WireError.oversized }
        var bytes = Data([67, 76, 1, kind.rawValue])
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { bytes.append(contentsOf: $0) }
        bytes.append(body)
        return bytes
    }

    static func header(_ bytes: Data) throws -> (Kind, Int) {
        guard bytes.count == headerSize, bytes.prefix(3) == Data([67, 76, 1]),
              let kind = Kind(rawValue: bytes[bytes.startIndex + 3]) else {
            throw WireError.invalidHeader
        }
        let size = bytes.suffix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard size <= limit else { throw WireError.oversized }
        return (kind, size)
    }

    func reply() throws -> Frame {
        switch kind {
        case .ping where body.isEmpty: return Frame(.pong)
        case .echo: return Frame(.echoed, body)
        default: throw WireError.unexpected
        }
    }
}

protocol ByteStream {
    func read(upTo count: Int) async throws -> Data
    func write(_ bytes: Data) async throws
}

extension ByteStream {
    private func exact(_ count: Int) async throws -> Data {
        var result = Data()
        while result.count < count {
            let bytes = try await read(upTo: count - result.count)
            guard !bytes.isEmpty else { throw WireError.disconnected }
            result.append(bytes)
        }
        return result
    }

    func receive() async throws -> Frame {
        let (kind, length) = try Frame.header(await exact(Frame.headerSize))
        return Frame(kind, try await exact(length))
    }

    func exchange(_ request: Frame, expecting kind: Kind) async throws -> Data {
        try await write(request.encoded())
        let response = try await receive()
        guard response.kind == kind else { throw WireError.unexpected }
        return response.body
    }
}
