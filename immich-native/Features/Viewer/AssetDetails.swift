import SwiftUI
import MapKit

enum AssetText {
    /// "iPhone 17 Pro · 24 mm ƒ1.8 · 1/250 · HEIC"
    static func cameraLine(_ d: AssetDTO?) -> String? {
        guard let d else { return nil }
        var parts: [String] = []
        if let e = d.exifInfo {
            if let m = e.model { parts.append(m) } else if let m = e.make { parts.append(m) }
            var optics: [String] = []
            if let f = e.focalLength, f > 0 { optics.append("\(f.formatted(.number.precision(.fractionLength(0...1)))) mm") }
            if let n = e.fNumber, n > 0 { optics.append("ƒ\(n.formatted(.number.precision(.fractionLength(0...1))))") }
            if !optics.isEmpty { parts.append(optics.joined(separator: " ")) }
            if let t = e.exposureTime, !t.isEmpty { parts.append(t.contains("/") || t.hasSuffix("s") ? t : "\(t)s") }
            if let iso = e.iso { parts.append("ISO \(iso)") }
        }
        let ext = (d.originalFileName as NSString).pathExtension.uppercased()
        if !ext.isEmpty { parts.append(ext) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func place(_ a: Asset, _ d: AssetDTO?) -> String? {
        let city = d?.exifInfo?.city ?? a.city
        let country = d?.exifInfo?.country ?? a.country
        switch (city, country) {
        case let (c?, k?): return "\(c), \(k)"
        case let (c?, nil): return c
        case let (nil, k?): return k
        default: return nil
        }
    }
}

/// Bottom details peek: mini map, place and camera line, Favorite · Share · Delete.
struct DetailsPeekCard: View {
    let asset: Asset
    let detail: AssetDTO?
    let isFavorite: Bool
    let onFavorite: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void
    let onExpand: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Button(action: onExpand) {
                HStack(spacing: 12) {
                    if let c = coordinate {
                        MiniMap(coordinate: c).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)).frame(width: 52, height: 52)
                            .overlay(Image(systemName: "location.slash").foregroundStyle(Tokens.textTertiary))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AssetText.place(asset, detail) ?? "No location").font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        Text(AssetText.cameraLine(detail) ?? asset.typeLabel).font(.caption).foregroundStyle(Tokens.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up").font(.caption.weight(.bold)).foregroundStyle(Tokens.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Details")
            .accessibilityHint("Swipe up or tap for full details")

            HStack(spacing: 0) {
                action(isFavorite ? "heart.fill" : "heart", isFavorite ? "Unfavorite" : "Favorite", tint: isFavorite ? Color(hex: 0xFF6482) : .white, onFavorite)
                action("square.and.arrow.up", "Share", onShare)
                action("trash", "Delete", onDelete)
            }
        }
        .padding(14)
        .glass(cornerRadius: 26, fill: 0.10)
    }

    private var coordinate: CLLocationCoordinate2D? {
        if let lat = detail?.exifInfo?.latitude, let lon = detail?.exifInfo?.longitude { return CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        return asset.coordinate
    }

    private func action(_ icon: String, _ label: String, tint: Color = .white, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct MiniMap: View {
    let coordinate: CLLocationCoordinate2D
    var span: Double = 0.02
    var interactive = false

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))),
            interactionModes: interactive ? .all : []) {
            Annotation("", coordinate: coordinate) {
                Circle().fill(Tokens.fallbackAccent).frame(width: 10, height: 10).overlay(Circle().stroke(.white, lineWidth: 2))
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .colorScheme(.dark)
        .allowsHitTesting(interactive)
        .accessibilityHidden(!interactive)
    }
}

/// Full details: EXIF, people (faces), map, file info. Used as the swipe-up
/// sheet on iPhone and the inspector on iPad.
struct AssetDetailsView: View {
    let asset: Asset
    let detail: AssetDTO?
    let faces: [FaceDTO]
    var onPerson: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalClock.string(asset.localDate, .full)).font(.title3.weight(.bold)).foregroundStyle(.white)
                    Text([AssetText.place(asset, detail), asset.typeLabel].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                }
                if let desc = detail?.exifInfo?.description, !desc.isEmpty {
                    Text(desc).font(.body).foregroundStyle(.white)
                }
                if !people.isEmpty {
                    section("People") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(people, id: \.id) { p in
                                    Button { onPerson(p.id) } label: {
                                        VStack(spacing: 6) {
                                            PersonAvatar(personId: p.id, size: 56)
                                            Text(p.name.isEmpty ? "Unnamed" : p.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                        }
                                        .frame(width: 70)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(p.name), see over time")
                                }
                            }
                        }
                    }
                }
                if let c = coordinate {
                    section("Location") {
                        MiniMap(coordinate: c, span: 0.05, interactive: true)
                            .frame(height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                if let e = detail?.exifInfo {
                    section("Camera") {
                        grid([
                            ("Camera", [e.make, e.model].compactMap { $0 }.joined(separator: " ")),
                            ("Lens", e.lensModel ?? ""),
                            ("Aperture", e.fNumber.map { "ƒ\($0.formatted(.number.precision(.fractionLength(0...1))))" } ?? ""),
                            ("Shutter", e.exposureTime ?? ""),
                            ("ISO", e.iso.map(String.init) ?? ""),
                            ("Focal length", e.focalLength.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) mm" } ?? ""),
                        ])
                    }
                }
                section("File") {
                    grid([
                        ("Name", detail?.originalFileName ?? ""),
                        ("Type", detail?.originalMimeType ?? asset.typeLabel),
                        ("Size", (detail?.exifInfo?.fileSizeInByte).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""),
                        ("Dimensions", dimensions),
                        ("Duration", asset.durationMs.map { LocalClock.duration(ms: $0) } ?? ""),
                        ("Time zone", detail?.exifInfo?.timeZone ?? ""),
                    ])
                }
            }
            .padding(20)
        }
    }

    private var people: [PersonDTO] {
        var seen = Set<String>()
        var out: [PersonDTO] = []
        for p in (detail?.people ?? []) + faces.compactMap(\.person) where !seen.contains(p.id) {
            seen.insert(p.id); out.append(p)
        }
        return out
    }

    private var coordinate: CLLocationCoordinate2D? {
        if let lat = detail?.exifInfo?.latitude, let lon = detail?.exifInfo?.longitude, lat != 0 || lon != 0 {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return asset.coordinate
    }

    private var dimensions: String {
        let w = detail?.exifInfo?.exifImageWidth ?? detail?.width
        let h = detail?.exifInfo?.exifImageHeight ?? detail?.height
        guard let w, let h else { return "" }
        return "\(w) × \(h)"
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).capsLabel()
            content()
        }
    }

    private func grid(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.filter { !$0.1.isEmpty }, id: \.0) { r in
                HStack(alignment: .firstTextBaseline) {
                    Text(r.0).font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    Spacer(minLength: 16)
                    Text(r.1).font(.subheadline.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.trailing).textSelection(.enabled)
                }
                .padding(.vertical, 9)
                Divider().overlay(Color.white.opacity(0.08))
            }
        }
        .padding(.horizontal, 14)
        .glass(cornerRadius: 18, fill: 0.06)
    }
}
