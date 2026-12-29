import SwiftUI

@MainActor
struct RootView: View {
    enum Tab: String, Hashable { case today, track, explore, challenges, settings }
    @EnvironmentObject private var membership: MembershipStore
    @SceneStorage("stride.selectedTab") private var selection: Tab = .today
    @AppStorage("stride.completedWelcome") private var completedWelcome = false
    @AppStorage("automaticPause") private var autoPause = false
    @EnvironmentObject private var tracker: WalkTracker
    @EnvironmentObject private var history: WorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var shortcuts = ShortcutRouter.shared
    @State private var showWelcome = false
    @State private var showPlans = false
    @State private var showHistory = false

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                TodayView(showExplore: { selection = .explore }, showChallenges: { selection = .challenges }, startTracking: { selection = .track }, showHistory: { showHistory = true }, showPlans: { showPlans = true })
                    .toolbar { brandToolbar }
            }
            .tabItem { Label("Today", systemImage: "square.grid.2x2") }
            .tag(Tab.today)

            NavigationStack {
                TrackView(showHistory: { showHistory = true })
                    .toolbar { brandToolbar }
            }
            .tabItem { Label("Track", systemImage: "figure.walk") }
            .tag(Tab.track)

            NavigationStack {
                ExploreView(showPlans: { showPlans = true }).toolbar { brandToolbar }
            }
            .tabItem { Label("Explore", systemImage: "map") }
            .tag(Tab.explore)

            NavigationStack {
                ChallengesView(showPlans: { showPlans = true }).toolbar { brandToolbar }
            }
            .tabItem { Label("Challenges", systemImage: "trophy") }
            .tag(Tab.challenges)

            NavigationStack {
                SettingsView(showPlans: { showPlans = true }).toolbar { brandToolbar }
            }
            .tabItem { Label("Profile", systemImage: "person.crop.circle") }
            .tag(Tab.settings)
        }
        .onAppear {
            if !completedWelcome { showWelcome = true } else { handleShortcut() }
        }
        .onChange(of: shortcuts.pending) { _, _ in handleShortcut() }
        .onChange(of: scenePhase) { _, _ in handleShortcut() }
        .fullScreenCover(isPresented: $showWelcome, onDismiss: { handleShortcut() }) {
            WelcomeExperience { completedWelcome = true; showWelcome = false }
                .interactiveDismissDisabled()
        }
        .toolbarBackground(Theme.card, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showHistory) {
            NavigationStack { HistoryView().toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showHistory = false } } } }
        }
        .sheet(isPresented: $showPlans) {
            NavigationStack { PlansView() }
                .tint(Theme.accent)
        }
    }

    private func handleShortcut() {
        guard scenePhase == .active, completedWelcome, !showWelcome, let command = shortcuts.take() else { return }
        switch command {
        case .start:
            selection = .track
            if tracker.mode == .idle { tracker.start(kind: .walk, autoPause: autoPause) }
        case .pause:
            selection = .track
            tracker.pause()
        case .finish:
            selection = .track
            tracker.finish(to: history)
        case .today: selection = .today
        case .explore: selection = .explore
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
