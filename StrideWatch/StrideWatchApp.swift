import SwiftUI
import WatchConnectivity

@MainActor
final class WatchConnection: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var enabled = false
    @Published private(set) var reachable = false
    @Published private(set) var mode = "idle"
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var meters: Double = 0
    @Published private(set) var steps: Int?
    @Published private(set) var lastUpdate: Date?
    @Published private(set) var message = "Connecting to iPhone…"
    @Published private(set) var busy = false

    override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }

    func command(_ command: String, kind: String = "walk") {
        guard !busy, WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            message = "Open Stride on your iPhone and Watch."; return
        }
        busy = true
        WCSession.default.sendMessage(["command": command, "kind": kind], replyHandler: { [weak self] reply in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                if let error = reply["error"] as? String { self.message = error }
                else { self.apply(reply) }
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.busy = false; self?.message = "No confirmation. Refresh before retrying." }
        })
    }

    private func apply(_ data: [String: Any]) {
        enabled = data["enabled"] as? Bool ?? false
        mode = enabled ? data["mode"] as? String ?? "idle" : "idle"
        elapsed = enabled ? data["elapsed"] as? Double ?? 0 : 0
        meters = enabled ? data["distance"] as? Double ?? 0 : 0
        steps = enabled ? data["steps"] as? Int : nil
        lastUpdate = enabled ? (data["observedAt"] as? Double).map { Date(timeIntervalSince1970: $0) } : nil
        message = enabled ? "iPhone recording · " + mode : "Enable Watch companion on iPhone."
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.reachable = session.isReachable
            self.apply(session.receivedApplicationContext)
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.reachable = session.isReachable }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.apply(applicationContext) }
    }
}

@main
@MainActor
struct StrideWatchApp: App {
    @StateObject private var connection = WatchConnection()
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text("stride.").font(.headline); Spacer(); Image(systemName: connection.reachable ? "iphone.radiowaves.left.and.right" : "iphone.slash") }
                    Text(connection.message).font(.caption2).foregroundStyle(.secondary)
                    if !connection.reachable { Text("Phone unavailable").font(.caption2).foregroundStyle(.secondary) }
                    if connection.enabled {
                        if let updated = connection.lastUpdate { Text("Updated " + updated.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary) }
                        Text(duration(connection.elapsed)).font(.system(size: 31, weight: .bold, design: .rounded)).monospacedDigit()
                        Text((connection.meters / 1000).formatted(.number.precision(.fractionLength(2))) + " km").font(.headline)
                        Text(connection.steps.map { "\($0) steps" } ?? "Steps unavailable").font(.caption)
                        if connection.mode == "idle" {
                            Button("Start walk") { connection.command("start") }.tint(.green)
                            Button("Start run") { connection.command("start", kind: "run") }
                        } else if connection.mode == "recording" {
                            Button("Pause") { connection.command("pause") }
                            Button("Finish") { connection.command("finish") }
                        } else if connection.mode == "paused" || connection.mode == "autoPaused" {
                            Button("Resume") { connection.command("resume") }.tint(.green)
                            Button("Finish") { connection.command("finish") }
                        }
                    }
                    Button("Refresh") { connection.command("status") }
                }.padding(.horizontal, 5)
                    .disabled(connection.busy || !connection.reachable)
            }
        }
    }
    private func duration(_ seconds: Double) -> String {
        let n = max(0, Int(seconds))
        return String(format: "%02d:%02d", n / 60, n % 60)
    }
}
