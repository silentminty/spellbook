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
    @State private var days: [TripStory.FriendDay]?
    @State private var picked: Set<String>
    @State private var error: String?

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
            LazyVStack(alignment: .leading, spacing: 18) {
                heading.padding(.horizontal, 20)
                if let days {
                    if days.isEmpty {
                        Text("Nothing without a place was saved in the week after \(name).")
                            .font(.subheadline).foregroundStyle(Tokens.textSecondary).padding(.horizontal, 20)
                    }
                    ForEach(days) { section($0) }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30).accessibilityLabel("Finding photos")
                }
            }
            .padding(.top, 24).padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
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

    private func section(_ day: TripStory.FriendDay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Saved \(LocalClock.string(LocalClock.dateFromDayKey(day.dayKey), .weekdayDayMonth))")
                .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader).padding(.horizontal, 20)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 3)], spacing: 3) {
                ForEach(day.assets) { tile($0) }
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
                .overlay {
                    // Once something is picked, the rest steps back.
                    AssetImage(id: asset.id, thumbhash: asset.thumbhash).opacity(on || picked.isEmpty ? 1 : 0.55)
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if !asset.isImage {
                        Image(systemName: "video.fill").font(.caption2).foregroundStyle(.white).photoTextShadow().padding(7)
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
        .frame(maxWidth: 640)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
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
