import SwiftUI
import CoreMotion
import CoreLocation
import UIKit
import UserNotifications

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var tracker: WalkTracker
    @EnvironmentObject private var membership: MembershipStore
    let showPlans: () -> Void
    @State private var confirmCloud = false
    @State private var confirmDeleteAccount = false
    @State private var confirmSignOut = false
    @Environment(\.openURL) private var openURL
    @AppStorage("stepGoal") private var goal = 8000
    @AppStorage("stride.walkSuggestions") private var walkSuggestions = false
    @AppStorage(StrideAppearance.key) private var appearance: StrideAppearance = .system
    @EnvironmentObject private var suggestions: WalkSuggestionStore
    @State private var replayWelcome = false
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @AppStorage("automaticPause") private var autoPause = false
    @AppStorage("reminderHour") private var reminderHour = 18
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @State private var reminderTime = Date()
    @State private var reminderScheduled = false
    @State private var reminderBusy = false
    @State private var reminderStatus: String?
    private let reminderID = "stride.daily-step-reminder"

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: membership.isPremium ? "sparkles" : "iphone")
                        .foregroundStyle(membership.isPremium ? Theme.mint : Theme.accent)
                        .font(.title2)
                        .frame(width: 45, height: 45)
                        .background(membership.isPremium ? Theme.hero : Theme.soft, in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(membership.isPremium ? "Stride Plus" : "Offline membership").font(.headline)
                        Text(membership.storageLabel).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if membership.cloudActive {
                    Text(membership.syncMessage).font(.footnote).foregroundStyle(.secondary)
                    if let lastSync = membership.lastSync {
                        LabeledContent("Last sync", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("Sync now") { membership.scheduleSync(immediate: true) }.disabled(membership.syncing)
                    Button("Turn off cloud sync", role: .destructive) { membership.disableCloud() }
                } else if membership.cloudReady {
                    Button("Enable cloud backup") { confirmCloud = true }
                    Text(membership.syncMessage).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button(membership.isPremium ? "Connect Premium account" : "Unlock Premium", action: showPlans)
                    Text("Keep data on this iPhone, or opt in to cloud backup with Plus.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Compare plans", action: showPlans)
                if membership.isPremium, let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    Link("Manage Apple subscription", destination: url)
                }
                if membership.isSignedIn {
                    Button("Sign out of cloud account") { confirmSignOut = true }
                    Button("Delete cloud account", role: .destructive) { confirmDeleteAccount = true }
                        .disabled(membership.syncing)
                }
                if !membership.cloudActive && membership.isSignedIn {
                    Text(membership.syncMessage).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Membership & storage")
            }

            Section {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "target")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Daily step goal").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(goal.formatted()) steps")
                            .font(.system(.title2, design: .rounded).weight(.bold))
                    }
                    Spacer()
                }
                NavigationLink("Personalize step goal") { GoalSettingsView() }
                Picker("Distance unit", selection: $unit) {
                    ForEach(DistanceUnit.allCases) { unit in
                        Text(unit.name).tag(unit)
                    }
                }
                Toggle("Automatic pause for new activities", isOn: $autoPause)
                Toggle("Suggest walks automatically", isOn: $walkSuggestions)
                Text(suggestions.status).font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Activity preferences")
            } footer: {
                Text("Choose a goal that suits your routine. This is a personal preference, not a health recommendation.")
            }

            Section {
                LabeledContent("Daily reminder", value: reminderScheduled ? "Scheduled" : "Off")
                DatePicker("Reminder time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    .disabled(reminderBusy)
                Button(reminderScheduled ? "Update reminder time" : "Enable daily reminder") {
                    Task { await scheduleReminder() }
                }
                .disabled(reminderBusy)
                if reminderScheduled {
                    Button("Turn off reminder", role: .destructive) { cancelReminder() }
                        .disabled(reminderBusy)
                }
                if let reminderStatus {
                    Text(reminderStatus).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Step goal reminders")
            } footer: {
                Text("Optional daily local notification at your chosen time. It is not based on live step totals.")
            }

            Section {
                LabeledContent("Motion & Fitness", value: motionLabel)
                LabeledContent("Location", value: locationLabel)
                if motion.isAvailable, motion.authorization == .notDetermined {
                    Button("Enable step counting") { motion.requestAccess() }
                }
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Open iPhone Settings", systemImage: "arrow.up.right.square")
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Location is requested when you start an activity. With automatic pause enabled, GPS remains active while auto-paused to detect movement.")
            }

            Section("Privacy") {
                Label("No account required", systemImage: "person.crop.circle.badge.checkmark")
                Label("No activity upload in offline mode", systemImage: "lock.shield")
                Text("Activity history and recovery checkpoints are stored on your device. Premium cloud backup is optional and uploads saved activity, GPS routes and daily summaries only when enabled. Apple Maps may require connectivity. You can delete individual activities in History.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section("Personalization") {
                NavigationLink { AppearanceSettingsView() } label: { LabeledContent("Appearance", value: appearance.title) }
                NavigationLink { DashboardSettingsView() } label: { Label("Customize dashboard", systemImage: "slider.horizontal.3") }
                Button { replayWelcome = true } label: { Label("Replay welcome experience", systemImage: "sparkles") }
            }
            Section("Activity tools") {
                NavigationLink { LifeView() } label: { Label("Stride Life", systemImage: "tree.fill") }
                NavigationLink { AdventuresView(initialSection: .world) } label: { Label("Adventures & walking world", systemImage: "tree.fill") }
                NavigationLink { OfflineMapsView() } label: { Label("Offline map areas", systemImage: "arrow.down.circle") }
                NavigationLink { ShortcutSettingsView() } label: { Label("Siri & Shortcuts", systemImage: "bolt.fill") }
                NavigationLink { HistoryView() } label: { Label("Activity history", systemImage: "clock.arrow.circlepath") }
                NavigationLink { InsightsView(showPlans: showPlans) } label: { Label("Activity insights", systemImage: "chart.bar.xaxis") }
                if membership.isSignedIn {
                    NavigationLink { PrivateGroupsView() } label: { Label("Manage private groups", systemImage: "person.2") }
                }
                NavigationLink { CompanionSettingsView() } label: { Label("Widgets, Live Activities & Watch", systemImage: "applewatch") }
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.4")
                LabeledContent("Step source", value: "iPhone motion sensor")
                LabeledContent("Route source", value: "iPhone GPS")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Enable cloud backup?", isPresented: $confirmCloud, titleVisibility: .visible) {
            Button("Enable cloud backup") { membership.enableCloud() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved GPS routes, timestamps, activity statistics, daily step summaries and activity deletion history will be sent to your cloud account.")
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await membership.signOut() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your local activity stays on this phone. Future cloud sync will stop.")
        }
        .confirmationDialog("Delete cloud account and cloud history?", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
            Button("Delete cloud account", role: .destructive) { Task { await membership.deleteCloudAccount() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cloud history and your account will be deleted. Local activity stays on this iPhone. Cancel the Apple subscription separately in Apple Account settings.")
        }
        .fullScreenCover(isPresented: $replayWelcome) { WelcomeExperience { replayWelcome = false } }
        .task { await refreshReminder() }
    }

    private func refreshReminder() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let pending = await center.pendingNotificationRequests()
        let request = pending.first { $0.identifier == reminderID }
        reminderScheduled = request != nil
        if let trigger = request?.trigger as? UNCalendarNotificationTrigger {
            reminderHour = trigger.dateComponents.hour ?? reminderHour
            reminderMinute = trigger.dateComponents.minute ?? reminderMinute
        }
        reminderTime = Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: Date()) ?? Date()
        if settings.authorizationStatus == .denied {
            reminderStatus = request != nil ? "A reminder is scheduled, but notification permission is off. Turn it off here or allow notifications in iPhone Settings." : "Notification permission is off. You can change it in iPhone Settings."
        } else { reminderStatus = nil }
    }

    private func scheduleReminder() async {
        guard !reminderBusy else { return }
        reminderBusy = true
        defer { reminderBusy = false }
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            guard granted else {
                reminderStatus = "Allow notifications in iPhone Settings to enable reminders."
                return
            }
            let components = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
            let content = UNMutableNotificationContent()
            content.title = "Your daily Stride reminder"
            content.body = "Check your activity and choose a little movement if it suits your day."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: reminderID, content: content, trigger: trigger))
            reminderHour = components.hour ?? reminderHour
            reminderMinute = components.minute ?? reminderMinute
            reminderScheduled = true
            reminderStatus = "Reminder scheduled at " + reminderTime.formatted(date: .omitted, time: .shortened) + "."
        } catch {
            reminderStatus = "Could not schedule the reminder. Please try again."
        }
    }

    private func cancelReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderID])
        reminderScheduled = false
        reminderStatus = "Daily reminder turned off."
    }

    private var motionLabel: String {
        guard motion.isAvailable else { return "Unavailable" }
        switch motion.authorization {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }

    private var locationLabel: String {
        switch tracker.authorization {
        case .authorizedAlways: return "Always"
        case .authorizedWhenInUse: return "While using"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }
}
