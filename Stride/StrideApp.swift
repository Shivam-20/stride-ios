import SwiftUI

@main
@MainActor
struct StrideApp: App {
    @StateObject private var motion = DailyMotionStore()
    @StateObject private var tracker = WalkTracker()
    @StateObject private var history = WorkoutStore()
    @StateObject private var membership = MembershipStore()
    @StateObject private var companion = DeviceCompanionStore()
    @StateObject private var suggestion = WalkSuggestionStore()
    @StateObject private var offlineMaps = OfflineMapStore()
    @StateObject private var adventures = AdventureStore()
    @AppStorage(StrideAppearance.key) private var appearance: StrideAppearance = .system
    @AppStorage("stride.walkSuggestions") private var walkSuggestions = false
    @AppStorage("stride.widgetSharing") private var widgetSharing = false
    @AppStorage("stride.liveActivities") private var liveActivities = false
    @AppStorage("stride.watchCompanion") private var watchCompanion = false
    @AppStorage("stepGoal") private var goal = 8000
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(appearance)
                .preferredColorScheme(appearance.scheme)
                .environmentObject(motion)
                .environmentObject(tracker)
                .environmentObject(history)
                .environmentObject(membership)
                .environmentObject(companion)
                .environmentObject(suggestion)
                .environmentObject(offlineMaps)
                .environmentObject(adventures)
                .tint(Theme.accent)
                .onAppear {
                    motion.archiveReading = { [weak history = history] date, steps, distance, floors in
                        history?.recordDaily(date: date, steps: steps, distanceMeters: distance, floors: floors)
                    }
                    companion.attach(tracker: tracker, history: history, motion: motion)
                    companion.setForeground(scenePhase == .active)
                    membership.start(store: history)
                    motion.refreshIfAllowed()
                    tracker.reconcile(with: history)
                    configureSuggestion()
                }
                .onChange(of: history.revision) { _, _ in membership.scheduleSync(); companion.refresh() }
                .onChange(of: history.workoutRevision) { _, _ in companion.refresh(force: true) }
                .onChange(of: tracker.mode) { _, _ in companion.refresh(force: true); configureSuggestion() }
                .onChange(of: tracker.awaitingPermission) { _, _ in configureSuggestion() }
                .onChange(of: walkSuggestions) { _, _ in configureSuggestion() }
                .onChange(of: motion.authorization) { _, _ in configureSuggestion() }
                .onChange(of: tracker.elapsed) { _, _ in companion.refresh() }
                .onChange(of: motion.steps) { _, _ in companion.refresh() }
                .onChange(of: goal) { _, _ in companion.refresh(force: true) }
                .onChange(of: widgetSharing) { _, _ in companion.refresh(force: true) }
                .onChange(of: liveActivities) { _, _ in companion.refresh(force: true) }
                .onChange(of: watchCompanion) { _, _ in companion.refresh(force: true) }
                .onChange(of: scenePhase) { _, phase in
                    companion.setForeground(phase == .active)
                    configureSuggestion()
                    if phase == .active {
                        motion.refreshIfAllowed()
                        tracker.reconcile(with: history)
                        tracker.refreshAuthorization()
                        Task { await membership.refreshEntitlements(); membership.scheduleSync() }
                    } else if phase == .background {
                        tracker.saveCheckpoint(force: true)
                    }
                }
        }
    }

    private func configureSuggestion() {
        suggestion.configure(enabled: walkSuggestions, foreground: scenePhase == .active, idle: tracker.mode == .idle && !tracker.awaitingPermission)
    }
}
