import SwiftUI
import UniformTypeIdentifiers

struct SavedOfflineMap: Identifiable {
    let id: UUID
    let package: OfflineMapPackage
}

@MainActor
final class OfflineMapStore: ObservableObject {
    @Published private(set) var areas: [SavedOfflineMap] = []
    @Published private(set) var busy = false
    @Published var message: String?
    private let folder: URL?

    init() {
        do {
            let home = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var dir = home.appendingPathComponent("StrideOfflineMaps", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])
            folder = dir
            areas = files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
                guard file.pathExtension == "json", let uuid = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                      let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size <= OfflineMapPackage.byteLimit,
                      let data = try? Data(contentsOf: file), let package = try? OfflineMapPackage.decode(data) else { return nil }
                return SavedOfflineMap(id: uuid, package: package)
            }
        } catch { folder = nil; message = "Offline map storage unavailable." }
    }

    func download(_ url: URL) async {
        guard !busy else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            guard areas.count < 3 else { throw MapPackageError.limit }
            let data = try await Self.fetch(url)
            try add(data)
        } catch { message = error.localizedDescription }
    }

    private nonisolated static func fetch(_ url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let final = http.url, OfflineMapPackage.secureURL(final.absoluteString) != nil else { throw MapPackageError.download }
        guard response.expectedContentLength <= Int64(OfflineMapPackage.byteLimit) else { throw MapPackageError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < OfflineMapPackage.byteLimit else { throw MapPackageError.tooLarge }
            data.append(byte)
        }
        return data
    }

    func importFile(_ url: URL) {
        guard !busy else { return }
        busy = true; defer { busy = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= OfflineMapPackage.byteLimit else { throw MapPackageError.tooLarge }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: OfflineMapPackage.byteLimit + 1) ?? Data()
            try add(data)
        } catch { message = error.localizedDescription }
    }

    private func add(_ data: Data) throws {
        guard areas.count < 3 else { throw MapPackageError.limit }
        guard let folder else { throw MapPackageError.invalid }
        let package = try OfflineMapPackage.decode(data)
        guard !areas.contains(where: { $0.package == package }) else { message = "This map is already saved."; return }
        let id = UUID()
        try data.write(to: folder.appendingPathComponent(id.uuidString + ".json"), options: [.atomic, .completeFileProtection])
        areas.append(.init(id: id, package: package))
        message = "Map saved for offline use."
    }

    func remove(_ area: SavedOfflineMap) {
        guard !busy, let folder else { return }
        do {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(area.id.uuidString + ".json"))
            areas.removeAll { $0.id == area.id }
            message = "Map removed."
        } catch { message = "Could not remove map: " + error.localizedDescription }
    }
}

/// Draws saved vectors locally; no MapKit requests or network calls.
struct OfflineAreaCanvas: View {
    let package: OfflineMapPackage
    var routes: [RouteSegment] = []
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Canvas { context, size in
                    guard let b = package.bounds else { return }
                    let centerLat = (b.south + b.north) / 2
                    let longitudeFactor = max(0.08, cos(centerLat * .pi / 180))
                    let width = max((b.east - b.west) * longitudeFactor, 0.0001)
                    let height = max(b.north - b.south, 0.0001)
                    let scale = min(Double(size.width - 24) / width, Double(size.height - 24) / height) * zoom
                    func point(_ lon: Double, _ lat: Double) -> CGPoint {
                        CGPoint(x: size.width / 2 + CGFloat((lon - (b.west + b.east) / 2) * longitudeFactor * scale) + offset.width + drag.width,
                                y: size.height / 2 - CGFloat((lat - centerLat) * scale) + offset.height + drag.height)
                    }
                    for feature in package.paths.sorted(by: { layer($0.kind) < layer($1.kind) }) {
                        var path = Path()
                        for (i, p) in feature.coordinates.enumerated() {
                            let projected = point(p[0], p[1])
                            if i == 0 { path.move(to: projected) } else { path.addLine(to: projected) }
                        }
                        switch feature.kind {
                        case .park: path.closeSubpath(); context.fill(path, with: .color(.green.opacity(0.24)))
                        case .waterArea: path.closeSubpath(); context.fill(path, with: .color(.blue.opacity(0.25)))
                        case .building: path.closeSubpath(); context.fill(path, with: .color(.secondary.opacity(0.22)))
                        case .water: context.stroke(path, with: .color(.blue.opacity(0.55)), lineWidth: 3)
                        case .road: context.stroke(path, with: .color(.secondary.opacity(0.65)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        case .trail: context.stroke(path, with: .color(.brown.opacity(0.65)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3]))
                        }
                    }
                    for route in routes {
                        var path = Path()
                        for (i, p) in route.points.enumerated() {
                            let projected = point(p.longitude, p.latitude)
                            if i == 0 { path.move(to: projected) } else { path.addLine(to: projected) }
                        }
                        context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    }
                }
                .background(Theme.soft)
                .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in offset.width += value.translation.width; offset.height += value.translation.height })
                .accessibilityLabel("Offline vector map, \(package.name). Drag to pan.")
                VStack(spacing: 6) {
                    Button { zoom = min(8, zoom * 2) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44) }
                        .accessibilityLabel("Zoom in").disabled(zoom >= 8)
                    Button { zoom = max(1, zoom / 2) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44) }
                        .accessibilityLabel("Zoom out").disabled(zoom <= 1)
                    Button { zoom = 1; offset = .zero } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("Fit offline area")
                }.buttonStyle(.bordered).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)).padding(8)
            }.frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 17))
            if let license = OfflineMapPackage.secureURL(package.licenseURL) {
                Link(package.attribution, destination: license).font(.caption2)
            }
            Text("Saved map data · not turn-by-turn navigation").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func layer(_ kind: OfflineMapPackage.MapPath.Kind) -> Int {
        switch kind { case .park, .waterArea: return 0; case .building: return 1; case .water: return 2; case .road: return 3; case .trail: return 4 }
    }
}

@MainActor
struct OfflineMapsView: View {
    @EnvironmentObject private var store: OfflineMapStore
    @State private var address = Bundle.main.object(forInfoDictionaryKey: "StrideOfflineMapURL") as? String ?? ""
    @State private var importing = false
    @State private var confirmDownload = false
    @State private var pendingURL: URL?
    @State private var deleting: SavedOfflineMap?
    @State private var selected: UUID?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title: "Offline map areas", subtitle: "Save an attributed vector map package before leaving home.")
                VStack(alignment: .leading, spacing: 10) {
                    TextField("HTTPS map package URL", text: $address).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder)
                    Button {
                        pendingURL = OfflineMapPackage.secureURL(address.trimmingCharacters(in: .whitespacesAndNewlines))
                        confirmDownload = pendingURL != nil
                    } label: { Label("Download map area", systemImage: "arrow.down.circle") }.buttonStyle(PrimaryButtonStyle())
                        .disabled(store.busy || store.areas.count >= 3 || OfflineMapPackage.secureURL(address.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                    Button { importing = true } label: { Label("Import map JSON from Files", systemImage: "folder") }
                        .disabled(store.busy || store.areas.count >= 3)
                    if store.busy { ProgressView("Saving map…") }
                    Text("Use a provider that permits offline distribution. No Apple Maps or public tile-server cache. Up to 3 areas, 8 MB each. A download connects to the URL you enter; route coordinates are never sent.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
                if let message = store.message { Text(message).font(.subheadline).foregroundStyle(.secondary) }
                ForEach(store.areas) { area in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button { selected = selected == area.id ? nil : area.id } label: {
                                Label(area.package.name, systemImage: selected == area.id ? "chevron.down" : "map.fill")
                            }.font(.headline)
                            Spacer()
                            Button(role: .destructive) { deleting = area } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete \(area.package.name)").disabled(store.busy)
                        }
                        if selected == area.id { OfflineAreaCanvas(package: area.package).id(area.id) }
                        else { Text(area.package.attribution).font(.caption).foregroundStyle(.secondary) }
                    }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                }
            }.padding(20)
        }.background(Theme.background).navigationTitle("Offline maps")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result { case .success(let url): store.importFile(url); case .failure(let error): store.message = error.localizedDescription }
            }
            .confirmationDialog("Download this licensed area?", isPresented: $confirmDownload, titleVisibility: .visible) {
                Button("Download") { if let url = pendingURL { Task { await store.download(url) } }; pendingURL = nil }
                Button("Cancel", role: .cancel) { pendingURL = nil }
            } message: { Text("Connect to \(pendingURL?.host ?? "the chosen provider"). Continue only if this map's license allows offline use.") }
            .confirmationDialog("Remove offline map?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let area = deleting { store.remove(area) }; deleting = nil }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: { Text("This removes only the downloaded map; recorded activities are not affected.") }
    }
}
