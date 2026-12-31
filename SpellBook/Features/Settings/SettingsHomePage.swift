import SwiftUI

/// Where Atlas puts the house: the places offered as home, and back to the detected one.
struct SettingsHomePage: View {
    let names: [GeoPoint: HomeName]
    @Environment(Session.self) private var session

    var body: some View {
        let library = session.library
        let candidates = library.homeCandidates
        VStack(alignment: .leading, spacing: 18) {
            if candidates.isEmpty {
                SettingsCaption("Not enough photos yet. Home is found from where you take photos at night.")
            } else {
                SettingsCaption("Atlas opens with your home in the middle. Tap a light to move the house.")
                HomeMapView(points: points, home: library.home, names: names) { library.homeOverride = $0 }
                VStack(spacing: 0) {
                    ForEach(Array(candidates.enumerated()), id: \.offset) { index, candidate in
                        row(candidate, index: index)
                    }
                }
            }
            if !candidates.isEmpty || library.homeOverride != nil {
                SettingsButton("Find it for me") { library.homeOverride = nil }
                    .disabled(library.homeOverride == nil)
                    .opacity(library.homeOverride == nil ? 0.5 : 1)
            }
        }
    }

    /// The candidates, and the home in use when it isn't one of them, as one chosen on another device.
    private var points: [GeoPoint] {
        let candidates = session.library.homeCandidates.map(\.point)
        guard let home = session.library.home, !candidates.contains(home) else { return candidates }
        return candidates + [home]
    }

    private func row(_ candidate: HomeLocator.Candidate, index: Int) -> some View {
        let selected = session.library.home == candidate.point
        return Button {
            session.library.homeOverride = candidate.point
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(candidate, index: index)).font(.body.weight(.medium))
                    Text("\(candidate.count) night photos").font(.footnote).foregroundStyle(Tokens.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark").font(.body.weight(.semibold))
                    .foregroundStyle(Color(hex: 0xFFE2A0))
                    .opacity(selected ? 1 : 0)
            }
            .padding(.vertical, 8)
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(hex: 0xE8B65C).opacity(0.5)).frame(height: 1.5)
            }
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Two places can have the same name, so those are numbered.
    private func name(_ candidate: HomeLocator.Candidate, index: Int) -> String {
        guard let name = names[candidate.point]?.long else {
            return String(format: "%.3f, %.3f", candidate.point.lat, candidate.point.lon)
        }
        let same = session.library.homeCandidates.count { names[$0.point]?.long == name }
        return same > 1 ? "\(name) · \(index + 1)" : name
    }
}
