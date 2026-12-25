import SwiftUI

/// Index the searchable place names once, before the search field filters the list.
nonisolated struct TripChoice: Identifiable, Sendable {
    let suggestion: TripSuggestions.Suggestion
    var name: String
    var places: Set<String>
    let samples: [TripCity: String]
    var id: String { suggestion.id }

    init(_ suggestion: TripSuggestions.Suggestion, states: PlaceStates.Table) {
        self.suggestion = suggestion
        name = suggestion.name
        var cities: [TripCity: String] = [:]
        var names = Set(suggestion.parts.flatMap(\.countries))
        for part in suggestion.parts {
            for asset in part.assets {
                if let city = TripCity(asset) {
                    cities[city] = asset.id
                    names.insert(city.city)
                }
            }
        }
        names.formUnion(cities.keys.compactMap { states[$0] })
        places = names
        samples = cities
    }

    static func matches(_ query: String, names: Set<String>, start: Int, end: Int) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return true }
        if text.count == 4, let year = Int(text), (start / 10000...end / 10000).contains(year) { return true }
        return names.contains { $0.localizedStandardContains(text) }
    }

    @concurrent func resolving(_ states: PlaceStates) async -> Self {
        let table = await states.resolve(samples)
        guard !table.isEmpty else { return self }
        var copy = self
        copy.places.formUnion(table.values)
        let ground = suggestion.parts.flatMap(\.assets).sorted(by: TripSuggestions.chronological)
        copy.name = TripSuggestions.name(TripSuggestions.parts(of: ground, states: table))
        return copy
    }
}

/// Add a trip: suggestions and your own trips by year. The trip page itself while there are no trips, otherwise a sheet.
struct TripChooser: View {
    let generation: Int
    let library: TripSuggestions.Library
    /// A sheet has its own background and a close button; on the page the bottom bar goes back.
    var isSheet = false
    let open: (UUID) -> Void

    private struct Request: Equatable {
        let generation: Int
        let saved: [SavedTrip]
    }

    /// What a saved trip's row shows besides its name and dates.
    private nonisolated struct SavedSummary: Sendable {
        let cover: Asset?
        let count: Int
        let cities: Int
        let places: Set<String>

        init(_ story: TripStory.Saved) {
            cover = story.days.filter { $0.cover != nil }.max { $0.assets.count < $1.assets.count }?.cover
            count = story.photoCount
            let cities = Set(story.parts.flatMap(\.assets).compactMap(TripCity.init))
            self.cities = cities.count
            places = Set(cities.map(\.city)).union(story.parts.flatMap(\.countries))
        }
    }

    private struct Row: Identifiable {
        let id: String
        let trip: SavedTrip
        let cover: Asset?
        let detail: String
        var choice: TripChoice?
    }

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var choices: [TripChoice] = []
    @State private var resolved: [String: TripChoice] = [:]
    @State private var summaries: [UUID: SavedSummary] = [:]
    @State private var draft: SavedTrip?
    @State private var loading = true

    var body: some View {
        let saved = session.trips.trips
        let today = LocalClock.dayKey(SpellDeckView.today())
        let years = Dictionary(grouping: rows(saved)) { $0.trip.startDay / 10000 }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                heading
                searchField
                Button {
                    draft = SavedTrip(name: "", startDay: today, endDay: today)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar")
                        Text("Choose dates myself")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                    }
                    .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let error = session.trips.loadError {
                    Text("Couldn’t read your saved trips. \(error)")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0xFF8A80))
                }
                ForEach(years.keys.sorted(by: >), id: \.self) { year in
                    Text(verbatim: String(year)).titleStyle(30).accessibilityAddTraits(.isHeader).padding(.top, 10)
                    ForEach((years[year] ?? []).sorted { $0.trip.startDay > $1.trip.startDay }) { row($0) }
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30).accessibilityLabel("Finding places")
                } else if years.isEmpty {
                    Text(query.isEmpty ? "No places found yet. Choose the dates yourself." : "Nothing for “\(query)”.")
                        .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                        .frame(maxWidth: .infinity).padding(.top, 30)
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 20).padding(.top, isSheet ? 24 : 12).padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background { if isSheet { AmbientBackground().ignoresSafeArea() } }
        .sheet(item: $draft) { trip in
            TripEditor(trip: trip, editing: false, generation: generation, library: library) { id in
                draft = nil
                open(id)
            }
        }
        .task(id: Request(generation: generation, saved: saved)) {
            let states = await session.placeStates.knownStates
            let suggestions = await TripSuggestions.suggestions(in: library, saved: saved, states: states)
            let library = library
            let (found, yours) = await Task.detached {
                var yours: [UUID: SavedSummary] = [:]
                for trip in saved {
                    yours[trip.id] = SavedSummary(await TripStory.build(trip, library: library, states: states))
                }
                return (suggestions.filter { $0.endDay <= today }.map { TripChoice($0, states: states) }, yours)
            }.value
            guard !Task.isCancelled else { return }
            resolved = [:]
            choices = found
            summaries = yours
            loading = false
        }
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add a trip").titleStyle(42).accessibilityAddTraits(.isHeader)
                Text("Places you’ve been. Tap one to check it.")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            Spacer(minLength: 8)
            if isSheet { GlassIconButton(systemName: "xmark", label: "Close") { dismiss() } }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.body.weight(.semibold)).accessibilityHidden(true)
            TextField("Place or year", text: $query)
                .autocorrectionDisabled().submitLabel(.search)
                .accessibilityLabel("Search a place or a year")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Tokens.textSecondary)
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 2)
        .frame(minHeight: 48)
        .glassCapsule()
    }

    private func rows(_ saved: [SavedTrip]) -> [Row] {
        let yours = saved.compactMap { trip -> Row? in
            let summary = summaries[trip.id]
            guard
                TripChoice.matches(
                    query, names: (summary?.places ?? []).union([trip.name]), start: trip.startDay, end: trip.endDay)
            else { return nil }
            return Row(
                id: trip.id.uuidString, trip: trip, cover: summary?.cover,
                detail: detail(trip, cities: summary?.cities ?? 0, count: summary?.count))
        }
        let suggested = choices.compactMap { original -> Row? in
            let choice = resolved[original.id] ?? original
            let suggestion = choice.suggestion
            guard
                TripChoice.matches(
                    query, names: choice.places.union([choice.name]), start: suggestion.startDay, end: suggestion.endDay
                )
            else { return nil }
            let trip = SavedTrip(name: choice.name, startDay: suggestion.startDay, endDay: suggestion.endDay)
            return Row(
                id: choice.id, trip: trip, cover: suggestion.cover,
                detail: detail(trip, cities: choice.samples.count, count: suggestion.count), choice: choice)
        }
        return yours + suggested
    }

    /// "Sep 12–17 · 6 cities · 214 photos"
    private func detail(_ trip: SavedTrip, cities: Int, count: Int?) -> String {
        [
            LocalClock.dayRange(start: trip.start, end: trip.end, showsYear: false),
            cities > 1 ? "\(cities) cities" : nil,
            count.map { SpellSubtitle.photoCount($0) },
        ].compactMap(\.self).joined(separator: " · ")
    }

    private func row(_ row: Row) -> some View {
        Button {
            Haptics.tick()
            if row.choice == nil { open(row.trip.id) } else { draft = row.trip }
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let cover = row.cover {
                        AssetImage(id: cover.id, thumbhash: cover.thumbhash)
                    } else {
                        Image(systemName: SpellLore.emblem(.lastTrip)).foregroundStyle(Tokens.textSecondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1))
                    }
                }
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.trip.name).font(.headline.weight(.heavy)).foregroundStyle(.white)
                    Text(row.detail).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: row.choice == nil ? "checkmark" : "plus")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(row.choice == nil ? .white : Color(hex: 0x0B2830))
                    .frame(width: 34, height: 34)
                    .background { if row.choice != nil { Circle().fill(.white.opacity(0.92)) } }
            }
            .frame(minHeight: 68).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.choice == nil ? "" : "Add ")\(row.trip.name), \(row.detail)")
        .accessibilityValue(row.choice == nil ? "Added" : "")
        .accessibilityAddTraits(.isButton)
        // Only the rows on screen ask for their states.
        .task(id: row.id) {
            guard let choice = row.choice, resolved[choice.id] == nil else { return }
            let update = await choice.resolving(session.placeStates)
            if !Task.isCancelled { resolved[choice.id] = update }
        }
    }
}

/// Check the trip: its map, name, dates and switches, before adding it or while editing it.
struct TripEditor: View {
    let editing: Bool
    let generation: Int
    let library: TripSuggestions.Library
    let open: (UUID) -> Void

    private struct WindowKey: Equatable {
        let generation: Int
        let dates: ClosedRange<Int>
        let added: Set<String>
        let removed: Set<String>
    }
    private struct PreviewKey: Equatable {
        let window: WindowKey
        let membership: SavedTrip
    }

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SavedTrip
    /// The photos of the chosen dates, kept so a switch doesn't search the library again.
    @State private var window: TripStory.Window?
    @State private var windowKey: WindowKey?
    @State private var preview: TripStory.Saved?
    @State private var scene: TripScene?
    /// Photos saved in the week after the trip, maybe from friends.
    @State private var friendCount = 0
    @State private var pickingFriends = false
    @State private var choosingPhotos = false
    @State private var shownPhoto: Asset?
    @State private var error: String?

    init(
        trip: SavedTrip, editing: Bool, generation: Int, library: TripSuggestions.Library,
        open: @escaping (UUID) -> Void
    ) {
        _draft = State(initialValue: trip)
        self.generation = generation
        self.editing = editing
        self.library = library
        self.open = open
    }

    /// The draft without its name, which changes nothing about the photos.
    private var membership: SavedTrip {
        var trip = draft
        trip.name = ""
        return trip
    }

    var body: some View {
        let today = SpellDeckView.today()
        let key = WindowKey(
            generation: generation, dates: draft.startDay...draft.endDay, added: draft.addedAssetIDs,
            removed: draft.removedAssetIDs)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                heading
                map
                if let preview, preview.photoCount > 0 { photoStrip(preview.assets) }
                field("Name") {
                    TextField("Trip name", text: $draft.name)
                        .font(.body.weight(.bold)).submitLabel(.done).accessibilityLabel("Trip name")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { dates(today: today) }
                    VStack(spacing: 10) { dates(today: today) }
                }
                if let preview {
                    if !preview.days.isEmpty || !draft.removedAssetIDs.isEmpty {
                        row(
                            "Choose photos",
                            detail: draft.removedAssetIDs.isEmpty
                                ? "Take out what doesn’t belong" : "\(draft.removedAssetIDs.count) left out",
                            symbol: "photo.stack", action: "Choose"
                        ) { choosingPhotos = true }
                    }
                    if preview.unplacedCount > 0 {
                        toggle(
                            "\(SpellSubtitle.photoCount(preview.unplacedCount)) without a place",
                            detail: "Taken on these days",
                            symbol: "mappin.slash", isOn: $draft.includesUnplaced)
                    }
                    if !preview.planeIDs.isEmpty {
                        toggle(
                            "\(SpellSubtitle.photoCount(preview.planeIDs.count)) from the plane",
                            detail: "Never used for the name or map",
                            symbol: "airplane", isOn: $draft.includesPlane)
                    }
                    if friendCount > 0 {
                        let picked = draft.addedAssetIDs.count
                        row(
                            "\(friendCount) saved after you got home",
                            detail: picked > 0 ? "\(picked) picked" : "Maybe from friends",
                            symbol: "person.2", action: "Pick"
                        ) { pickingFriends = true }
                    }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { saveBar(today: today) }
        .background { AmbientBackground().ignoresSafeArea() }
        .environment(\.timeZone, LocalClock.calendar.timeZone)
        .fullScreenCover(item: $shownPhoto) { photo in
            TripPhotoPreview(assets: preview?.assets ?? [photo], first: photo)
        }
        .sheet(isPresented: $pickingFriends) {
            TripFriendsPicker(trip: draft, library: library) {
                draft.addedAssetIDs = $0
                draft.removedAssetIDs.subtract($0)
            }
        }
        .sheet(isPresented: $choosingPhotos) {
            TripPhotoChooser(trip: draft, library: library) { draft.removedAssetIDs = $0 }
        }
        .task(id: PreviewKey(window: key, membership: membership)) {
            let source: TripStory.Window
            if let window, windowKey == key {
                source = window
            } else {
                source = await TripStory.window(for: membership, library: library)
                guard !Task.isCancelled else { return }
                window = source
                windowKey = key
            }
            let story = await TripStory.build(membership, window: source)
            let map = await Task.detached { TripScene.whole(story) }.value
            let friends = await TripStory.friendDays(for: membership, others: session.trips.trips, library: library)
            guard !Task.isCancelled else { return }
            friendCount = friends.reduce(0) { $0 + $1.assets.count }
            preview = story
            scene = map
        }
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Check the trip").titleStyle(42).accessibilityAddTraits(.isHeader)
                Text(preview.map { SpellSubtitle.photoCount($0.photoCount) } ?? "Counting photos")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                    .contentTransition(.numericText())
                    .animation(Motion.fade, value: preview?.photoCount)
            }
            Spacer(minLength: 8)
            GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
        }
    }

    private var map: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: 0x1D6470), Color(hex: 0x0B2830)], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0,
                endRadius: 210)
            if let scene {
                TripBoardView(scene: scene, width: 230, shown: scene.busiest(6, spacing: 60), pinScale: 0.9)
                    .offset(y: 12)
            }
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Everything the trip would hold, so you can see what you're adding. A tap shows a photo full screen.
    private func photoStrip(_ assets: [Asset]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(assets) { asset in
                    Button {
                        shownPhoto = asset
                    } label: {
                        AssetTile(asset: asset, size: 72, radius: 12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(asset.accessibilityLabel)
                    .contextMenu {
                        Button("Remove from trip", systemImage: "minus.circle", role: .destructive) {
                            draft.leaveOut(asset)
                        }
                    }
                }
            }
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollIndicators(.hidden)
        .frame(height: 72)
        .padding(.horizontal, -20)
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
            content().frame(minHeight: 30)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func dates(today: Date) -> some View {
        field("From") {
            DatePicker(
                "First day",
                selection: Binding(
                    get: { draft.start },
                    set: {
                        draft.startDay = LocalClock.dayKey($0)
                        draft.endDay = max(draft.startDay, draft.endDay)
                    }), in: ...max(today, draft.start), displayedComponents: .date
            ).labelsHidden()
        }
        field("To") {
            DatePicker(
                "Last day", selection: Binding(get: { draft.end }, set: { draft.endDay = LocalClock.dayKey($0) }),
                in: draft.start...max(today, draft.start), displayedComponents: .date
            ).labelsHidden()
        }
    }

    private func toggle(_ title: String, detail: String, symbol: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.bold)).tabular()
                    Text(detail).font(.footnote).foregroundStyle(Tokens.textSecondary)
                }
            }
            .foregroundStyle(.white)
        }
        .tint(Tokens.fallbackAccent)
        .frame(minHeight: 58)
    }

    private func row(_ title: String, detail: String, symbol: String, action: String, open: @escaping () -> Void)
        -> some View
    {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.bold)).tabular()
                    Text(detail).font(.footnote).foregroundStyle(Tokens.textSecondary)
                }
                Spacer(minLength: 8)
                Text(action).font(.subheadline.weight(.bold))
                Image(systemName: "chevron.right").font(.footnote.weight(.bold))
            }
            .foregroundStyle(.white)
            .frame(minHeight: 58).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func saveBar(today: Date) -> some View {
        VStack(spacing: 8) {
            if let error {
                Text(error).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0xFF8A80))
            }
            TripSheetButton(title: editing ? "Done" : "Add trip", action: save)
                .disabled(!draft.canSave(today: today))
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    private func save() {
        if editing && !session.trips.trips.contains(where: { $0.id == draft.id }) {
            dismiss()
            return
        }
        var trip = draft
        trip.name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if editing { try session.trips.update(trip) } else { try session.trips.add(trip) }
            Haptics.tap()
            open(trip.id)
        } catch {
            self.error = "Couldn’t save the trip. \(error.localizedDescription)"
        }
    }
}
