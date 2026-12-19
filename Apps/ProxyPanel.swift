import SwiftUI

struct ProxyPanel: View {
    @Environment(\.scenePhase) private var phase
    @State private var proxy: WebProxy?
    @State private var code = ""
    @State private var status = ""
    @State private var generation = UUID()

    var body: some View {
        GroupBox("Browser proxy") {
            VStack(alignment: .leading, spacing: 8) {
                #if os(macOS)
                Text("Browser address · 127.0.0.1:8888")
                Text("Forward USB port 23457 with iproxy first.")
                SecureField("8-digit phone code", text: $code)
                    .disabled(proxy != nil)
                #else
                Text("Allow a trusted Mac to browse using this phone’s data plan. Keep this app open.")
                if proxy != nil {
                    Text(code).font(.title.monospacedDigit())
                }
                #endif
                Button(proxy == nil ? "Start browser proxy" : "Stop browser proxy") {
                    if proxy == nil { start() } else { stop() }
                }
                Text(status).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
        .onDisappear { stop() }
        .onChange(of: phase) { value in
            #if os(iOS)
            if value == .background { stop() }
            #endif
        }
    }

    private func start() {
        #if os(macOS)
        let role = WebProxy.Role.desktop(bridge: 23457)
        let port: UInt16 = 8888
        #else
        code = String(Int.random(in: 10000000...99999999))
        let role = WebProxy.Role.phone
        let port: UInt16 = 23457
        #endif
        let id = UUID()
        generation = id
        do {
            proxy = try WebProxy(role: role, port: port, code: code) { message in
                DispatchQueue.main.async {
                    if generation == id { status = message }
                }
            }
            status = "Listening on port \(port)"
        } catch ProxyError.invalid {
            status = "Enter the eight digits shown on the phone."
        } catch {
            status = "Cannot listen on port \(port). Check whether it is already in use."
        }
    }

    private func stop() {
        generation = UUID()
        proxy?.stop()
        proxy = nil
        status = ""
        code = ""
    }
}
