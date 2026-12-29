import SwiftUI
import MapKit
import UIKit
import CoreLocation

@MainActor
struct TrackView: View {
    @EnvironmentObject private var tracker: WalkTracker
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var suggestions: WalkSuggestionStore
    @EnvironmentObject private var offlineMaps: OfflineMapStore
    @AppStorage("stride.walkSuggestions") private var walkSuggestions = false
    @State private var selectedOfflineID: UUID?
    @Environment(\.openURL) private var openURL
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @AppStorage("satelliteMap") private var satellite = false
    @AppStorage("activityKind") private var selectedActivity: ActivityKind = .walk
    @AppStorage("automaticPause") private var autoPause = false
    @State private var position: MapCameraPosition = .automatic
    @State private var confirmDiscard = false
    let showHistory: () -> Void

    private var active: Bool { tracker.mode != .idle }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(active ? "Your \(tracker.activityKind.label.lowercased())" : "Time to move.")
                        .font(.system(size: 31, weight: .bold, design: .rounded))
                    Text(active ? "Your route and activity update as you move." : "Record your route, steps, distance and pace.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                if !active {
                    Picker("Activity", selection: $selectedActivity) {
                        ForEach(ActivityKind.allCases) { kind in
                            Label(kind.name, systemImage: kind.icon).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(tracker.awaitingPermission)
                    Toggle("Automatic pause", isOn: $autoPause)
                        .font(.subheadline)
                        .disabled(tracker.awaitingPermission)
                } else if tracker.autoPauseEnabled {
                    Label("Automatic pause enabled", systemImage: "pause.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.accent)
                }

                if let selected = offlineMaps.areas.first(where: { $0.id == selectedOfflineID }) {
                    OfflineAreaCanvas(package: selected.package, routes: tracker.segments).id(selected.id)
                } else { mapPanel }
                if !offlineMaps.areas.isEmpty {
                    Picker("Map source", selection: $selectedOfflineID) {
                        Text("Apple Maps").tag(Optional<UUID>.none)
                        ForEach(offlineMaps.areas) { area in Text(area.package.name).tag(Optional(area.id)) }
                    }.pickerStyle(.menu)
                }
                if selectedOfflineID == nil {
                    HStack {
                        Picker("Map style", selection: $satellite) {
                            Text("Map").tag(false)
                            Text("Satellite").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if tracker.segments.contains(where: { !$0.points.isEmpty }) {
                            Button { position = .automatic } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .padding(8)
                            }
                            .accessibilityLabel("Fit recorded route")
                        }
                    }
                }
                if !active {
                    Toggle("Suggest walks automatically", isOn: $walkSuggestions).font(.subheadline)
                    if suggestions.suggested {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Walking detected. Start recording if you'd like to save the route.").font(.subheadline)
                            Button("Start walk") { suggestions.dismissSuggestion(); tracker.start(kind: .walk, autoPause: autoPause) }.buttonStyle(PrimaryButtonStyle())
                            Button("Not now") { suggestions.dismissSuggestion() }.font(.caption)
                        }.padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    Text(suggestions.status).font(.caption).foregroundStyle(.secondary)
                }
                StorageStatus()
                HStack(spacing: 8) {
                    Circle()
                        .fill(tracker.gpsMessage == "GPS connected" ? Theme.accent : Color.orange)
                        .frame(width: 9, height: 9)
                    Text(tracker.gpsMessage)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

                controls

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    MetricCard(title: "Duration", value: Display.duration(tracker.elapsed), unit: "active time", icon: "timer")
                    MetricCard(title: "GPS distance", value: unit.distance(tracker.distanceMeters), unit: unit.short, icon: "location")
                    MetricCard(title: "Steps", value: Display.count(tracker.steps), unit: "during this activity", icon: "shoeprints.fill")
                    MetricCard(title: "Average pace", value: unit.pace(duration: tracker.elapsed, meters: tracker.distanceMeters), unit: "min / \(unit.short)", icon: "speedometer")
                    MetricCard(title: "Average speed", value: unit.speed(duration: tracker.elapsed, meters: tracker.distanceMeters), unit: unit.short + "/h", icon: "gauge.with.dots.needle.33percent")
                    MetricCard(title: "Elevation gain", value: unit.elevation(tracker.elevationGain), unit: unit.elevationUnit + " · estimated", icon: "mountain.2")
                }

                if let warning = tracker.checkpointWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }

                if let error = history.error {
                    Text(error).font(.subheadline).foregroundStyle(.red)
                    Button("View activity history", action: showHistory)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if (tracker.mode == .paused || tracker.mode == .autoPaused), !tracker.segments.isEmpty { position = .automatic } else { recenter() }
        }
        .onChange(of: tracker.authorization) { _, _ in recenter() }
        .onChange(of: offlineMaps.areas.map(\.id)) { _, ids in
            if let selectedOfflineID, !ids.contains(selectedOfflineID) { self.selectedOfflineID = nil }
        }
        .onChange(of: tracker.mode) { _, mode in
            if mode == .recording { recenter() }
        }
        .confirmationDialog("Discard this activity?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard activity", role: .destructive) { tracker.discard() }
            Button("Keep recording", role: .cancel) {}
        } message: {
            Text("The current route and statistics will not be saved.")
        }
    }

    private var mapPanel: some View {
        ZStack(alignment: .bottomTrailing) {
            Map(position: $position) {
                if tracker.hasLocationPermission {
                    UserAnnotation()
                }
                ForEach(tracker.segments) { segment in
                    if segment.coordinates.count >= 2 {
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(Color(red: 0.05, green: 0.55, blue: 0.37), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    }
                }
                if let start = tracker.segments.first(where: { !$0.points.isEmpty })?.points.first {
                    Marker("Start", systemImage: "flag.fill", coordinate: start.coordinate)
                        .tint(.green)
                }
            }
            .mapStyle(satellite ? .hybrid(elevation: .flat) : .standard(elevation: .flat))
            .mapControls {
                MapCompass()
                MapScaleView()
            }

            if !tracker.hasLocationPermission {
                VStack(spacing: 8) {
                    Image(systemName: "location.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(Theme.accent)
                    Text("Your route will appear here")
                        .font(.subheadline.bold())
                    Text("Start an activity to allow location access.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .padding(24)
            }

            Button(action: recenter) {
                Image(systemName: "location.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 47, height: 47)
                    .background(.regularMaterial, in: Circle())
            }
            .disabled(!tracker.hasLocationPermission)
            .accessibilityLabel("Center map on my location")
            .padding(12)
        }
        .frame(height: 310)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func recenter() {
        if tracker.hasLocationPermission {
            position = .userLocation(followsHeading: false, fallback: .automatic)
        } else {
            position = .automatic
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch tracker.mode {
        case .idle:
            if tracker.authorization == .denied || tracker.authorization == .restricted {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Open Location Settings", systemImage: "gearshape")
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Button { tracker.start(kind: selectedActivity, autoPause: autoPause) } label: {
                    Label(tracker.awaitingPermission ? "Waiting for access…" : "Start \(selectedActivity.label.lowercased())", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(tracker.awaitingPermission)
                Text(autoPause ? "Automatic pause uses reliable GPS speed to detect stops. GPS stays active to detect movement. You can manually pause at any time." : "A started activity uses GPS in the background. You can pause or finish recording at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !history.workouts.isEmpty {
                Button(action: showHistory) {
                    Label("View saved activities", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        case .recording, .paused, .autoPaused:
            HStack(spacing: 12) {
                Button {
                    tracker.mode == .recording ? tracker.pause() : tracker.resume()
                } label: {
                    Label(tracker.mode == .recording ? "Pause" : "Resume", systemImage: tracker.mode == .recording ? "pause.fill" : "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    tracker.finish(to: history)
                } label: {
                    Label("Finish", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .foregroundStyle(Theme.accent)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
            if tracker.mode == .autoPaused {
                Button("Keep paused manually") { tracker.pause() }
                    .font(.subheadline.weight(.semibold))
                Text("GPS remains active to detect when you start moving.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if tracker.authorization == .denied || tracker.authorization == .restricted {
                Button("Open Location Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(.subheadline.bold())
            }
            Button("Discard activity", role: .destructive) { confirmDiscard = true }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        case .finishing:
            HStack {
                ProgressView()
                Text("Saving your activity…").font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
    }
}
