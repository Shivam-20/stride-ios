import Foundation

/// A portable, attributed map area intended for offline redistribution.
/// Coordinate arrays use the GeoJSON longitude/latitude order. This is a
/// bounded vector package, not a MapKit tile cache or routing engine.
struct OfflineMapPackage: Codable, Equatable {
    let schemaVersion: Int
    let name: String
    let attribution: String
    let licenseURL: String
    let paths: [MapPath]
    struct MapPath: Codable, Equatable {
        let kind: Kind
        let coordinates: [[Double]]
        enum Kind: String, Codable { case road, trail, water, park, building, waterArea }
    }

    static let byteLimit = 8 * 1024 * 1024
    static let pathLimit = 5000
    static let pointLimit = 100_000

    struct Bounds: Equatable {
        var west: Double
        var east: Double
        var south: Double
        var north: Double
    }

    var bounds: Bounds? {
        var b: Bounds?
        for path in paths {
            for p in path.coordinates where p.count == 2 {
                if var existing = b {
                    existing.west = min(existing.west, p[0]); existing.east = max(existing.east, p[0])
                    existing.south = min(existing.south, p[1]); existing.north = max(existing.north, p[1])
                    b = existing
                } else { b = Bounds(west: p[0], east: p[0], south: p[1], north: p[1]) }
            }
        }
        return b
    }

    static func decode(_ data: Data) throws -> OfflineMapPackage {
        guard data.count <= byteLimit else { throw MapPackageError.tooLarge }
        let package = try JSONDecoder().decode(Self.self, from: data)
        guard package.schemaVersion == 1, !package.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              package.name.count <= 100,
              !package.attribution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              package.attribution.count <= 300,
              secureURL(package.licenseURL) != nil,
              !package.paths.isEmpty, package.paths.count <= pathLimit else { throw MapPackageError.invalid }
        var points = 0
        for path in package.paths {
            // Area rings must be closed; roads/trails/water lines need at least two points.
            let area = path.kind == .park || path.kind == .building || path.kind == .waterArea
            guard path.coordinates.count >= (area ? 4 : 2),
                  !area || path.coordinates.first == path.coordinates.last else { throw MapPackageError.invalid }
            points += path.coordinates.count
            guard points <= pointLimit else { throw MapPackageError.tooLarge }
            for p in path.coordinates {
                guard p.count == 2, p.allSatisfy(\.isFinite),
                      (-180.0...180.0).contains(p[0]), (-85.0...85.0).contains(p[1]) else { throw MapPackageError.invalid }
            }
        }
        guard let b = package.bounds, b.east - b.west <= 10, b.north - b.south <= 10,
              b.east > b.west || b.north > b.south else { throw MapPackageError.invalid }
        return package
    }

    static func secureURL(_ string: String) -> URL? {
        guard string.count <= 2048, let url = URL(string: string),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

enum MapPackageError: LocalizedError {
    case invalid, tooLarge, limit, download
    var errorDescription: String? {
        switch self {
        case .invalid: return "Invalid or unsupported map package. Choose an attributed Stride map JSON file."
        case .tooLarge: return "Map package exceeds the 8 MB or geometry limit."
        case .limit: return "Remove a saved area before adding another (maximum 3)."
        case .download: return "Could not download a map package over HTTPS."
        }
    }
}
