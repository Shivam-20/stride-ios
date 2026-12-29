import CoreMotion
import Foundation
import SwiftUI

@MainActor
final class DailyMotionStore: ObservableObject {
    @Published private(set) var steps: Int?
    @Published private(set) var distanceMeters: Double?
    @Published private(set) var floors: Int?
    @Published private(set) var week: [DailyReading] = []
    @Published private(set) var authorization = CMPedometer.authorizationStatus()
    @Published private(set) var message: String?
    @Published private(set) var loading = false

    var archiveReading: ((Date, Int, Double?, Int?) -> Void)?
    let isAvailable = CMPedometer.isStepCountingAvailable()
    private let pedometer = CMPedometer()
    private let historyPedometer = CMPedometer()
    private var liveDay: Date?
    private var liveToken = UUID()
    private var historyToken = UUID()

    func refreshIfAllowed() {
        authorization = CMPedometer.authorizationStatus()
        guard isAvailable else {
            message = "Step counting needs a supported iPhone."
            return
        }
        if authorization == .authorized {
            startLive()
            refreshWeek()
        } else {
            pedometer.stopUpdates()
            liveToken = UUID()
            liveDay = nil
            steps = nil
            distanceMeters = nil
            floors = nil
            week = []
            loading = false
            if authorization == .denied || authorization == .restricted {
                message = "Motion access is disabled. You can change access in Settings."
            }
        }
    }

    func requestAccess() {
        guard isAvailable else { return }
        startLive()
    }

    func checkForNewDay() {
        guard authorization == .authorized else { return }
        if liveDay != Calendar.current.startOfDay(for: Date()) {
            startLive()
            refreshWeek()
        }
    }

    private func startLive() {
        pedometer.stopUpdates()
        let day = Calendar.current.startOfDay(for: Date())
        if liveDay != day {
            steps = nil
            distanceMeters = nil
            floors = nil
        }
        liveDay = day
        let token = UUID()
        liveToken = token
        loading = true
        message = nil
        pedometer.startUpdates(from: day) { [weak self] data, error in
            DispatchQueue.main.async {
                guard let self, self.liveToken == token else { return }
                let previous = self.authorization
                self.authorization = CMPedometer.authorizationStatus()
                self.loading = false
                guard self.liveDay == Calendar.current.startOfDay(for: Date()) else {
                    self.checkForNewDay()
                    return
                }
                if let data, error == nil {
                    self.steps = data.numberOfSteps.intValue
                    self.distanceMeters = data.distance?.doubleValue
                    self.floors = data.floorsAscended?.intValue
                    self.message = nil
                    self.updateTodayReading()
                    self.archiveReading?(day, data.numberOfSteps.intValue, data.distance?.doubleValue, data.floorsAscended?.intValue)
                } else if self.authorization == .denied || self.authorization == .restricted {
                    self.message = "Motion access is disabled. You can change access in Settings."
                } else if error != nil {
                    self.message = "Step data is temporarily unavailable. Try again."
                }
                if previous != .authorized && self.authorization == .authorized {
                    self.refreshWeek()
                }
            }
        }
    }

    private func updateTodayReading() {
        let today = Calendar.current.startOfDay(for: Date())
        if let index = week.firstIndex(where: { $0.date == today }) {
            week[index].steps = steps
        }
    }

    func refreshWeek() {
        guard authorization == .authorized else { return }
        let token = UUID()
        historyToken = token
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dates = (0...6).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        week = dates.map { DailyReading(date: $0, steps: $0 == today ? steps : nil) }
        for day in dates {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? Date()
            let end = min(next, Date())
            historyPedometer.queryPedometerData(from: day, to: end) { [weak self] data, _ in
                DispatchQueue.main.async {
                    guard let self, self.historyToken == token,
                          let index = self.week.firstIndex(where: { $0.date == day }) else { return }
                    self.week[index].steps = day == today ? (self.steps ?? data?.numberOfSteps.intValue) : data?.numberOfSteps.intValue
                    if let data {
                        if day == today, let liveSteps = self.steps {
                            self.archiveReading?(day, liveSteps, self.distanceMeters, self.floors)
                        } else {
                            self.archiveReading?(day, data.numberOfSteps.intValue, data.distance?.doubleValue, data.floorsAscended?.intValue)
                        }
                    }
                    if day == today && self.steps == nil {
                        self.steps = data?.numberOfSteps.intValue
                        self.distanceMeters = data?.distance?.doubleValue
                        self.floors = data?.floorsAscended?.intValue
                    }
                }
            }
        }
    }
}
