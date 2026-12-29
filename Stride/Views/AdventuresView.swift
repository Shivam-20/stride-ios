import SwiftUI
import MapKit

enum AdventureSection: String, CaseIterable, Identifiable {
    case territory, journeys, world, records
    var id: String { rawValue }
    var title: String {
        switch self {
        case .territory: return "Territory"
        case .journeys: return "Journey"
        case .world: return "World"
        case .records: return "Records"
        }
    }
    var symbol: String {
        switch self {
        case .territory: return "map.fill"
        case .journeys: return "point.topleft.down.to.point.bottomright.curvepath"
        case .world: return "tree.fill"
        case .records: return "trophy.fill"
        }
    }
}

@MainActor
struct AdventuresView: View {
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var adventures: AdventureStore
    @AppStorage("stepGoal") private var goal = 8000
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var section: AdventureSection
    @State private var selectedCell: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var showMap = true
    @State private var removePlot: Int?
    @State private var confirmRemove = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initialSection: AdventureSection = .territory) {
        _section = State(initialValue: initialSection)
    }

    var body: some View {
        let archive = history.adventureData
        let now = Date()
        let days = Engagement.dailySteps(history.archive, todaySteps: motion.steps, now: now)
        let streak = Engagement.streaks(days, goal: goal, now: now, recoveryDays: life.state.recoveryDays)
        let summary = AdventureRules.summarize(archive.activities, deleted: history.archive.deletedWorkoutIDs,
                                              dailySteps: days, bestStreak: streak.longest, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Stride Adventures").font(.title2.bold()).tracking(-0.4)
                        Label("On this iPhone", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Label(adventures.state.availableLeaves(earned: summary.earnedLeaves).formatted(), systemImage: "leaf.fill")
                        .font(.subheadline.bold()).foregroundStyle(Theme.accent)
                        .padding(9).background(Theme.soft, in: Capsule())
                        .accessibilityLabel("\(adventures.state.availableLeaves(earned: summary.earnedLeaves)) earned leaves available")
                }
                Picker("Adventure section", selection: $section) {
                    ForEach(AdventureSection.allCases) { page in
                        Text(page.title).tag(page)
                    }
                }.pickerStyle(.segmented)

                if let error = adventures.error {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.secondary)
                        if !adventures.unavailable { Button("Dismiss") { adventures.clearError() }.font(.caption.bold()) }
                    }
                }
                if !history.canSync {
                    Text("Activity history is unavailable. Adventure changes are disabled until history can be recovered.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                switch section {
                case .territory: territory(archive.coverage, summary: summary)
                case .journeys: journeys(summary: summary, now: now)
                case .world: world(summary: summary)
                case .records: records(summary: summary)
                }
                Text("Adventures use saved activity and available step readings. No leaderboard, location sharing or purchase is required.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(20)
        }.background(Theme.background).navigationTitle("Adventures")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: history.workoutRevision) { _, _ in
                if let selectedCell, !history.adventureData.coverage.contains(where: { $0.id == selectedCell }) {
                    self.selectedCell = nil; camera = .automatic
                }
            }
            .confirmationDialog("Remove decoration?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove and release leaves", role: .destructive) {
                    if let index = removePlot, history.canSync { adventures.remove(at: index) }
                    removePlot = nil
                }
                Button("Cancel", role: .cancel) { removePlot = nil }
            } message: { Text("Removing a decoration frees this space and releases its spent leaves. Your balance is based on retained workouts.") }
    }

    private var changeDisabled: Bool { adventures.unavailable || !history.canSync }

    private func territory(_ visits: [ExploreVisit], summary: AdventureRules.Summary) -> some View {
        let count = summary.distinctCells
        let level = count / 10 + 1
        let newCount = visits.filter { HistoryPeriod.week.includes($0.firstSeen) }.count
        return VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "Your territory", subtitle: "Unlock virtual areas by recording real walks and runs.")
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Areas unlocked").font(.subheadline).foregroundStyle(Theme.heroText)
                        Text(count.formatted()).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                    }
                    Spacer()
                    Label("Level \(level)", systemImage: "flag.fill").font(.headline).foregroundStyle(Theme.mint)
                }
                ProgressView(value: Double(count % 10), total: 10).tint(Theme.mint)
                Text("\(10 - count % 10) more distinct areas to level \(level + 1)").font(.caption).foregroundStyle(Theme.heroText)
            }.foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22))

            if visits.isEmpty {
                ContentUnavailableView("Your first area awaits", systemImage: "map",
                    description: Text("Record and save a GPS walk or run to unlock an area. No sample locations are added."))
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 19))
            } else {
                Toggle("Show Apple Maps", isOn: $showMap).font(.subheadline)
                if showMap {
                    Map(position: $camera) {
                        ForEach(Array(visits.prefix(400))) { visit in
                            MapPolygon(coordinates: visit.cell.corners)
                                .foregroundStyle(visit.id == selectedCell ? Color.green.opacity(0.68) :
                                                    HistoryPeriod.week.includes(visit.firstSeen) ? Color.mint.opacity(0.42) : Color.green.opacity(0.25))
                        }
                        if let chosen = visits.first(where: { $0.id == selectedCell }) {
                            Marker("Unlocked area", coordinate: center(chosen.cell)).tint(Theme.accent)
                        }
                    }.frame(height: 290).clipShape(RoundedRectangle(cornerRadius: 18))
                        .mapControls { MapCompass(); MapScaleView() }
                    HStack {
                        Label("Visited GPS cells", systemImage: "square.grid.3x3.fill").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Fit map") { selectedCell = nil; camera = .automatic }.font(.caption.bold())
                    }
                    if visits.count > 400 { Text("Map shows up to 400 recent areas; all eligible areas count toward your level.").font(.caption).foregroundStyle(.secondary) }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Recently visited areas", subtitle: "Available without map imagery")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 7)], spacing: 7) {
                        ForEach(Array(visits.prefix(24))) { visit in
                            Button {
                                selectedCell = visit.id
                                camera = .region(MKCoordinateRegion(center: center(visit.cell), span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: selectedCell == visit.id ? "mappin.circle.fill" : "checkmark.circle.fill")
                                    Text(visit.sessions.formatted()).font(.caption2.bold()).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .foregroundStyle(Theme.accent)
                                .background(Theme.soft, in: RoundedRectangle(cornerRadius: 11))
                                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(selectedCell == visit.id ? Theme.accent : .clear, lineWidth: 2))
                            }.buttonStyle(.plain)
                                .accessibilityLabel("Area first explored \(visit.firstSeen.formatted(date: .abbreviated, time: .omitted)), \(visit.sessions) activities")
                                .accessibilityAddTraits(selectedCell == visit.id ? .isSelected : [])
                        }
                    }
                    if let visit = visits.first(where: { $0.id == selectedCell }) ?? visits.first {
                        Text("First visited \(visit.firstSeen.formatted(date: .abbreviated, time: .omitted)) · \(visit.sessions.formatted()) activities")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
            }
            HStack(spacing: 10) {
                MetricCard(title: "New in 7 days", value: newCount.formatted(), unit: "areas", icon: "sparkle")
                MetricCard(title: "Saved distance", value: unit.distance(summary.totalMeters), unit: unit.short, icon: "location")
            }
            Text("Virtual claims indicate GPS fixes in 0.002° grid cells, not ownership, walkable boundaries, or proof you visited every street. Explore only safe, accessible places. Apple map imagery may need internet; the recent-unlock grid works offline.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func center(_ cell: ExploreCell) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (Double(cell.row) + 0.5) * ExploreCell.size - 90,
                               longitude: (Double(cell.column) + 0.5) * ExploreCell.size - 180)
    }

    private func journeys(summary: AdventureRules.Summary, now: Date) -> some View {
        let state = adventures.state
        let progress = state.progress(activities: summary.activities, now: now)
        let selected = state.selected
        let meters = progress[selected, default: 0]
        let active = state.activeJourney == selected
        let begun = state.windows.contains { $0.journey == selected }
        let complete = meters >= selected.targetMeters
        return VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "Go somewhere new", subtitle: "Your saved distance advances an imaginary journey.")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(complete ? "Journey complete" : active ? "Current journey" : begun ? "Journey paused" : "Ready to begin")
                            .font(.caption).foregroundStyle(Theme.heroText)
                        Text(selected.title).font(.title2.bold())
                    }
                    Spacer()
                    Image(systemName: selected.symbol).font(.title2).foregroundStyle(Theme.mint)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(unit.distance(meters, precision: 1)).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                    Text("/ \(unit.distance(selected.targetMeters, precision: 1)) \(unit.short)").font(.subheadline).foregroundStyle(Theme.heroText)
                }
                ProgressView(value: min(meters, selected.targetMeters), total: selected.targetMeters).tint(Theme.mint)
                Text("\(Int(meters / selected.targetMeters * 100))% complete").font(.caption).foregroundStyle(Theme.heroText)
                if active {
                    Button(complete ? "Close completed journey" : "Pause journey") { adventures.pause() }.buttonStyle(PrimaryButtonStyle()).disabled(changeDisabled)
                } else if !complete {
                    Button(begun ? "Resume journey" : "Start journey") { adventures.start(selected) }.buttonStyle(PrimaryButtonStyle()).disabled(changeDisabled)
                }
            }.foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 11) {
                SectionTitle(title: "Milestones")
                ForEach(0..<5) { index in
                    let target = selected.targetMeters * Double(index) / 4
                    let achieved = begun && meters >= target
                    HStack(spacing: 10) {
                        Image(systemName: achieved ? "checkmark.circle.fill" : "circle").foregroundStyle(achieved ? Theme.accent : Color.secondary)
                        Text(["Start", "First quarter", "Halfway", "Final quarter", "Finish"][index]).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(unit.distance(target, precision: 1) + " " + unit.short).font(.caption).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                }
            }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))

            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Choose a journey")
                ForEach(VirtualJourney.allCases) { journey in
                    let distance = progress[journey, default: 0]
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            Image(systemName: journey.symbol).font(.title3).foregroundStyle(Theme.accent)
                                .frame(width: 43, height: 43).background(Theme.soft, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(journey.title).font(.subheadline.bold())
                                Text("\(unit.distance(distance, precision: 1)) / \(unit.distance(journey.targetMeters, precision: 1)) \(unit.short) · virtual")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if state.activeJourney == journey {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel("Active")
                            } else if distance < journey.targetMeters {
                                Button(state.windows.contains { $0.journey == journey } ? "Resume" : "Start") {
                                    adventures.start(journey)
                                }.buttonStyle(.bordered).disabled(changeDisabled)
                            } else { Text("Done").font(.caption.bold()).foregroundStyle(Theme.accent) }
                        }
                        ProgressView(value: min(distance, journey.targetMeters), total: journey.targetMeters).tint(Theme.accent)
                    }
                }
                Text("Virtual targets, not route directions. Only a workout started and finished while one journey is active earns distance. Switching pauses the previous journey; a workout spanning a pause or switch earns no journey distance. Past activities are not retroactively counted.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private func world(summary: AdventureRules.Summary) -> some View {
        let state = adventures.state
        let earned = summary.earnedLeaves
        let available = state.availableLeaves(earned: earned)
        return VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "Grow a little forest", subtitle: "Earn leaves from saved distance and make this world your own.")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Meadow home").font(.headline)
                        Text("\(state.filledPlots) of \(state.plots.count) spaces built").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Label(available.formatted(), systemImage: "leaf.fill").font(.title3.bold()).foregroundStyle(Theme.accent)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(state.plots.indices, id: \.self) { index in
                        if let item = state.plots[index] {
                            Button { removePlot = index; confirmRemove = true } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: item.symbol).font(.system(size: 29, weight: .semibold))
                                        .foregroundStyle(plotColor(item))
                                    Text(item.title).font(.caption2.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                                }.frame(maxWidth: .infinity, minHeight: 84)
                                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).disabled(changeDisabled)
                                .accessibilityLabel("Space \(index + 1), \(item.title). Remove decoration")
                        } else {
                            VStack(spacing: 5) {
                                Image(systemName: "plus.circle.dashed").font(.title2).foregroundStyle(.secondary)
                                Text("Empty").font(.caption2).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, minHeight: 84)
                                .background(Theme.soft, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel("Empty space \(index + 1)")
                        }
                    }
                }.padding(10).background(Theme.soft, in: RoundedRectangle(cornerRadius: 18))
                ProgressView(value: Double(state.filledPlots), total: Double(state.plots.count)).tint(Theme.accent)
            }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
            HStack(spacing: 10) {
                MetricCard(title: "Leaves earned", value: earned.formatted(), unit: "lifetime retained", icon: "leaf")
                MetricCard(title: "Leaves placed", value: state.spentLeaves.formatted(), unit: "in your world", icon: "tree")
            }
            if state.unfundedLeaves(earned: earned) > 0 {
                Text("Some qualifying activities were removed. Existing decorations stay; future earnings cover the \(state.unfundedLeaves(earned: earned)) leaves no longer supported by your history. You can remove decorations to free spent leaves.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Build your world")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                    ForEach(GardenDecoration.allCases.filter { !$0.requiresPlus }) { item in
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35)) { adventures.place(item, earned: earned) }
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: item.symbol).font(.title2).foregroundStyle(plotColor(item))
                                Text(item.title).font(.subheadline.bold()).foregroundStyle(.primary)
                                Label("\(item.cost) leaves", systemImage: "leaf.fill").font(.caption).foregroundStyle(.secondary)
                            }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.soft, in: RoundedRectangle(cornerRadius: 13))
                        }.buttonStyle(.plain)
                            .disabled(changeDisabled || available < item.cost || !state.canPlace(plus: false))
                            .opacity(available < item.cost || !state.canPlace(plus: false) ? 0.55 : 1)
                            .accessibilityLabel("Place \(item.title), \(item.cost) leaves")
                    }
                }
                Text("Earn 10 leaves per cumulative kilometre of retained recorded walking or running distance. Leaves are fictional, non-transferable and cannot be purchased. Tap a built space to remove it and release its cost.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private func plotColor(_ item: GardenDecoration) -> Color {
        switch item { case .oak: return Theme.accent; case .flowers: return .pink; case .pond: return .blue; case .bench, .cottage, .bridge: return .brown; case .pine: return Theme.accent; case .fox, .lantern: return .orange; case .windmill: return .gray }
    }

    private func records(summary: AdventureRules.Summary) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "Personal records", subtitle: "Celebrate your own progress from saved activities.")
            VStack(alignment: .leading, spacing: 8) {
                Text("Lifetime retained recorded distance").font(.subheadline).foregroundStyle(Theme.heroText)
                Text("\(unit.distance(summary.totalMeters, precision: 1)) \(unit.short)").font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                Text("\(summary.activities.count.formatted()) recorded activities").font(.caption).foregroundStyle(Theme.heroText)
            }.foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Your best efforts")
                recordRow("Longest walk", symbol: "figure.walk", value: summary.longestWalk.map { unit.distance($0.distanceMeters) + " " + unit.short }, detail: summary.longestWalk?.startedAt.formatted(date: .abbreviated, time: .omitted))
                recordRow("Longest run", symbol: "figure.run", value: summary.longestRun.map { unit.distance($0.distanceMeters) + " " + unit.short }, detail: summary.longestRun?.startedAt.formatted(date: .abbreviated, time: .omitted))
                recordRow("Most daily steps", symbol: "shoeprints.fill", value: summary.dailyBest?.steps.formatted(), detail: summary.dailyBest?.date.formatted(date: .abbreviated, time: .omitted))
                recordRow("Best goal streak", symbol: "flame.fill", value: summary.bestStreak > 0 ? "\(summary.bestStreak.formatted()) days" : nil, detail: "Based on your current goal")
                recordRow("Longest active time", symbol: "timer", value: summary.longestActivity.map { Display.duration($0.duration) }, detail: summary.longestActivity?.startedAt.formatted(date: .abbreviated, time: .omitted))
                recordRow("Most areas in one activity", symbol: "map.fill", value: summary.mostCells.map { "\($0.cells.count.formatted()) areas" }, detail: summary.mostCells?.startedAt.formatted(date: .abbreviated, time: .omitted))
            }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            Text("Records are recalculated from retained workouts and available daily readings. Missing sensor data is not replaced with a guess. Deleting history can change your records and unlocks; goal changes recalculate streaks.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func recordRow(_ title: String, symbol: String, value: String?, detail: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                recordLabel(title, symbol: symbol, detail: detail)
                Spacer(minLength: 0)
                Text(value ?? "—").font(.headline)
            }
            VStack(alignment: .leading, spacing: 8) {
                recordLabel(title, symbol: symbol, detail: detail)
                Text(value ?? "—").font(.headline)
            }
        }.accessibilityElement(children: .combine)
    }

    private func recordLabel(_ title: String, symbol: String, detail: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.headline).foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40).background(Theme.soft, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail ?? "No recorded value yet").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
