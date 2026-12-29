import CoreLocation
import CoreMotion
import Foundation
import SwiftUI

@MainActor
final class WalkTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Mode { case idle, recording, paused, autoPaused, finishing }

    @Published private(set) var mode = Mode.idle
    @Published private(set) var segments: [RouteSegment] = []
    @Published private(set) var distanceMeters: Double = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var steps: Int?
    @Published private(set) var authorization = CLAuthorizationStatus.notDetermined
    @Published private(set) var gpsMessage = "Ready to record"
    @Published private(set) var awaitingPermission = false
    @Published private(set) var location: CLLocation?

    @Published private(set) var checkpointWarning: String?
    @Published private(set) var activityKind: ActivityKind = .walk
    @Published private(set) var autoPauseEnabled = false
    private var stationarySince: Date?
    private var movingSince: Date?
    private var lastSpeedSample: Date?

    var elevationGain: Double? { RouteAnalysis.elevationGain(segments) }

    private struct MotionInterval: Codable {
        let start: Date
        let end: Date
        let fallbackSteps: Int?
    }

    private struct Draft: Codable {
        let workoutID: UUID
        let startedAt: Date
        let savedAt: Date
        let duration: TimeInterval
        let distance: Double
        let segments: [RouteSegment]
        let intervals: [MotionInterval]
        let kind: ActivityKind?
        let autoPause: Bool?
    }

    private var workoutID: UUID?
    var activeWorkoutID: UUID? { workoutID }
    private var lastCheckpoint = Date.distantPast
    private var draftWriteBlocked = false
    private let manager = CLLocationManager()
    private let motion = CMPedometer()
    private let queryMotion = CMPedometer()
    private var workoutStart: Date?
    private var segmentStart: Date?
    private var settledDuration: TimeInterval = 0
    private var intervals: [MotionInterval] = []
    private var segmentSteps: Int?
    private var segmentToken = UUID()
    private var timer: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 4
        // Keep updates active for an explicitly started walk.
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
        recoverDraft()
    }

    var hasLocationPermission: Bool {
        authorization == .authorizedAlways || authorization == .authorizedWhenInUse
    }

    func refreshAuthorization() {
        authorization = manager.authorizationStatus
        if !hasLocationPermission && (mode == .recording || mode == .autoPaused) {
            pause()
            gpsMessage = "Location access lost. Activity paused."
        }
        tick()
    }

    func start(kind: ActivityKind = .walk, autoPause: Bool = false) {
        guard mode == .idle, !awaitingPermission else { return }
        activityKind = kind
        autoPauseEnabled = autoPause
        refreshAuthorization()
        switch authorization {
        case .notDetermined:
            awaitingPermission = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginNewWalk()
        case .denied, .restricted:
            gpsMessage = "Allow Location in Settings to record a route."
        @unknown default:
            gpsMessage = "Location access is unavailable."
        }
    }

    private func beginNewWalk() {
        workoutID = UUID()
        workoutStart = Date()
        segments = []
        intervals = []
        distanceMeters = 0
        elapsed = 0
        settledDuration = 0
        location = nil
        steps = nil
        openSegment()
    }

    private func openSegment() {
        let start = Date()
        segmentStart = start
        segments.append(RouteSegment())
        segmentSteps = nil
        mode = .recording
        gpsMessage = "Acquiring GPS…"
        stationarySince = nil
        movingSince = nil
        lastSpeedSample = nil
        manager.distanceFilter = autoPauseEnabled ? kCLDistanceFilterNone : 4
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()

        let token = UUID()
        segmentToken = token
        if CMPedometer.isStepCountingAvailable(),
           CMPedometer.authorizationStatus() != .denied,
           CMPedometer.authorizationStatus() != .restricted {
            motion.startUpdates(from: start) { [weak self] data, error in
                DispatchQueue.main.async {
                    guard let self, self.mode == .recording, self.segmentToken == token else { return }
                    if let data, error == nil {
                        self.segmentSteps = data.numberOfSteps.intValue
                        self.updateSteps()
                        self.saveCheckpoint()
                    }
                }
            }
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        saveCheckpoint(force: true)
    }

    private func tick() {
        if let segmentStart, mode == .recording {
            elapsed = settledDuration + max(0, Date().timeIntervalSince(segmentStart))
            saveCheckpoint()
        } else {
            elapsed = settledDuration
        }
    }

    private func updateSteps() {
        let completed = intervals.compactMap(\.fallbackSteps)
        if completed.count == intervals.count, let segmentSteps {
            steps = completed.reduce(0, +) + segmentSteps
        } else if segmentStart == nil, !completed.isEmpty, completed.count == intervals.count {
            steps = completed.reduce(0, +)
        } else if intervals.isEmpty, let segmentSteps {
            steps = segmentSteps
        } else {
            steps = nil
        }
    }

    private func closeSegment(at end: Date = Date(), keepGPS: Bool = false) {
        guard let start = segmentStart else { return }
        settledDuration += max(0, end.timeIntervalSince(start))
        intervals.append(MotionInterval(start: start, end: end, fallbackSteps: segmentSteps))
        segmentStart = nil
        segmentSteps = nil
        segmentToken = UUID()
        motion.stopUpdates()
        if !keepGPS { stopGPS() }
        timer?.invalidate()
        timer = nil
        elapsed = settledDuration
        updateSteps()
    }

    private func stopGPS() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        stationarySince = nil
        movingSince = nil
        lastSpeedSample = nil
    }

    func pause() {
        guard mode == .recording || mode == .autoPaused else { return }
        if mode == .recording { closeSegment() } else { stopGPS() }
        mode = .paused
        gpsMessage = "Paused"
        saveCheckpoint(force: true)
    }

    func resume() {
        guard mode == .paused || mode == .autoPaused else { return }
        refreshAuthorization()
        guard hasLocationPermission else {
            gpsMessage = "Allow Location in Settings before resuming."
            return
        }
        openSegment()
    }

    func finish(to store: WorkoutStore) {
        guard mode == .recording || mode == .paused || mode == .autoPaused, let startedAt = workoutStart, let id = workoutID else { return }
        let endedAt = Date()
        if mode == .recording { closeSegment(at: endedAt) } else if mode == .autoPaused { stopGPS() }
        mode = .finishing
        gpsMessage = "Saving activity…"
        saveCheckpoint(force: true)
        let duration = settledDuration
        let meters = distanceMeters
        let route = segments.filter { !$0.points.isEmpty }
        let recordedIntervals = intervals
        let kind = activityKind

        Task { @MainActor in
            let finalSteps = await resolveSteps(recordedIntervals)
            let workout = Workout(id: id, startedAt: startedAt, endedAt: endedAt,
                                  duration: duration, steps: finalSteps,
                                  distanceMeters: meters, segments: route, kind: kind)
            if store.add(workout) {
                removeDraft()
                reset()
                gpsMessage = "Activity saved"
            } else {
                // Keep the session intact and retry using the same stable identifier.
                mode = .paused
                gpsMessage = "Could not save. Tap Finish to retry."
                saveCheckpoint(force: true)
            }
        }
    }

    private func resolveSteps(_ recorded: [MotionInterval]) async -> Int? {
        guard !recorded.isEmpty, CMPedometer.isStepCountingAvailable() else { return nil }
        var total = 0
        for interval in recorded {
            var value = interval.fallbackSteps
            if CMPedometer.authorizationStatus() == .authorized, interval.start >= Date().addingTimeInterval(-7 * 86400) {
                let queried: Int? = await withCheckedContinuation { continuation in
                    queryMotion.queryPedometerData(from: interval.start, to: interval.end) { data, error in
                        continuation.resume(returning: error == nil ? data?.numberOfSteps.intValue : nil)
                    }
                }
                value = queried ?? value
            }
            guard let value else { return nil }
            total += value
        }
        return total
    }

    func discard() {
        guard mode == .recording || mode == .paused || mode == .autoPaused else { return }
        if mode == .recording { closeSegment() } else if mode == .autoPaused { stopGPS() }
        removeDraft()
        reset()
        gpsMessage = "Ready to record"
    }

    private func reset() {
        mode = .idle
        workoutID = nil
        workoutStart = nil
        segmentStart = nil
        segmentSteps = nil
        intervals = []
        segments = []
        distanceMeters = 0
        settledDuration = 0
        elapsed = 0
        steps = nil
        location = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.refreshAuthorization()
            guard self.awaitingPermission, self.authorization != .notDetermined else { return }
            self.awaitingPermission = false
            if self.hasLocationPermission {
                self.beginNewWalk()
            } else {
                self.gpsMessage = "Location access is needed to record a walk."
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.accept(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.mode == .recording || self.mode == .autoPaused else { return }
            if (error as? CLError)?.code == .denied {
                self.pause()
                self.refreshAuthorization()
                self.gpsMessage = "Location access lost. Activity paused."
            } else {
                self.stationarySince = nil
                self.movingSince = nil
                self.lastSpeedSample = nil
                self.gpsMessage = self.mode == .autoPaused ? "Auto-paused · waiting for GPS" : "Waiting for a reliable GPS fix…"
            }
        }
    }

    private func accept(_ locations: [CLLocation]) {
        guard mode == .recording || mode == .autoPaused else { return }
        for fix in locations {
            guard CLLocationCoordinate2DIsValid(fix.coordinate),
                  fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 35,
                  abs(fix.timestamp.timeIntervalSinceNow) <= 30 else { continue }

            // GPS speed samples drive optional auto-pause. Never infer stationary
            // from stale, absent or inaccurate GPS observations.
            if autoPauseEnabled {
                evaluateMotion(fix)
            }
            guard mode == .recording, let started = segmentStart,
                  fix.timestamp >= started, !segments.isEmpty else { continue }
            let index = segments.count - 1

            if let last = segments[index].points.last {
                let time = fix.timestamp.timeIntervalSince(last.timestamp)
                guard time > 0 else { continue }
                let meters = fix.distance(from: last.location)
                guard meters >= 4 else {
                    location = fix
                    gpsMessage = "GPS connected"
                    continue
                }
                // Reject implausible jumps when recording walks.
                guard meters / time <= 12 else { continue }
                distanceMeters += meters
            }
            segments[index].points.append(RoutePoint(location: fix))
            location = fix
            gpsMessage = "GPS connected"
        }
        saveCheckpoint()
    }

    private func evaluateMotion(_ fix: CLLocation) {
        guard fix.horizontalAccuracy <= 20, fix.speed >= 0,
              fix.speedAccuracy >= 0, fix.speedAccuracy <= 1.5,
              abs(fix.timestamp.timeIntervalSinceNow) <= 5 else {
            stationarySince = nil
            movingSince = nil
            lastSpeedSample = nil
            return
        }
        if let previous = lastSpeedSample {
            if fix.timestamp <= previous { return }
            if fix.timestamp.timeIntervalSince(previous) > 8 {
                stationarySince = nil
                movingSince = nil
            }
        }
        lastSpeedSample = fix.timestamp
        switch mode {
        case .recording:
            guard fix.speed <= 0.45 else { stationarySince = nil; return }
            if stationarySince == nil { stationarySince = fix.timestamp }
            if let start = stationarySince, fix.timestamp.timeIntervalSince(start) >= 25 {
                closeSegment(keepGPS: true)
                mode = .autoPaused
                movingSince = nil
                gpsMessage = "Auto-paused · move to resume"
                saveCheckpoint(force: true)
            }
        case .autoPaused:
            guard fix.speed >= 0.85 else { movingSince = nil; return }
            if movingSince == nil { movingSince = fix.timestamp }
            if let start = movingSince, fix.timestamp.timeIntervalSince(start) >= 4 {
                resume()
            }
        default: break
        }
    }

    private func draftURL() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("Stride", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("unfinished-v1.json")
    }

    /// Capture recording only through this moment. A restored walk always starts paused.
    func saveCheckpoint(force: Bool = false) {
        guard mode != .idle, let id = workoutID, let started = workoutStart, !draftWriteBlocked else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastCheckpoint) >= 10 else { return }
        lastCheckpoint = now
        var savedIntervals = intervals
        var duration = settledDuration
        if let segmentStart {
            duration += max(0, now.timeIntervalSince(segmentStart))
            savedIntervals.append(MotionInterval(start: segmentStart, end: now, fallbackSteps: segmentSteps))
        }
        let draft = Draft(workoutID: id, startedAt: started, savedAt: now, duration: duration,
                          distance: distanceMeters, segments: segments, intervals: savedIntervals,
                          kind: activityKind, autoPause: autoPauseEnabled)
        do {
            try JSONEncoder().encode(draft).write(to: draftURL(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            checkpointWarning = nil
        } catch {
            checkpointWarning = "Recovery checkpoint could not be saved. Keep Stride open until you finish."
        }
    }

    private func recoverDraft() {
        do {
            let url = try draftURL()
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            let draft = try JSONDecoder().decode(Draft.self, from: Data(contentsOf: url))
            activityKind = draft.kind ?? .walk
            autoPauseEnabled = draft.autoPause ?? false
            workoutID = draft.workoutID
            workoutStart = draft.startedAt
            distanceMeters = draft.distance
            settledDuration = draft.duration
            elapsed = draft.duration
            segments = draft.segments
            intervals = draft.intervals
            updateSteps()
            mode = .paused
            lastCheckpoint = draft.savedAt
            gpsMessage = "Unfinished activity recovered. Resume or finish."
        } catch {
            draftWriteBlocked = true
            checkpointWarning = "An existing recovery file could not be opened. It will not be overwritten."
        }
    }

    /// Prevent a duplicate after successful history save followed by an interrupted draft cleanup.
    func reconcile(with store: WorkoutStore) {
        if mode == .paused, let id = workoutID, store.contains(id) {
            removeDraft()
            reset()
            gpsMessage = "Activity saved"
        }
    }

    private func removeDraft() {
        guard !draftWriteBlocked else { return }
        do {
            let url = try draftURL()
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            checkpointWarning = nil
        } catch {
            checkpointWarning = "Old recovery data could not be removed."
        }
    }
}
