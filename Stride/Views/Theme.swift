import SwiftUI
import UIKit

enum Theme {
    private static func adaptive(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let accent = adaptive(UIColor(red: 0.14, green: 0.42, blue: 0.26, alpha: 1),
                                 UIColor(red: 0.68, green: 0.87, blue: 0.61, alpha: 1))
    static var background: Color { if UserDefaults.standard.string(forKey: StrideAppearance.key) == "amoled" { return .black }; return adaptive(UIColor(red: 0.95, green: 0.96, blue: 0.93, alpha: 1),
                                     UIColor(red: 0.07, green: 0.10, blue: 0.08, alpha: 1)) }
    static var card: Color { if UserDefaults.standard.string(forKey: StrideAppearance.key) == "amoled" { return Color(white: 0.055) }; return adaptive(.white, UIColor(red: 0.13, green: 0.17, blue: 0.14, alpha: 1)) }
    static var soft: Color { if UserDefaults.standard.string(forKey: StrideAppearance.key) == "amoled" { return Color(red: 0.07, green: 0.15, blue: 0.10) }; return adaptive(UIColor(red: 0.89, green: 0.94, blue: 0.87, alpha: 1),
                               UIColor(red: 0.19, green: 0.28, blue: 0.20, alpha: 1)) }
    static let hero = Color(red: 0.08, green: 0.19, blue: 0.14)
    static let heroEnd = Color(red: 0.11, green: 0.29, blue: 0.20)
    static let mint = Color(red: 0.78, green: 0.96, blue: 0.67)
    static let heroText = Color(red: 0.73, green: 0.84, blue: 0.75)
}

struct BrandMark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "shoeprints.fill")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(Theme.mint)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 11))
                .rotationEffect(.degrees(-5))
            HStack(spacing: 0) {
                Text("stride").foregroundStyle(.primary)
                Text(".").foregroundStyle(Theme.accent)
            }
            .font(.system(size: 24, weight: .heavy, design: .default))
            .tracking(-1.2)
        }
        .accessibilityLabel("Stride")
    }
}

struct StorageStatus: View {
    @EnvironmentObject private var membership: MembershipStore
    var body: some View {
        Label(membership.storageLabel, systemImage: membership.cloudActive ? "cloud.fill" : "iphone")
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

struct RouteThumbnail: View {
    let segments: [RouteSegment]
    var body: some View {
        Canvas { context, size in
            let all = segments.flatMap(\.points)
            guard !all.isEmpty else { return }
            let latMin = all.map(\.latitude).min() ?? 0
            let latMax = all.map(\.latitude).max() ?? 0
            let lonMin = all.map(\.longitude).min() ?? 0
            let lonMax = all.map(\.longitude).max() ?? 0
            let span = max(latMax - latMin, lonMax - lonMin, 0.00005)
            let width = max(1, size.width - 16)
            let height = max(1, size.height - 16)
            let scale = min(width, height) / CGFloat(span)
            for segment in segments {
                var path = Path()
                for (index, point) in segment.points.enumerated() {
                    let x = size.width / 2 + CGFloat(point.longitude - (lonMin + lonMax) / 2) * scale
                    let y = size.height / 2 - CGFloat(point.latitude - (latMin + latMax) / 2) * scale
                    let location = CGPoint(x: x, y: y)
                    if index == 0 { path.move(to: location) } else { path.addLine(to: location) }
                }
                context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
        }
        .overlay {
            if !segments.contains(where: { $0.points.count > 1 }) {
                Image(systemName: "figure.walk").foregroundStyle(Theme.accent)
            }
        }
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 15))
        .accessibilityLabel("Recorded route preview")
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let unit: String
    let icon: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.60)
                    .lineLimit(1)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.bold())
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(Theme.hero)
            .background(Theme.mint, in: RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
