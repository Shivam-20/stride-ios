import Foundation
import SwiftUI
import ActivityKit
import WidgetKit
import WatchConnectivity

@MainActor
final class DeviceCompanionStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var watchAvailable = false
    @Published private(set) var watchMessage = "Watch companion is off."
    @Published private(set) var widgetMessage = "Widget sharing is off."
    @Published private(set) var liveMessage = "Live Activities are off."
    private weak var tracker: WalkTracker?
    private weak var history: WorkoutStore?
    private weak var life: LifeStore?
    private weak var motion: DailyMotionStore?
    private var foreground = false
    private var lastWatch = Date.distantPast
    private var lastWidget = Date.distantPast
    private var lastLive = Date.distantPast
    private var liveUpdating = false
    private var livePending = false
    private var activated = false
    private let defaults = UserDefaults.standard

    func attach(tracker: WalkTracker, history: WorkoutStore, motion: DailyMotionStore, life: LifeStore) {
        self.tracker = tracker; self.history = history; self.motion = motion; self.life = life
        if !activated && WCSession.isSupported() {
            activated = true
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func setForeground(_ foreground: Bool) {
        self.foreground = foreground
        refresh(force: true)
    }

    func refresh(force: Bool = false) {
        guard let tracker, let history, let motion else { return }
        let now = Date()
        if force || now.timeIntervalSince(lastWidget) > 60 {
            lastWidget = now
            if defaults.bool(forKey: "stride.widgetSharing") {
                let goal = max(1, defaults.object(forKey: "stepGoal") as? Int ?? 8000)
                let steps = Engagement.dailySteps(history.archive, todaySteps: motion.steps)
                let snapshot = WidgetSnapshot(date: Calendar.current.startOfDay(for: now), savedAt: now,
                    steps: motion.steps, goal: goal, streak: Engagement.streaks(steps, goal: goal, recoveryDays: life?.state.recoveryDays ?? []).current,
                    cells: history.exploration.count)
                do {
                    try WidgetSnapshotFile.save(snapshot)
                    widgetMessage = "Widget data saved on this iPhone."
                    WidgetCenter.shared.reloadAllTimelines()
                } catch { widgetMessage = "App Group not configured. See the setup instructions." }
            } else if force {
                do {
                    try WidgetSnapshotFile.clear()
                    WidgetCenter.shared.reloadAllTimelines()
                    widgetMessage = "Widget sharing is off. iOS controls refresh timing."
                } catch { widgetMessage = "Couldn't clear the previous widget snapshot; retry." }
            }
        }
        if WCSession.isSupported() && WCSession.default.activationState == .activated {
            let session = WCSession.default
            watchAvailable = session.isPaired && session.isWatchAppInstalled
            if force || now.timeIntervalSince(lastWatch) > 5 {
                lastWatch = now
                let payload = snapshot()
                do {
                    if watchAvailable { try session.updateApplicationContext(payload) }
                    watchMessage = !defaults.bool(forKey: "stride.watchCompanion") ? "Watch companion is off."
                        : (watchAvailable ? (session.isReachable ? "Watch reachable" : "Watch paired; open Stride on it") : "Install Stride on your paired Apple Watch.")
                } catch { watchMessage = "Watch connection unavailable." }
            }
        }
        if force || now.timeIntervalSince(lastLive) > 15 ||
            (!Activity<StrideLiveAttributes>.activities.isEmpty && tracker.mode == .idle) {
            lastLive = now
            queueLiveRefresh()
        }
    }

    private func snapshot() -> [String: Any] {
        guard defaults.bool(forKey: "stride.watchCompanion"), let tracker else {
            return ["enabled": false, "mode": "idle"]
        }
        var result: [String: Any] = [
            "enabled": true, "mode": String(describing: tracker.mode),
            "elapsed": tracker.elapsed, "distance": tracker.distanceMeters,
            "kind": tracker.activityKind.name, "observedAt": Date().timeIntervalSince1970
        ]
        if let steps = tracker.steps { result["steps"] = steps }
        return result
    }

    private func queueLiveRefresh() {
        if liveUpdating { livePending = true; return }
        liveUpdating = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            repeat {
                self.livePending = false
                await self.refreshLiveActivity()
            } while self.livePending
            self.liveUpdating = false
        }
    }

    private func refreshLiveActivity() async {
        let enabled = defaults.bool(forKey: "stride.liveActivities") && ActivityAuthorizationInfo().areActivitiesEnabled
        guard enabled, let tracker, let id = tracker.activeWorkoutID, tracker.mode != .idle else {
            for activity in Activity<StrideLiveAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            liveMessage = enabled ? "Live Activities ready for your next activity." : "Live Activities are off or disabled by iOS."
            return
        }
        let isRecording = tracker.mode == .recording
        let state = StrideLiveAttributes.ContentState(status: isRecording ? "Recording" : (tracker.mode == .finishing ? "Saving" : "Paused"),
            elapsed: tracker.elapsed, timerAnchor: isRecording ? Date().addingTimeInterval(-tracker.elapsed) : nil,
            distanceMeters: tracker.distanceMeters, steps: tracker.steps)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(75))
        for activity in Activity<StrideLiveAttributes>.activities where activity.attributes.workID != id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        if let activity = Activity<StrideLiveAttributes>.activities.first(where: { $0.attributes.workID == id }) {
            await activity.update(content)
            liveMessage = "Live Activity updated."
        } else if foreground {
            do {
                _ = try Activity<StrideLiveAttributes>.request(
                    attributes: StrideLiveAttributes(workID: id, activityName: tracker.activityKind.name),
                    content: content, pushType: nil)
                liveMessage = "Live Activity started."
            } catch { liveMessage = "Live Activity could not start. Check iOS permissions." }
        } else { liveMessage = "Open Stride to begin the Live Activity." }
    }

    // Watch commands are immediate only, never queued for background delivery.
    private func handle(_ message: [String: Any]) -> [String: Any] {
        guard defaults.bool(forKey: "stride.watchCompanion"), let tracker, let history,
              let command = message["command"] as? String else { return ["error": "Enable the Watch companion on iPhone."] }
        switch command {
        case "status": break
        case "start":
            guard foreground, tracker.hasLocationPermission, tracker.mode == .idle else {
                return ["error": "Open Stride on iPhone and verify Location access before starting."]
            }
            let kind: ActivityKind = message["kind"] as? String == "run" ? .run : .walk
            tracker.start(kind: kind, autoPause: defaults.bool(forKey: "automaticPause"))
        case "pause":
            guard tracker.mode == .recording || tracker.mode == .autoPaused else { return ["error": "No recording to pause."] }
            tracker.pause()
        case "resume":
            guard foreground, tracker.hasLocationPermission, tracker.mode == .paused || tracker.mode == .autoPaused else {
                return ["error": "Open Stride on iPhone to resume with Location access."]
            }
            tracker.resume()
        case "finish":
            guard tracker.mode == .recording || tracker.mode == .paused || tracker.mode == .autoPaused else { return ["error": "No active recording."] }
            tracker.finish(to: history)
        default: return ["error": "Unknown command."]
        }
        refresh(force: true)
        return snapshot()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.refresh(force: true) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh(force: true) }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh(force: true) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in replyHandler(self.handle(message)) }
    }
}
