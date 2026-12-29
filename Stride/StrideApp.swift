import SwiftUI

@main
@MainActor
struct StrideApp: App {
    @StateObject private var motion = DailyMotionStore()
    @StateObject private var tracker = WalkTracker()
    @StateObject private var history = WorkoutStore()
    @StateObject private var membership = MembershipStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(motion)
                .environmentObject(tracker)
                .environmentObject(history)
                .environmentObject(membership)
                .tint(Theme.accent)
                .onAppear {
                    motion.archiveReading = { [weak history = history] date, steps, distance, floors in
                        history?.recordDaily(date: date, steps: steps, distanceMeters: distance, floors: floors)
                    }
                    membership.start(store: history)
                    motion.refreshIfAllowed()
                    tracker.reconcile(with: history)
                }
                .onChange(of: history.revision) { _, _ in membership.scheduleSync() }
                .onChange(of: scenePhase) { _, phase in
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
}
