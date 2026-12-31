import MapKit
import SwiftUI

/// A dark map with a light on each place offered as home, and a house on the one in use. It can't be moved.
struct HomeMapView: View {
    let points: [GeoPoint]
    let home: GeoPoint?
    let names: [GeoPoint: HomeName]
    let choose: (GeoPoint) -> Void

    var body: some View {
        if let region = HomeMapRegion(points) {
            Map(position: .constant(.region(mapRegion(region))), interactionModes: []) {
                // The house comes last, so that it lies on top of lights close to it.
                ForEach(points.filter { $0 != home } + points.filter { $0 == home }, id: \.self) { point in
                    Annotation(names[point]?.city ?? "", coordinate: point.coordinate) {
                        light(point)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            // Keeps Apple's label clear of the round corner.
            .safeAreaPadding(8)
            .aspectRatio(528.0 / 430, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            // VoiceOver uses the lines under the map.
            .accessibilityHidden(true)
        }
    }

    private func mapRegion(_ region: HomeMapRegion) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: region.center.coordinate,
            span: MKCoordinateSpan(latitudeDelta: region.latitudeSpan, longitudeDelta: region.longitudeSpan))
    }

    private func light(_ point: GeoPoint) -> some View {
        let selected = point == home
        let size: CGFloat = selected ? 120 : 34
        return Button {
            choose(point)
        } label: {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: 0xFFC86E).opacity(0.75), .clear],
                            center: .center, startRadius: 0, endRadius: size * 0.48)
                    )
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
                House().opacity(selected ? 1 : 0)
            }
            .frame(width: 48, height: 48)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .overlay(alignment: .leading) {
            if let city = names[point]?.city {
                Text(city).font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Color(hex: 0xFFE2A0) : .white.opacity(0.78))
                    .shadow(color: Color(hex: 0x0A0720), radius: 4)
                    .fixedSize()
                    .offset(x: 46)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.3), value: selected)
    }
}

/// A small house, drawn 24 × 24 and shown a little larger.
private struct House: View {
    var body: some View {
        let walls = Path { path in
            path.move(to: CGPoint(x: 3, y: 11.5))
            path.addLine(to: CGPoint(x: 12, y: 4))
            path.addLine(to: CGPoint(x: 21, y: 11.5))
            path.addLine(to: CGPoint(x: 21, y: 20))
            path.addLine(to: CGPoint(x: 3, y: 20))
            path.closeSubpath()
        }
        ZStack {
            walls.fill(Color(hex: 0x1A1030))
            walls.stroke(Color(hex: 0xFFE2A0), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
            Path(CGRect(x: 10, y: 15, width: 4, height: 5)).fill(Color(hex: 0xFFD48A))
        }
        .frame(width: 24, height: 24)
        .scaleEffect(26.0 / 24)
    }
}
