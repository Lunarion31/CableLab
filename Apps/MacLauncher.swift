#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class MacLauncher: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var message = "Starting USB bridge…"
    private var process: Process?

    func start() {
        guard process == nil else { return }
        let paths = ["/opt/homebrew/bin/iproxy", "/usr/local/bin/iproxy"]
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            message = "Install the USB helper once in Terminal with brew install libusbmuxd, then click Retry."
            return
        }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: path)
        child.arguments = ["-l", "-s", "127.0.0.1", "23456:23456", "23457:23457"]
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                guard let self, self.process === finished else { return }
                self.process = nil
                self.running = false
                self.message = "USB helper exited. Stop any old iproxy running on ports 23456 or 23457, then click Retry."
            }
        }
        do {
            try child.run()
            process = child
            running = true
            message = "USB bridge running"
        } catch {
            message = "Could not start iproxy. \(error.localizedDescription)"
        }
    }

    func stop() {
        let child = process
        process = nil
        running = false
        if let child, child.isRunning { child.terminate() }
    }

    static func browse(completion: @escaping (String) -> Void) {
        let workspace = NSWorkspace.shared
        guard let chrome = workspace.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            completion("Chrome was not found. Use an HTTP and HTTPS proxy at 127.0.0.1:8888 in Firefox.")
            return
        }
        let profile = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CableLab-Chrome")
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--user-data-dir=\(profile.path)", "--proxy-server=http://127.0.0.1:8888",
                            "--new-window", "https://example.com/"]
        workspace.openApplication(at: chrome, configuration: config) { _, error in
            if let error {
                DispatchQueue.main.async { completion(error.localizedDescription) }
            }
        }
    }
}

final class MacDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
#endif
