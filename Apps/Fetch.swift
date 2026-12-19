#if os(iOS)
import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

func fetchExample() async -> Frame {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForResource = 15
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    let client = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { client.invalidateAndCancel() }
    do {
        let (bytes, response) = try await client.bytes(from: URL(string: "https://example.com/")!)
        guard let http = response as? HTTPURLResponse else { throw WireError.unexpected }
        var data = Data("HTTP \(http.statusCode)\n\n".utf8)
        for try await byte in bytes {
            guard data.count < Frame.limit else { throw WireError.oversized }
            data.append(byte)
        }
        return Frame(.response, data)
    } catch {
        return Frame(.failure, Data("Fetch failed: \(error)".utf8))
    }
}
#endif
