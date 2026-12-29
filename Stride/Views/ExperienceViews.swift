import SwiftUI

extension StrideAppearance {
    var scheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark, .amoled: return .dark }
    }
}

struct AppearanceSettingsView: View {
    @AppStorage(StrideAppearance.key) private var appearance: StrideAppearance = .system
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(title: "Choose your appearance", subtitle: "Make Stride feel like you.")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(StrideAppearance.allCases) { theme in
                        Button {
                            appearance = theme
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 7) {
                                    RoundedRectangle(cornerRadius: 7).fill(Color(red: 0.78, green: 0.96, blue: 0.67)).frame(width: 38)
                                    VStack(spacing: 6) {
                                        RoundedRectangle(cornerRadius: 4).fill(.gray.opacity(0.45)).frame(height: 10)
                                        RoundedRectangle(cornerRadius: 4).fill(.gray.opacity(0.25)).frame(height: 10)
                                    }
                                }.padding(10).frame(height: 74)
                                    .background(swatch(theme), in: RoundedRectangle(cornerRadius: 10))
                                HStack {
                                    Text(theme.title).font(.subheadline.bold())
                                    Spacer()
                                    if appearance == theme { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                                }
                            }.padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(appearance == theme ? Theme.accent : .clear, lineWidth: 2))
                        }.buttonStyle(.plain).accessibilityAddTraits(appearance == theme ? .isSelected : [])
                    }
                }
                Text("AMOLED uses black app surfaces. System follows iPhone appearance. Navigation returns to the main tab when the theme changes; activity recording continues.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(20)
        }.background(Theme.background).navigationTitle("Appearance")
    }
    private func swatch(_ mode: StrideAppearance) -> Color {
        switch mode {
        case .system: return .gray.opacity(0.35)
        case .light: return Color(red: 0.92, green: 0.95, blue: 0.91)
        case .dark: return Color(red: 0.10, green: 0.18, blue: 0.13)
        case .amoled: return .black
        }
    }
}

struct DashboardSettingsView: View {
    @AppStorage(DashboardLayout.key) private var stored = DashboardLayout.defaultValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var layout: DashboardLayout { DashboardLayout(stored) }
    var body: some View {
        Form {
            Section {
                ForEach(layout.ordered) { metric in
                    HStack(spacing: 10) {
                        Toggle(metric.title, isOn: Binding(get: { !layout.hidden.contains(metric) }, set: { flag in update { $0.setVisible(metric, flag) } }))
                        Button { update { $0.move(metric, by: -1) } } label: { Image(systemName: "chevron.up").frame(minWidth: 36, minHeight: 44) }
                            .buttonStyle(.borderless).disabled(layout.ordered.first == metric).accessibilityLabel("Move \(metric.title) up")
                        Button { update { $0.move(metric, by: 1) } } label: { Image(systemName: "chevron.down").frame(minWidth: 36, minHeight: 44) }
                            .buttonStyle(.borderless).disabled(layout.ordered.last == metric).accessibilityLabel("Move \(metric.title) down")
                    }
                }
            } header: { Text("Dashboard cards") } footer: { Text("Choose and arrange the cards on Today. The main step counter and activity history stay available.") }
            Button("Reset dashboard") { stored = DashboardLayout.defaultValue }
        }.navigationTitle("Customize dashboard")
    }
    private func update(_ edit: (inout DashboardLayout) -> Void) {
        var next = layout
        edit(&next)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { stored = next.encoded }
    }
}

struct GoalSettingsView: View {
    var body: some View {
        ScrollView { GoalPickerContent().padding(20) }.background(Theme.background).navigationTitle("Daily goal")
    }
}

struct GoalPickerContent: View {
    @AppStorage("stepGoal") private var goal = 8000
    var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Daily step goal").font(.headline)
                    Text("\(GoalPreference.normalized(goal).formatted()) steps")
                        .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                    Slider(value: Binding(get: { Double(GoalPreference.normalized(goal)) }, set: { goal = GoalPreference.normalized(Int($0)) }),
                           in: Double(GoalPreference.limits.lowerBound)...Double(GoalPreference.limits.upperBound), step: 500)
                        .accessibilityLabel("Daily step goal")
                    HStack { Text("500"); Spacer(); Text("40,000") }.font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 85))], spacing: 8) {
                        ForEach(GoalPreference.presets, id: \.self) { preset in
                            Button(preset.formatted()) { goal = preset }.buttonStyle(.bordered)
                                .tint(goal == preset ? Theme.accent : .secondary)
                                .accessibilityAddTraits(goal == preset ? .isSelected : [])
                        }
                    }
                }.padding(18).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                Text("Choose a goal that fits your routine. There is no required target. Changes recalculate goal streaks and missions from your saved readings.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
    }
}

struct WelcomeExperience: View {
    let finish: () -> Void
    @State private var step = 0
    @State private var reveal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pages: [(String, String, String)] = [
        ("figure.walk", "Every step matters.", "A calmer way to track movement and celebrate your progress."),
        ("shield.lefthalf.filled", "Your data. Your choice.", "Use Stride free with a local database. Cloud backup with Plus is optional."),
        ("target", "Make it your own.", "Choose a personal goal and arrange your dashboard around what matters.")
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { BrandMark(); Spacer(); Button("Skip", action: finish) }
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: pages[step].0).font(.system(size: 57, weight: .medium))
                        .foregroundStyle(Theme.hero).frame(width: 125, height: 125)
                        .background(Theme.mint, in: RoundedRectangle(cornerRadius: 39))
                        .rotationEffect(.degrees(reduceMotion ? 0 : -8))
                        .scaleEffect(reveal || reduceMotion ? 1 : 0.8)
                        .frame(maxWidth: .infinity).padding(.vertical, 28)
                    Text(pages[step].1).font(.largeTitle.bold()).foregroundStyle(.white)
                    Text(pages[step].2).foregroundStyle(Theme.heroText).fixedSize(horizontal: false, vertical: true)
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.hero, in: RoundedRectangle(cornerRadius: 25))
                    .id(step).transition(.opacity)
                HStack(spacing: 6) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule().fill(i == step ? Theme.accent : Theme.soft).frame(width: i == step ? 24 : 7, height: 7)
                    }
                }.frame(maxWidth: .infinity).accessibilityLabel("Page \(step + 1) of \(pages.count)")
                if step == 2 { GoalPickerContent() }
                Button(step == pages.count - 1 ? "Get started" : "Continue") {
                    if step == pages.count - 1 { finish() } else { advance(1) }
                }.buttonStyle(PrimaryButtonStyle())
                if step > 0 { Button("Back") { advance(-1) }.frame(maxWidth: .infinity) }
            }.padding(24)
        }.background(Theme.background)
            .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.4)) { reveal = true } }
    }
    private func advance(_ n: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) { step += n }
    }
}

struct AchievementCelebration: View {
    let badge: Engagement.Badge
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: badge.symbol).font(.system(size: 64, weight: .medium))
                    .foregroundStyle(Theme.hero).frame(width: 140, height: 140)
                    .background(Theme.mint, in: RoundedRectangle(cornerRadius: 44))
                    .scaleEffect(revealed || reduceMotion ? 1 : 0.62)
                    .rotationEffect(.degrees(revealed || reduceMotion ? 0 : -20))
                    .accessibilityHidden(true)
                Text(badge.earned ? "Milestone unlocked" : "Your next milestone").font(.headline).foregroundStyle(Theme.heroText)
                Text(badge.name).font(.largeTitle.bold()).foregroundStyle(.white).multilineTextAlignment(.center)
                Text(badge.requirement).foregroundStyle(Theme.heroText).multilineTextAlignment(.center)
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }.padding(25).frame(maxWidth: .infinity)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 26)).padding(20)
        }.background(Theme.background)
            .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.64)) { revealed = true } }
    }
}
