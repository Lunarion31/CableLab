import SwiftUI

@main
struct CableLab: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacDelegate.self) private var delegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("CableLab", id: "main") { Dashboard() }
            .windowResizability(.contentSize)
        #else
        WindowGroup { Dashboard() }
        #endif
    }
}

struct Dashboard: View {
    @StateObject private var session = Session()
    #if os(macOS)
    @StateObject private var launcher = MacLauncher()
    @State private var diagnostics = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("CableLab", systemImage: "cable.connector").font(.largeTitle.bold())
            #if os(macOS)
            if launcher.running {
                connection
                Text("Open CablePhone and tap Start browser proxy. Enter the code below.")
                ProxyPanel()
                DisclosureGroup("Connection tests", isExpanded: $diagnostics) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button("Latency") { session.job = .latency }
                            Button("Throughput") { session.job = .throughput }
                            Button("Fetch example.com") { session.job = .fetch }
                        }
                        .disabled(!session.connected || session.job != nil)
                        ScrollView {
                            Text(session.result).font(.system(.body, design: .monospaced))
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(height: 150)
                    }.padding(.top, 8)
                }
            } else {
                Text(launcher.message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Button("Retry") { launcher.start() }
            }
            #else
            connection
            ProxyPanel()
            Text("Keep this screen open and connect to a trusted Mac with a USB data cable.")
            Text("The Mac can request https://example.com/ using this phone’s network. Data charges may apply.")
            #endif
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 540, alignment: .leading)
        .onAppear { launcher.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            launcher.stop()
        }
        .onDisappear { launcher.stop() }
        .task(id: launcher.running) {
            if launcher.running { await session.run() }
        }
        #else
        .task { await session.run() }
        #endif
    }

    private var connection: some View {
        HStack {
            Circle().fill(session.connected ? Color.green : Color.orange).frame(width: 10, height: 10)
            Text(session.status)
            Spacer()
            Text("\(session.completed) exchanges").font(.caption.monospacedDigit())
        }
    }
}
