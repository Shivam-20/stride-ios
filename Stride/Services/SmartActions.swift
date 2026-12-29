import SwiftUI
import CoreMotion
import AppIntents

@MainActor
final class WalkSuggestionStore: ObservableObject {
    @Published private(set) var suggested = false
    @Published private(set) var status = "Off"
    private let manager = CMMotionActivityManager()
    private var running = false
    private var timer: Timer?
    private var walkingSince: Date?
    private var reliable = false
    private var suppressedUntilStopped = false
    private var lastSuggestion: Date?
    private var generation = UUID()

    /// Listen only while the app is active, the user opted in, and no workout is running.
    func configure(enabled: Bool, foreground: Bool, idle: Bool) {
        guard enabled else { stop(); status = "Off"; return }
        guard CMMotionActivityManager.isActivityAvailable() else { stop(); status = "Motion detection unavailable on this device."; return }
        guard CMMotionActivityManager.authorizationStatus() == .authorized else {
            stop(); status = "Enable Motion & Fitness first."; return
        }
        guard foreground, idle else { stop(); status = "Available when Stride is open and idle."; return }
        guard !running else { return }
        running = true
        generation = UUID()
        let token = generation
        status = "Listening for walking while Stride is open."
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            Task { @MainActor in
                guard let self, self.running, self.generation == token, let activity else { return }
                self.receive(activity)
            }
        }
    }

    private func receive(_ activity: CMMotionActivity) {
        timer?.invalidate()
        guard activity.walking, !activity.stationary, !activity.automotive, !activity.cycling, !activity.running,
              activity.confidence != .low else {
            walkingSince = nil; reliable = false; suggested = false; suppressedUntilStopped = false; return
        }
        guard !suppressedUntilStopped else { return }
        // Do not treat motion preceding the foreground observation as recorded exercise.
        if walkingSince == nil { walkingSince = Date() }
        reliable = true
        evaluate()
        guard !suggested, let since = walkingSince else { return }
        let earliest = max(since.addingTimeInterval(WalkSuggestionRule.minimumDuration),
                           lastSuggestion?.addingTimeInterval(WalkSuggestionRule.cooldown) ?? .distantPast)
        timer = Timer.scheduledTimer(withTimeInterval: max(1, earliest.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.evaluate() }
        }
    }

    private func evaluate() {
        guard let since = walkingSince, !suggested,
              WalkSuggestionRule.shouldSuggest(walking: true, reliable: reliable, since: since, now: Date(),
                                                lastSuggestion: lastSuggestion, active: running, idle: running) else { return }
        suggested = true
        lastSuggestion = Date()
    }

    func dismissSuggestion() {
        suggested = false
        timer?.invalidate()
        // Only another detected walking bout can trigger a new suggestion.
        walkingSince = nil
        reliable = false
        suppressedUntilStopped = true
    }

    private func stop() {
        if running { manager.stopActivityUpdates() }
        generation = UUID()
        running = false
        dismissSuggestion()
        suppressedUntilStopped = false
    }
}

@MainActor
final class ShortcutRouter: ObservableObject {
    enum Command: String { case start, pause, finish, today, explore }
    static let shared = ShortcutRouter()
    @Published private(set) var pending: Command?
    private init() {}
    func enqueue(_ command: Command) { pending = command }
    func take() -> Command? { let command = pending; pending = nil; return command }
}

// Foreground app shortcuts intentionally route through the same tracker and authorization
// checks as the ordinary UI. The user must invoke the command; no background recording starts.
struct StartStrideWalk: AppIntent {
    static var title: LocalizedStringResource = "Start Stride walk"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShortcutRouter.shared.enqueue(.start) }
        return .result()
    }
}
struct PauseStrideWalk: AppIntent {
    static var title: LocalizedStringResource = "Pause Stride walk"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShortcutRouter.shared.enqueue(.pause) }
        return .result()
    }
}
struct FinishStrideWalk: AppIntent {
    static var title: LocalizedStringResource = "Finish Stride walk"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShortcutRouter.shared.enqueue(.finish) }
        return .result()
    }
}
struct OpenStrideToday: AppIntent {
    static var title: LocalizedStringResource = "See today's steps"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShortcutRouter.shared.enqueue(.today) }
        return .result()
    }
}
struct OpenStrideExplore: AppIntent {
    static var title: LocalizedStringResource = "Open Stride Explore"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShortcutRouter.shared.enqueue(.explore) }
        return .result()
    }
}

struct StrideShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartStrideWalk(), phrases: ["Start a walk in \(.applicationName)"], shortTitle: "Start walk", systemImageName: "figure.walk")
        AppShortcut(intent: PauseStrideWalk(), phrases: ["Pause my walk in \(.applicationName)"], shortTitle: "Pause walk", systemImageName: "pause.circle")
        AppShortcut(intent: FinishStrideWalk(), phrases: ["Finish my walk in \(.applicationName)"], shortTitle: "Finish walk", systemImageName: "stop.circle")
        AppShortcut(intent: OpenStrideToday(), phrases: ["Show my steps in \(.applicationName)"], shortTitle: "Today's steps", systemImageName: "shoeprints.fill")
        AppShortcut(intent: OpenStrideExplore(), phrases: ["Explore in \(.applicationName)"], shortTitle: "Explore", systemImageName: "map")
    }
}

struct ShortcutSettingsView: View {
    var body: some View {
        List {
            Section("Available app shortcuts") {
                Label("Start a walk in Stride", systemImage: "figure.walk")
                Label("Pause my walk in Stride", systemImage: "pause.circle")
                Label("Finish my walk in Stride", systemImage: "stop.circle")
                Label("Show my steps in Stride", systemImage: "shoeprints.fill")
                Label("Explore in Stride", systemImage: "map")
            }
            Section {
                Text("Find Stride in Apple's Shortcuts app or say a listed phrase to Siri. Workout commands open Stride and obey its location permission checks; step and Explore shortcuts open the corresponding screen. Siri is never required.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }.navigationTitle("Siri & Shortcuts")
    }
}
