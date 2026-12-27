import SwiftUI

/// From friends: photos without a place saved in the week after a trip. Nothing is picked until you tap it,
/// because screenshots can be among them.
struct TripFriendsPicker: View {
    let trip: SavedTrip
    let library: TripSuggestions.Library
    /// Gets every picked photo, including earlier picks.
    let save: (Set<String>) throws -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var days: [TripStory.PhotoDay]?
    @State private var picked: Set<String>
    @State private var error: String?
    @State private var width: CGFloat = 0

    init(trip: SavedTrip, library: TripSuggestions.Library, save: @escaping (Set<String>) throws -> Void) {
        self.trip = trip
        self.library = library
        self.save = save
        _picked = State(initialValue: trip.addedAssetIDs)
    }

    private var name: String {
        let name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "the trip" : name
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                heading.padding(.horizontal, 20)
                if let days {
                    if days.isEmpty {
                        Text("Nothing without a place was saved in the week after \(name).")
                            .font(.subheadline).foregroundStyle(Tokens.textSecondary).padding(.horizontal, 20).padding(
                                .top, 18)
                    }
                    TripPhotoGrid(days: days, picked: $picked, dimsOthers: !picked.isEmpty, width: width) {
                        "Saved \($0)"
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30).accessibilityLabel("Finding photos")
                }
            }
            .padding(.top, 24).padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
        .background { AmbientBackground().ignoresSafeArea() }
        .task { days = await TripStory.friendDays(for: trip, others: session.trips.trips, library: library) }
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("From friends").titleStyle(42).accessibilityAddTraits(.isHeader)
                Text("No place, saved in the week after \(name)")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            Spacer(minLength: 8)
            GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
        }
    }

    private var saveBar: some View {
        let new = picked.subtracting(trip.addedAssetIDs).count
        return VStack(spacing: 8) {
            if let error {
                Text(error).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0xFF8A80))
            }
            TripSheetButton(title: new == 0 ? "Done" : "Add \(SpellSubtitle.photoCount(new)) to \(name)") {
                do {
                    if picked != trip.addedAssetIDs { try save(picked) }
                    dismiss()
                } catch {
                    self.error = "Couldn’t save the photos. \(error.localizedDescription)"
                }
            }
        }
        .tripSaveBar()
    }
}

/// The wide white button at the bottom of the trip sheets.
struct TripSheetButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Color(hex: 0x0B2830))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(.white.opacity(0.94), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
    }
}

extension View {
    /// The trip grids' bottom bar, over a fade so photos scroll away under it.
    func tripSaveBar() -> some View {
        frame(maxWidth: 640)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
    }
}

/// Days of photos to tick, for a trip's sheets. Goes inside a `LazyVStack` without spacing: each row is its own item with
/// a known height. A lazy grid per day would guess its height and make a long list jump while it scrolls.
struct TripPhotoGrid: View {
    let days: [TripStory.PhotoDay]
    @Binding var picked: Set<String>
    let dimsOthers: Bool
    /// The width of the list.
    let width: CGFloat
    /// A day's heading, made from its date.
    let heading: (String) -> String

    private static let gap: CGFloat = 3

    private struct Row: Identifiable {
        let id: String
        var dayKey: Int?
        var assets: ArraySlice<Asset> = []
    }

    var body: some View {
        if width > 0 {
            let columns = max(1, Int((width + Self.gap) / (110 + Self.gap)))
            let side = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
            ForEach(rows(columns: columns)) { row in
                if let dayKey = row.dayKey {
                    Text(heading(LocalClock.string(LocalClock.dateFromDayKey(dayKey), .weekdayDayMonth)))
                        .font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
                } else {
                    HStack(spacing: Self.gap) {
                        ForEach(row.assets) { tile($0).frame(width: side, height: side) }
                    }
                    .padding(.bottom, Self.gap)
                }
            }
        }
    }

    private func rows(columns: Int) -> [Row] {
        days.flatMap { day in
            [Row(id: "day\(day.dayKey)", dayKey: day.dayKey)]
                + stride(from: 0, to: day.assets.count, by: columns).map {
                    Row(id: day.assets[$0].id, assets: day.assets[$0..<min($0 + columns, day.assets.count)])
                }
        }
    }

    private func tile(_ asset: Asset) -> some View {
        let on = picked.contains(asset.id)
        return Button {
            Haptics.tick()
            if on { picked.remove(asset.id) } else { picked.insert(asset.id) }
        } label: {
            Color.black
                .aspectRatio(1, contentMode: .fit)
                .overlay { AssetImage(id: asset.id, thumbhash: asset.thumbhash).opacity(on || !dimsOthers ? 1 : 0.45) }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if asset.isVideo {
                        Image(systemName: "video.fill").font(.caption2).foregroundStyle(.white).photoTextShadow()
                            .padding(7)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(Color(hex: 0x0B2830)).opacity(on ? 1 : 0)
                        .frame(width: 26, height: 26)
                        .background(on ? .white : .black.opacity(0.3), in: Circle())
                        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                        .padding(7)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.fade, value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(asset.accessibilityLabel)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Choose photos: everything from the trip's days, ticked. Untick what doesn't belong; tick it again to put it back.
struct TripPhotoChooser: View {
    let trip: SavedTrip
    let library: TripSuggestions.Library
    /// Gets the photos to leave out.
    let save: (Set<String>) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var days: [TripStory.PhotoDay]?
    @State private var picked: Set<String> = []
    @State private var error: String?
    @State private var width: CGFloat = 0

    var body: some View {
        let all = Set((days ?? []).flatMap(\.assets).map(\.id))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose photos").titleStyle(42).accessibilityAddTraits(.isHeader)
                        Text("Untick what doesn’t belong. It stays in Immich.")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                    }
                    Spacer(minLength: 8)
                    GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
                }
                .padding(.horizontal, 20)
                if let days {
                    TripPhotoGrid(days: days, picked: $picked, dimsOthers: true, width: width) { $0 }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30).accessibilityLabel("Finding photos")
                }
            }
            .padding(.top, 24).padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let error {
                    Text(error).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0xFF8A80))
                }
                TripSheetButton(
                    title: picked.count == all.count ? "Done" : "Keep \(SpellSubtitle.photoCount(picked.count))"
                ) {
                    // Photos a switch hides right now keep their state.
                    let removed = trip.removedAssetIDs.subtracting(all).union(all.subtracting(picked))
                    do {
                        if removed != trip.removedAssetIDs { try save(removed) }
                        dismiss()
                    } catch {
                        self.error = "Couldn’t save the photos. \(error.localizedDescription)"
                    }
                }
                .disabled(days == nil)
            }
            .tripSaveBar()
        }
        .background { AmbientBackground().ignoresSafeArea() }
        .task {
            let found = await TripStory.choices(for: trip, library: library)
            picked = Set(found.flatMap(\.assets).map(\.id)).subtracting(trip.removedAssetIDs)
            days = found
        }
    }
}
