import SwiftUI

@main
struct CableLab: App {
    var body: some Scene {
        #if os(macOS)
        Window("CableLab", id: "main") { Dashboard() }
        #else
        WindowGroup { Dashboard() }
        #endif
    }
}

struct Dashboard: View {
    @StateObject private var session = Session()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("CableLab", systemImage: "cable.connector").font(.largeTitle.bold())
            ProxyPanel()
            HStack {
                Circle().fill(session.connected ? Color.green : Color.orange).frame(width: 10, height: 10)
                Text(session.status)
            }
            Text("Completed exchanges including heartbeats · \(session.completed)")
                .font(.caption.monospacedDigit())
            #if os(macOS)
            Text("Start iproxy -l 23456:23456 23457:23457 and keep the iPhone app open.")
            HStack {
                Button("Latency") { session.job = .latency }
                Button("Throughput") { session.job = .throughput }
                Button("Fetch example.com") { session.job = .fetch }
            }
            .disabled(!session.connected || session.job != nil)
            ScrollView {
                Text(session.result).font(.system(.body, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 470, minHeight: 190)
            #else
            Text("Keep this screen open and connect to a trusted Mac with a USB data cable.")
            Text("The Mac can request https://example.com/ using this phone’s network. Data charges may apply.")
            #endif
        }
        .padding(24)
        .task { await session.run() }
    }
}
