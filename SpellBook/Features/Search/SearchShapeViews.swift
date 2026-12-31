import SwiftUI

/// What stands at the top of Search's full page, before the photos: what was said, one person's years or one place's map, and
/// the Best / Newest switch.
struct SearchShapeHeader: View {
    let model: SearchModel
    let width: CGFloat
    let height: CGFloat
    /// Opens a page on top of Search.
    let push: (Route) -> Void
    /// Puts the cursor in the field.
    let edit: () -> Void

    @Environment(Session.self) private var session

    private struct PersonRequest: Equatable {
        let id: String?
        let selection: SearchFollowUps.Selection?
        let photos: Int?
        let removed: Set<String>
        let favorites: [String: Bool]
        let selected: Int?
    }

    private struct PlaceRequest: Equatable {
        let area: SearchShape.Area?
        let selection: SearchFollowUps.Selection?
        let revision: Int
        let isReady: Bool
        let removed: Set<String>
        let favorites: [String: Bool]
        let trips: [SavedTrip]
    }

    private var yearless: SearchFollowUps.Selection? { model.countableYearless }

    /// The person's photos, once the list for the bubbles has them.
    private func photos(of id: String?) -> [PersonAsset]? {
        model.following.person.flatMap { $0.id == id ? $0.photos : nil }
    }

    private var years: (id: String, years: [SearchShape.Year])? {
        guard let id = SearchShaping.person(in: model.countable), let shape = model.shaping.person, shape.id == id,
            shape.selection == yearless, shape.years.count >= 2
        else { return nil }
        return (id, shape.years)
    }

    private var place: (map: SearchShape.Place, trips: [SavedTrip])? {
        guard let area = SearchShaping.place(in: model.countable), let shape = model.shaping.place,
            shape.map.area == area
        else { return nil }
        return (shape.map, shape.trips)
    }

    var body: some View {
        let personID = SearchShaping.person(in: model.countable)
        let area = SearchShaping.place(in: model.countable)
        VStack(spacing: 0) {
            if let words = model.sentence {
                SearchSentence(words: words, edit: edit).padding(.bottom, 18)
            }
            if let shown = years {
                person(shown.id, shown.years).padding(.bottom, 14)
            }
            if let shown = place {
                place(shown.map, shown.trips).padding(.bottom, 14)
            }
            if model.canSortNewest && !model.results.isEmpty {
                SearchSortSwitch(model: model).padding(.bottom, 8)
            }
        }
        .task(
            id: PersonRequest(
                id: personID, selection: yearless, photos: photos(of: personID)?.count,
                removed: session.actions.removedIDs, favorites: session.actions.favoriteOverrides,
                selected: model.selectedYear)
        ) {
            guard let personID, let selection = yearless, let photos = photos(of: personID) else { return }
            await model.shaping.count(
                personID, photos: photos, selection: selection, removed: session.actions.removedIDs,
                favorites: session.actions.favoriteOverrides, selected: model.selectedYear)
        }
        .task(
            id: PlaceRequest(
                area: area, selection: model.countable, revision: session.library.revision,
                isReady: session.library.state == .ready, removed: session.actions.removedIDs,
                favorites: session.actions.favoriteOverrides, trips: session.trips.trips)
        ) {
            guard let area, let selection = model.countable, session.library.state == .ready else { return }
            await model.shaping.map(
                area, in: session.library.assets, selection: selection, removed: session.actions.removedIDs,
                favorites: session.actions.favoriteOverrides, trips: session.trips.trips,
                library: { await session.libraryForTripsOnce() })
        }
    }

    // MARK: A person

    private func person(_ id: String, _ years: [SearchShape.Year]) -> some View {
        let name = session.people.person(id)?.displayName ?? "Unnamed"
        return VStack(alignment: .leading, spacing: 10) {
            SearchYearStrip(
                years: years, personID: id, name: name, selected: model.selectedYear, width: width, height: height,
                pick: { model.pick(year: $0) },
                open: { push(.personYear(personId: id, year: $0, month: nil)) })
            SearchShapeLink(title: "\(name) over time") { push(.people(id)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: A place

    private func place(_ place: SearchShape.Place, _ trips: [SavedTrip]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if let spot = place.spot { push(.atlasAt(spot)) }
            } label: {
                SearchPlaceMap(place: place, width: width, height: height)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Map of \(place.area.name)")
            .accessibilityHint("Opens Atlas there")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(trips) { trip in
                        SearchShapeLink(
                            title: LocalClock.string(trip.start, .monthYear), spoken: "Trip: \(trip.name)"
                        ) {
                            push(.lastTrip(tripID: trip.id))
                        }
                    }
                    SearchShapeLink(title: "Atlas") {
                        if let spot = place.spot { push(.atlasAt(spot)) }
                    }
                }
            }
        }
    }
}

/// The search in the person's own words, large, with the recognized ones in the colors of their chips.
private struct SearchSentence: View {
    let words: [SearchSelection.Word]
    let edit: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 33

    var body: some View {
        Button {
            Haptics.tap()
            edit()
        } label: {
            Text(
                AttributedString(
                    words, plain: .system(size: size, weight: .ultraLight),
                    recognized: .system(size: size, weight: .semibold))
            )
            .lineSpacing(3)
            .lineLimit(5)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget, alignment: .leading)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            // The model's answer colors a word a moment later.
            .contentTransition(.opacity)
            .animation(Motion.fade, value: words)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edits the search")
    }
}

/// A dark pill that leads on.
private struct SearchShapeLink: View {
    let title: String
    var spoken: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 7) {
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption2.weight(.heavy))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: Tokens.tapTarget)
            .background(Capsule().fill(Color.black.opacity(0.5)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken ?? title)
    }
}

/// A person's years side by side, oldest left, the chosen one (or the newest) wide.
private struct SearchYearStrip: View {
    @Environment(\.searchHovers) private var hovers
    let years: [SearchShape.Year]
    let personID: String
    let name: String
    let selected: Int?
    let width: CGFloat
    let height: CGFloat
    let pick: (Int) -> Void
    let open: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let spacing: CGFloat = 3
    /// How many times a narrow year the wide one is, where there is room.
    private static let spread: CGFloat = 3.4

    var body: some View {
        let wide = years.contains { $0.year == selected } ? selected : years.last?.year
        let gaps = Self.spacing * CGFloat(years.count - 1)
        let narrow = max(Tokens.tapTarget, (width - gaps) / (CGFloat(years.count - 1) + Self.spread))
        let large = max(narrow, width - gaps - narrow * CGFloat(years.count - 1))
        HStack(spacing: Self.spacing) {
            ForEach(years) { item in
                card(item, isWide: item.year == wide, width: item.year == wide ? large : narrow)
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: wide)
    }

    private func card(_ item: SearchShape.Year, isWide: Bool, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: isWide ? 26 : 18, style: .continuous)
        let isSelected = item.year == selected
        return Button {
            Haptics.tap()
            if isSelected { open(item.year) } else { pick(item.year) }
        } label: {
            PeoplePortraitImage(photo: item.cover, personID: personID)
                .allowsHitTesting(false)
                .frame(width: width, height: height)
                .overlay(alignment: .bottom) {
                    Text(isWide ? String(item.year) : "’" + String(item.year).suffix(2))
                        .font(.system(size: isWide ? 22 : 13, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30).padding(.bottom, 12)
                        .background(
                            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .modifier(PointerLift(on: hovers))
        .accessibilityLabel("\(name), \(String(item.year))")
        .accessibilityHint(isSelected ? "Opens the photos from that year" : "Shows that year's photos")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A place drawn dark, with a light at each group of photos and a few of them round. No live map: the land and water
/// are the pictures the Trips maps are made of.
private struct SearchPlaceMap: View {
    let place: SearchShape.Place
    let width: CGFloat
    let height: CGFloat

    @Environment(AppModel.self) private var app
    @State private var laid: (world: TripBoard.WorldRect, paper: TripPaper)?

    private static let photoSide: CGFloat = 52
    /// The paper's corners are round, so it is drawn larger than the card, out of sight there.
    private static let overscan: CGFloat = 1.3

    private struct Request: Equatable {
        let world: TripBoard.WorldRect
        let online: Bool
    }

    private var scale: CGFloat {
        max(width / TripBoard.size.width, height / TripBoard.size.height) * Self.overscan
    }

    private func position(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: width / 2 + (point.x - TripBoard.size.width / 2) * scale,
            y: height / 2 + (point.y - TripBoard.size.height / 2) * scale)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let most = log(Double(place.lights.first?.count ?? 1) + 1)
        ZStack {
            Color(hex: 0x10202C)
            paper
            ForEach(Array(place.lights.enumerated()), id: \.offset) { index, light in
                let size = 36 + 56 * log(Double(light.count) + 1) / max(most, 1)
                glow
                    .frame(width: size, height: size)
                    .bob(amplitude: 5, period: 3 + Double(index % 3), phase: Double(index) * 0.21)
                    .position(position(light.point))
            }
            ForEach(Array(place.rounds.enumerated()), id: \.element.photo.id) { index, light in
                AssetImage(
                    id: light.photo.id, thumbhash: light.photo.thumbhash, maxPixel: Int(Self.photoSide * 3)
                )
                .frame(width: Self.photoSide, height: Self.photoSide)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                .bloom(index: index)
                .position(position(light.point))
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        .contentShape(shape)
        .task(id: Request(world: place.board.world, online: app.network.isOnline)) { await load() }
    }

    private var glow: some View {
        Circle().fill(
            RadialGradient(
                stops: [
                    .init(color: Color(hex: 0xFFF4D8), location: 0.08),
                    .init(color: Color(hex: 0xFFBE60, opacity: 0.75), location: 0.28),
                    .init(color: .clear, location: 1),
                ], center: .center, startRadius: 0, endRadius: 46)
        )
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var paper: some View {
        if let laid, laid.world == place.board.world {
            ZStack {
                if let sea = laid.paper.sea {
                    Image(uiImage: sea).renderingMode(.template).resizable().foregroundStyle(Color(hex: 0x0A3A52))
                }
                if let land = laid.paper.land {
                    Image(uiImage: land).resizable().colorMultiply(Color(hex: 0x24364A))
                }
            }
            .frame(width: TripBoard.size.width * scale, height: TripBoard.size.height * scale)
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    /// Without a connection to the maps the lights stand on the dark card.
    private func load() async {
        guard laid?.world != place.board.world,
            let paper = await TripMapArt.shared.paper(for: place.board), !Task.isCancelled
        else { return }
        withAnimation(Motion.fade) { laid = (place.board.world, paper) }
    }
}

/// "Best" is the server's order, "Newest" goes by date.
private struct SearchSortSwitch: View {
    let model: SearchModel

    var body: some View {
        HStack {
            Text("Photos").capsLabel()
            Spacer()
            HStack(spacing: 0) {
                choice("Best", newest: false)
                choice("Newest", newest: true)
            }
            .padding(3)
            .glassCapsule(fill: 0.12)
        }
        .padding(.leading, 4)
    }

    private func choice(_ title: String, newest: Bool) -> some View {
        let isOn = model.newestFirst == newest
        return Button {
            guard !isOn else { return }
            Haptics.tick()
            withAnimation(Motion.snappy) { model.newestFirst = newest }
        } label: {
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: Tokens.tapTarget)
                .background(Capsule().fill(Color.white.opacity(isOn ? 0.26 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
