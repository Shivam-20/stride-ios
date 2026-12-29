import SwiftUI

@MainActor
struct RootView: View {
    enum Tab: Hashable { case today, track, history, settings }
    @EnvironmentObject private var membership: MembershipStore
    @State private var selection: Tab = .today
    @State private var showPlans = false

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                TodayView(startTracking: { selection = .track }, showHistory: { selection = .history }, showPlans: { showPlans = true })
                    .toolbar { brandToolbar }
            }
            .tabItem { Label("Today", systemImage: "square.grid.2x2") }
            .tag(Tab.today)

            NavigationStack {
                TrackView(showHistory: { selection = .history })
                    .toolbar { brandToolbar }
            }
            .tabItem { Label("Track", systemImage: "map") }
            .tag(Tab.track)

            NavigationStack {
                HistoryView().toolbar { brandToolbar }
            }
            .tabItem { Label("History", systemImage: "chart.bar.xaxis") }
            .tag(Tab.history)

            NavigationStack {
                SettingsView(showPlans: { showPlans = true }).toolbar { brandToolbar }
            }
            .tabItem { Label("Profile", systemImage: "person.crop.circle") }
            .tag(Tab.settings)
        }
        .toolbarBackground(Theme.card, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showPlans) {
            NavigationStack { PlansView() }
                .tint(Theme.accent)
        }
    }

    @ToolbarContentBuilder
    private var brandToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { BrandMark() }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showPlans = true } label: {
                Label(membership.isPremium ? "Plus" : "Get Plus", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(membership.isPremium ? Theme.mint : Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(membership.isPremium ? Theme.hero : Theme.soft, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}
