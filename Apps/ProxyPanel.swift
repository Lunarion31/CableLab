import SwiftUI

struct ProxyPanel: View {
    @Environment(\.scenePhase) private var phase
    @State private var checking = false
    @State private var proxy: WebProxy?
    @State private var code = ""
    @State private var status = ""
    @State private var generation = UUID()

    var body: some View {
        GroupBox("Browser proxy") {
            VStack(alignment: .leading, spacing: 8) {
                #if os(macOS)
                Text("Browser address · 127.0.0.1:8888")

                SecureField("8-digit phone code", text: $code)
                    .disabled(proxy != nil || checking)
                HStack {
                    if proxy == nil {
                        Button("Connect") { connect() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(checking || code.utf8.count != 8)
                    } else {
                        Button("Open Chrome") {
                            MacLauncher.browse { status = $0 }
                        }.keyboardShortcut(.defaultAction)
                        Button("Disconnect") { stop() }
                    }
                }
                Text("Chrome opens a separate profile. Minimize CableMac to keep browsing.")
                    .font(.caption).foregroundStyle(.secondary)
                #else
                Text("Allow a trusted Mac to browse using this phone’s data plan. Keep this app open.")
                if proxy != nil {
                    Text(code).font(.title.monospacedDigit())
                }
                Button(proxy == nil ? "Start browser proxy" : "Stop browser proxy") {
                    if proxy == nil { start() } else { stop() }
                }
                #endif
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

    #if os(macOS)
    private func connect() {
        let input = code
        let id = UUID()
        generation = id
        checking = true
        status = "Checking phone code…"
        DispatchQueue.global(qos: .userInitiated).async {
            let accepted = (try? WebProxy.checkCode(input, port: 23457)) != nil
            DispatchQueue.main.async {
                guard generation == id else { return }
                checking = false
                if accepted { start() }
                else { status = "Could not pair. Check the cable and the code on CablePhone." }
            }
        }
    }
    #endif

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
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = true
            #endif
            status = "Listening on port \(port)"
        } catch ProxyError.invalid {
            status = "Enter the eight digits shown on the phone."
        } catch {
            status = "Cannot listen on port \(port). Check whether it is already in use."
        }
    }

    private func stop() {
        generation = UUID()
        checking = false
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        proxy?.stop()
        proxy = nil
        status = ""
        code = ""
    }
}
