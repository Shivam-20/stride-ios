import SwiftUI

@MainActor
struct CompanionSettingsView: View {
    @EnvironmentObject private var companion: DeviceCompanionStore
    @AppStorage("stride.widgetSharing") private var widgets = false
    @AppStorage("stride.liveActivities") private var live = false
    @AppStorage("stride.watchCompanion") private var watch = false

    var body: some View {
        Form {
            Section("Home Screen widgets") {
                Toggle("Share activity with widgets", isOn: $widgets)
                Text(companion.widgetMessage).font(.subheadline)
                Text("Add the Stride Steps, Streak or Explore widget from the Home Screen widget gallery. Only a local aggregate is shared. Widget refresh timing is controlled by iOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Live Activities") {
                Toggle("Show live tracking", isOn: $live)
                Text(companion.liveMessage).font(.subheadline)
                Text("Displays elapsed time, distance and available steps on the Lock Screen and Dynamic Island on supported devices. People who can see your Lock Screen may see these values.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Apple Watch") {
                Toggle("Enable paired Watch companion", isOn: $watch)
                Text(companion.watchMessage).font(.subheadline)
                Text("Install Stride on your paired Apple Watch to view and control iPhone recordings. Open Stride on the iPhone and grant Location before starting or resuming from your wrist. The first version uses the iPhone sensors, not a standalone Watch workout.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Refresh devices") { companion.refresh(force: true) }
        }.navigationTitle("Devices & widgets")
    }
}
