import Foundation

enum ProxyError: Error { case invalid, unavailable, stopped }

struct WebRequest {
    let host: String
    let port: UInt16
    let initial: Data

    // The phone parses the browser request itself. Never trust a destination
    // supplied separately by the desktop.
    init(header: Data) throws {
        guard let raw = String(data: header, encoding: .utf8) else { throw ProxyError.invalid }
        var lines = raw.components(separatedBy: "\r\n")
        let parts = lines.removeFirst().components(separatedBy: " ")
        guard parts.count == 3, ["HTTP/1.0", "HTTP/1.1"].contains(parts[2]),
              parts[1].utf8.allSatisfy({ (33...126).contains($0) }) else { throw ProxyError.invalid }
        let target = parts[1]
        if parts[0] == "CONNECT" {
            guard target.hasSuffix(":443") else { throw ProxyError.invalid }
            host = String(target.dropLast(4))
            port = 443
            initial = Data()
        } else {
            guard ["GET", "HEAD"].contains(parts[0]), target.hasPrefix("http://"),
                  !target.contains("#"), !target.contains("\\") else { throw ProxyError.invalid }
            let rest = target.dropFirst(7)
            let authority = rest.prefix { $0 != "/" && $0 != "?" }
            host = String(authority.hasSuffix(":80") ? authority.dropLast(3) : authority)
            port = 80
            let path = rest.dropFirst(authority.count)
            var request = "\(parts[0]) \(path.first == "/" ? "" : "/")\(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n"
            for line in lines where !line.isEmpty {
                guard let colon = line.firstIndex(of: ":"),
                      !line.contains("\r"), !line.contains("\n"), !line.utf8.contains(0)
                else { throw ProxyError.invalid }
                let key = line[..<colon].lowercased()
                guard !key.isEmpty, key.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
                      !["transfer-encoding", "content-length", "upgrade", "expect"].contains(key)
                else { throw ProxyError.invalid }
                if !["host", "connection", "keep-alive", "te", "trailer"].contains(key), !key.hasPrefix("proxy-") {
                    request += line + "\r\n"
                }
            }
            initial = Data((request + "\r\n").utf8)
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, labels.count >= 2,
              labels.last?.contains(where: { $0.isLetter }) == true,
              !host.lowercased().hasSuffix(".local"),
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                  label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { throw ProxyError.invalid }
    }

    static func publicIP(_ b: [UInt8]) -> Bool {
        if b.count == 16 {
            // Global unicast only. Exclude transition and documentation ranges.
            return b[0] & 0xe0 == 0x20 && !b.starts(with: [0x20, 2]) &&
                !b.starts(with: [0x20, 1, 0, 0]) && !b.starts(with: [0x20, 1, 13, 184])
        }
        guard b.count == 4, b[0] < 224, ![0,10,127].contains(b[0]) else { return false }
        switch b[0] {
        case 100: return !(64...127).contains(b[1])
        case 169: return b[1] != 254
        case 172: return !(16...31).contains(b[1])
        case 192: return b[1] != 168 && !b.starts(with: [192,0,0]) && !b.starts(with: [192,0,2]) && !b.starts(with: [192,88,99])
        case 198: return ![18,19].contains(b[1]) && !b.starts(with: [198,51,100])
        case 203: return !b.starts(with: [203,0,113])
        default: return true
        }
    }
}
