import SwiftUI

extension EnvironmentValues {
    /// The section whose navigation stack a view is in (set by the root views), so a screen can tell whether it
    /// is the one on screen.
    @Entry var stackSection: AppSection? = nil
    @Entry var inSearchStack = false
}

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case home, allPhotos, people, atlas, play, search, trash

    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Home"
        case .allPhotos: "All photos"
        case .people: "People"
        case .atlas: SpellID.passport.title
        case .play: SpellID.play.title
        case .search: "Search"
        case .trash: "Trash"
        }
    }
    var icon: String {
        switch self {
        case .home: "house.fill"
        case .allPhotos: "square.grid.3x3.fill"
        case .people: "person.2.fill"
        case .atlas: SpellLore.emblem(.passport)
        case .play: SpellLore.emblem(.play)
        case .search: "magnifyingglass"
        case .trash: "trash"
        }
    }
    /// The spell whose page this section is.
    var spell: SpellID? {
        switch self {
        case .people: .peopleOverTime
        case .atlas: .passport
        case .play: .play
        case .home, .allPhotos, .search, .trash: nil
        }
    }
    /// The sections on the iPhone dial, in dial order.
    static let phoneBar: [AppSection] = [.allPhotos, .home, .people]

    static func restored(_ value: String, in sections: [AppSection] = allCases) -> AppSection {
        guard let section = Self(rawValue: value), sections.contains(section) else { return .home }
        return section
    }
}

/// How the By heart page begins.
enum ByHeartOpening: Hashable {
    /// It opens on the current favorite and plays that favorite's arrival once, without the slide.
    case arrival
    /// It opens on the photo the Home tile shows, in full color, standing still.
    case standingStill
    /// It opens on this favorite, in full color, standing still. If it isn't one anymore, the page opens as `.arrival`.
    case photo(String)
}

/// A photos page is identified by its opening, while its assets follow library revisions.
struct AtlasPhotoRoute: Hashable {
    let id: UUID
    let area: Atlas.Library.OpenArea
    let title: String
    let revision: Int
    let omittingCountry: Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum Route: Hashable {
    case daydream
    case savedDays
    case savedDay(UUID)
    case play(stationID: String? = nil)
    case echoesSounds
    /// Settings → Developer: numbers for planning Daydream.
    case daydreamStats
    case echoesPreview
    case people(String?)
    /// `with`: the People page's With / Only filter, carried to the year page.
    case personYear(personId: String, year: Int, month: Int?, with: PersonTimeline.Together = .init())
    case trash
    case settings
    case assetGrid(title: String, ids: [String])
    case allPhotos
    /// `withThisYear`: the page is about the date of a photo, so photos from the day key's own year are on it too.
    /// `photoID`: that photo, which stands for its year on iPhone.
    case yearsAgoToday(dayKey: Int, initialYear: Int?, withThisYear: Bool = false, photoID: String? = nil)
    case palette(year: Int)
    case livePortraits(assetId: String?)
    case spin(startSpinning: Bool = false)
    /// The whole earth with every located photo.
    case atlas
    /// The same page, which flies down to where a photo was taken.
    case atlasAt(AtlasSpot)
    case atlasPhotos(AtlasPhotoRoute)
    /// Standing inside a panorama or 360° photo; nil opens today's place. All places is always underneath.
    case wideWorld(assetID: String? = nil)
    /// Every panorama and 360° photo, the page Home opens; `current` is the photo it stands at first.
    case wideWorldPlaces(current: String?)
    /// The By heart page. `opening` says how it begins: the Home tile will pass `.standingStill`.
    case byHeart(opening: ByHeartOpening = .arrival)
    /// Every favorite, by year; pushed from the By heart page.
    case allFavorites
    /// Every trip, by year.
    case trips
    /// One trip's page; nil opens the trip Home shows.
    case lastTrip(tripID: UUID?)
    /// More like this: photos like one, around it. The page's state comes with its route.
    case similar(SimilarPhotos)
}

/// Where a pushed page's back orb leads: the page underneath, or the stack's root section.
struct BackTarget: Equatable {
    let icon: String
    let title: String

    /// The page under the top of `path`; the root section when only one page is pushed.
    static func below(path: [Route], root: AppSection) -> BackTarget {
        guard path.count >= 2 else { return BackTarget(icon: root.barIcon, title: root.title) }
        return path[path.count - 2].backTarget
    }

    /// The page on top of `path`, which the Viewer covers; the root section when nothing is pushed.
    static func top(path: [Route], root: AppSection) -> BackTarget {
        path.last?.backTarget ?? BackTarget(icon: root.barIcon, title: root.title)
    }
}

extension Route {
    /// How this page is named and drawn on the back orb of a page pushed over it.
    var backTarget: BackTarget {
        switch self {
        case .yearsAgoToday:
            BackTarget(icon: SpellLore.emblem(.yearsAgoToday), title: SpellID.yearsAgoToday.title)
        case .palette: BackTarget(icon: SpellLore.emblem(.colorOfYear), title: SpellID.colorOfYear.title)
        case .livePortraits: BackTarget(icon: SpellLore.emblem(.livePortraits), title: SpellID.livePortraits.title)
        case .spin: BackTarget(icon: SpellLore.emblem(.spin), title: SpellID.spin.title)
        case .atlas, .atlasAt: BackTarget(icon: SpellLore.emblem(.passport), title: SpellID.passport.title)
        case .atlasPhotos(let photos): BackTarget(icon: "square.grid.2x2", title: photos.title)
        case .byHeart: BackTarget(icon: SpellLore.emblem(.silver), title: SpellID.silver.title)
        case .allFavorites: BackTarget(icon: "square.grid.2x2", title: "All favorites")
        case .trips: BackTarget(icon: "square.grid.2x2", title: "All trips")
        case .lastTrip: BackTarget(icon: SpellLore.emblem(.lastTrip), title: SpellID.lastTrip.title)
        case .savedDays: BackTarget(icon: "books.vertical.fill", title: "Saved days")
        case .daydream, .savedDay:
            BackTarget(icon: SpellLore.emblem(.impossibleDay), title: SpellID.impossibleDay.title)
        case .play, .echoesPreview: BackTarget(icon: AppSection.play.icon, title: AppSection.play.title)
        case .echoesSounds: BackTarget(icon: SpellLore.emblem(.play), title: "Echoes sounds")
        case .wideWorld: BackTarget(icon: SpellLore.emblem(.wideWorld), title: SpellID.wideWorld.title)
        case .wideWorldPlaces:
            BackTarget(icon: "point.topleft.down.to.point.bottomright.curvepath", title: "All places")
        case .daydreamStats: BackTarget(icon: "stopwatch", title: "Daydream test")
        case .allPhotos: BackTarget(icon: AppSection.allPhotos.barIcon, title: AppSection.allPhotos.title)
        case .people, .personYear: BackTarget(icon: AppSection.people.barIcon, title: AppSection.people.title)
        case .trash: BackTarget(icon: AppSection.trash.icon, title: AppSection.trash.title)
        case .settings: BackTarget(icon: "gearshape", title: "Settings")
        case .similar: BackTarget(icon: "circle.hexagongrid", title: "More like this")
        case .assetGrid(let title, _): BackTarget(icon: "square.grid.2x2", title: title)
        }
    }
}

extension Route {
    var isAtlas: Bool {
        switch self {
        case .atlas, .atlasAt: true
        default: false
        }
    }

    /// The spell this page belongs to.
    var spell: SpellID? {
        switch self {
        case .yearsAgoToday: .yearsAgoToday
        case .palette: .colorOfYear
        case .livePortraits: .livePortraits
        case .people, .personYear: .peopleOverTime
        case .trips, .lastTrip: .lastTrip
        case .spin: .spin
        case .play, .echoesSounds, .echoesPreview: .play
        case .byHeart, .allFavorites: .silver
        case .atlas, .atlasAt, .atlasPhotos: .passport
        case .daydream, .savedDays, .savedDay, .daydreamStats: .impossibleDay
        case .wideWorld, .wideWorldPlaces: .wideWorld
        case .trash, .settings, .assetGrid, .allPhotos, .similar: nil
        }
    }
}

extension PhotoSpell.Opening {
    /// The pages that open the spell at the photo, in the order to push them. The last one is on top.
    var routes: [Route] {
        switch self {
        case .wideWorld(let assetID): [.wideWorldPlaces(current: assetID), .wideWorld(assetID: assetID)]
        case .livePortrait(let assetID): [.livePortraits(assetId: assetID)]
        case .trip(let id): [.lastTrip(tripID: id)]
        case .person(let id, let year, let month): [.personYear(personId: id, year: year, month: month)]
        case .date(let dayKey, let year, let assetID):
            [.yearsAgoToday(dayKey: dayKey, initialYear: year, withThisYear: true, photoID: assetID)]
        case .atlas(let spot): [.atlasAt(spot)]
        case .byHeart(let assetID): [.byHeart(opening: .photo(assetID))]
        case .palette(let year): [.palette(year: year)]
        }
    }
}

struct ViewerRequest: Identifiable {
    let id = UUID()
    var photos: ViewerPhotos
    var index: Int
    /// Lets the viewer extend the list when it reaches an edge (timeline).
    var followsTimeline = false
    /// Plays the opened recording with sound, from this many seconds in. Nil opens it as usual, muted.
    var soundStart: TimeInterval?
    /// Called once a viewer opened with sound is gone and the audio is free again.
    var onSoundEnd: (() -> Void)?
    /// The page the Viewer covers, for its back button.
    var underneath = BackTarget(icon: AppSection.home.barIcon, title: AppSection.home.title)
    /// Opened from All photos, where back already leads.
    var isOverAllPhotos = false
    /// The spell whose page the Viewer covers.
    var spell: SpellID?
    /// The More like this page the Viewer covers. Its own More like this goes on there.
    var similar: SimilarPhotos?
    /// The place on the page it grows out of and shrinks back into. Nil is the photo it opens on.
    var zoomID: String?
    /// Its photo flies from Home's fan and back (`FanFlight`), in place of the zoom.
    var flies = false
    /// Told about every photo it goes on to, for a page that follows underneath.
    var onPhoto: ((Asset) -> Void)?
    /// The photo page as it was left for a spell, when it opens again.
    var model: ViewerModel?

    /// The same page without the photos deleted meanwhile: at the neighbor if its own photo is gone, and nil if none are left.
    func without(_ removed: Set<String>) -> ViewerRequest? {
        var pages = ViewerPages(photos: photos, index: index)
        pages.remove(removed)
        guard !pages.photos.isEmpty else { return nil }
        var request = self
        request.photos = pages.photos
        request.index = pages.index
        return request
    }
}

/// The ID picks the exact tile. The capture day also gives the timeline a fallback if the tile is unavailable.
struct AllPhotosAssetTarget: Equatable {
    let id: String
    let day: Date
    let monthKeys: [Int]

    init(_ asset: Asset) {
        id = asset.id
        day = LocalClock.startOfDay(asset.localDate)
        let localMonth = LocalClock.monthKey(day)
        let utcMonth = LocalClock.monthKey(asset.fileCreatedAt)
        monthKeys = localMonth == utcMonth ? [localMonth] : [localMonth, utcMonth]
    }

    func item(in assets: [Asset]) -> Int? {
        assets.firstIndex { $0.id == id }
    }
}

@Observable final class Router {
    // An exact landing belongs to the page that was visible when it was requested.
    var section: AppSection = .home {
        didSet {
            if section != oldValue && !showSearch { allPhotosAsset = nil }
            forgetPhotoIfLeft()
        }
    }
    var paths: [AppSection: [Route]] = [:] {
        didSet {
            if atlasTilePlace != nil, paths[.home]?.contains(.atlas) != true { atlasTilePlace = nil }
            if !showSearch && paths[section, default: []] != oldValue[section, default: []] {
                allPhotosAsset = nil
            }
            forgetPhotoIfLeft()
        }
    }
    var viewer: ViewerRequest?
    var showSearch = false {
        didSet {
            if showSearch != oldValue { allPhotosAsset = nil }
            if !showSearch {
                searchPage = nil
                photoOverSearch = nil
            }
            forgetPhotoIfLeft()
        }
    }
    /// What full-screen search shows, for as long as it is open.
    @ObservationIgnored var searchPage: SearchPage?
    /// The photos that spells or All photos were opened from, the latest one last. A photo opened from a spell's page can lead to
    /// another spell; each way back then leads to the one before.
    private var photoReturns: [PhotoReturn] = []
    /// The photo page on its way back over search.
    @ObservationIgnored private var photoOverSearch: ViewerRequest?
    var searchSeed: String?
    /// The full-screen search has its own stack, independent of the iPad Search section.
    var searchPath: [Route] = [] {
        didSet { if showSearch && searchPath != oldValue { allPhotosAsset = nil } }
    }
    var searchViewer: ViewerRequest?
    @ObservationIgnored private var assetToRevealAfterViewer: Asset?
    /// The photo on its way to All photos; the grid takes it once the tile is in place.
    @ObservationIgnored private var photoFlight: PhotoFlight?
    /// Home is being arranged. The search button makes way for the edit bar.
    var arrangingHome = false
    var selectedAssetForInspector: Asset?
    /// Person to preselect when People opens (long-press a face anywhere).
    var peopleFocus: String?
    /// Month (any day in it) All photos should scroll to when it opens; the grid clears it.
    var allPhotosMonth: Date? {
        didSet {
            if allPhotosMonth != nil {
                allPhotosDay = nil
                allPhotosAsset = nil
            }
        }
    }
    /// Local wall-clock day All photos should show in Days; the grid clears it after landing.
    var allPhotosDay: Date? {
        didSet {
            if allPhotosDay != nil {
                allPhotosMonth = nil
                allPhotosAsset = nil
            }
        }
    }
    /// An exact tile to reveal in Days; the active grid clears it after landing.
    var allPhotosAsset: AllPhotosAssetTarget? {
        didSet {
            if allPhotosAsset != nil {
                allPhotosMonth = nil
                allPhotosDay = nil
            }
        }
    }
    /// Incremented when All photos is selected while already active; the grid consumes it by scrolling to the top.
    var allPhotosTopRequest: UInt = 0
    /// Incremented by the bottom bar's jump button; the All photos grid consumes it by opening the jump list on its top month.
    var allPhotosJumpRequest: UInt = 0

    private subscript(path section: AppSection) -> [Route] {
        get { paths[section] ?? [] }
        set { paths[section] = newValue }
    }

    func path(_ section: AppSection) -> Binding<[Route]> {
        @Bindable var router = self
        return $router[dynamicMember: \.[path: section]]
    }

    /// Whether `section`'s own page is in front: no other section, pushed page, Viewer or search covers it.
    func showsRoot(of section: AppSection) -> Bool {
        self.section == section && paths[section, default: []].isEmpty && viewer == nil && !showSearch
    }

    /// Whether the By heart page is open in any section, with or without another page over it.
    var showsByHeart: Bool {
        paths.values.contains { $0.contains { if case .byHeart = $0 { true } else { false } } }
    }

    /// The selected sidebar root and any retained pushed pages share the same filter.
    var showsAtlas: Bool {
        section == .atlas || paths.values.contains { $0.contains(where: \.isAtlas) }
            || (showSearch && searchPath.contains(where: \.isAtlas))
    }

    func atlasIsOnTop(in section: AppSection, isSectionRoot: Bool, inSearchStack: Bool) -> Bool {
        if inSearchStack { return showSearch && searchPath.last?.isAtlas == true }
        guard !showSearch, self.section == section else { return false }
        let path = paths[section, default: []]
        return isSectionRoot ? section == .atlas && path.isEmpty : path.last?.isAtlas == true
    }

    func openSidebarTrip(_ id: UUID) {
        if case .lastTrip = paths[section]?.last { pop(in: section) }
        push(.lastTrip(tripID: id))
    }

    /// Capture time on the tile at the tap, even if a photo change falls during navigation.
    private(set) var daydreamTileMinute: Int?
    /// The picture on that tile, for the page to begin with. The page takes it when it appears.
    @ObservationIgnored var daydreamTilePicture: (assetID: String, picture: DaydreamPlayer.Picture)?

    func openDaydream(at minute: Int?, from tile: SpellTile? = nil) -> Bool {
        guard paths[.home]?.contains(.daydream) != true else { return false }
        daydreamTileMinute = minute
        open(.daydream, from: tile)
        return true
    }

    /// Opens All places on Home's stack, at `assetID` or at today's place. False when it is already there.
    func openWideWorld(at assetID: String? = nil, from leaving: WideWorldTileEnd.Leaving? = nil) -> Bool {
        let isOpen = paths[.home]?.contains { if case .wideWorldPlaces = $0 { true } else { false } } == true
        guard !isOpen else { return false }
        let route = Route.wideWorldPlaces(current: assetID)
        if let leaving, WideWorldTileEnd.leave(leaving, router: self) {
            swapPages(in: .home) { $0.append(route) }
        } else {
            push(route, in: .home)
        }
        return true
    }

    /// The Years ago today tile on Home, for the way back into it.
    @ObservationIgnored weak var yearsAgoTile: YearsAgoTodayTile?
    /// What that tile handed to the page it opened. The page takes it when it appears.
    @ObservationIgnored var yearsCorridorOpening: YearsCorridorOpening?
    /// Set while a photo travels between that tile and the corridor.
    @ObservationIgnored var yearsAgoFlight: YearsAgoFlight?
    /// The corridor leaves out its front photo while that one travels.
    var yearsAgoPhotoIsAway = false

    /// The Bento tiles whose photo can become the page they open, by spell.
    @ObservationIgnored let spellTiles = NSMapTable<NSString, SpellTile>.strongToWeakObjects()
    /// Set while a photo travels between one of those tiles and its page.
    @ObservationIgnored var tileFlight: TileFlight?
    /// The front card of Home's fan, whose photo becomes the Viewer.
    @ObservationIgnored weak var fanSpot: FanSpot?
    /// Set while that photo travels.
    @ObservationIgnored var fanFlight: FanFlight?
    /// It is on its way. The fan and the Viewer leave it out meanwhile.
    var fanPhotoAway = false
    /// Set while something drawn (the earth, a fan, a map) travels between one of those tiles and its page.
    @ObservationIgnored var tileSceneFlight: TileSceneFlight?
    /// The spell whose drawing travels. Its tile and its page leave it out meanwhile.
    var tileSceneAway: SpellID?
    /// What a tile showed when it opened its page, which shows it until it has loaded its own.
    @ObservationIgnored var palettePicture: SpellPalette?
    @ObservationIgnored var tripPicture: (tripID: UUID, scene: TripScene)?
    @ObservationIgnored var peoplePicture: (personID: String, photo: PersonAsset)?
    /// The photo that travels. The page leaves it out meanwhile.
    var tilePhotoAway: String?

    /// Set while a photo travels between the Wide world page and its little world on All places.
    @ObservationIgnored var wideWorldJourney: WideWorldJourney?

    /// Changes `section`'s pages at once, without a slide, under something that covers the screen.
    func swapPages(in section: AppSection, _ change: (inout [Route]) -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { change(&paths[section, default: []]) }
    }

    /// The opening for the Atlas page on Home's stack, including while another page is above it.
    private(set) var atlasTilePlace: GeoPoint?

    func openAtlas(at place: GeoPoint?, from tile: SpellTile? = nil) -> Bool {
        guard paths[.home]?.contains(.atlas) != true else { return false }
        atlasTilePlace = place
        open(.atlas, of: .passport, from: place == nil ? nil : tile) {
            place.flatMap { place in tile.flatMap { AtlasFlightScene(from: $0, opening: place) } }
        }
        return true
    }

    /// Close this opening and any pages above it, keeping the map and its filter on the stack.
    func closeAtlasPhotos(_ photos: AtlasPhotoRoute, in section: AppSection, inSearchStack: Bool = false) {
        let path = inSearchStack ? searchPath : paths[section, default: []]
        guard let index = path.firstIndex(of: .atlasPhotos(photos)) else { return }
        if inSearchStack {
            if searchViewer != nil { assetToRevealAfterViewer = nil }
            searchViewer = nil
            searchPath.removeSubrange(index...)
        } else {
            if self.section == section {
                if viewer != nil { assetToRevealAfterViewer = nil }
                viewer = nil
            }
            paths[section]?.removeSubrange(index...)
        }
    }

    func push(_ r: Route, in s: AppSection? = nil) {
        paths[s ?? section, default: []].append(r)
    }

    func go(_ s: AppSection) {
        // Home always opens its landing page. Other sections reset when selected again.
        if s == .home || section == s { paths[s] = [] }
        if s == .allPhotos && section == s { allPhotosTopRequest &+= 1 }
        section = s
    }

    /// Goes back one page in `section`'s stack (to its root when one page is pushed).
    func pop(in section: AppSection) {
        guard paths[section]?.isEmpty == false else { return }
        paths[section]?.removeLast()
    }

    /// Pushes All photos on the current section's stack, landing on `day` in Days (the Timeline orb).
    /// Swiping back returns to the page that opened it.
    func openAllPhotos(on day: Date, inSearchStack: Bool = false) {
        allPhotosDay = day
        if inSearchStack { searchPath.append(.allPhotos) } else { push(.allPhotos) }
    }

    /// Pushes All photos at the given local month, keeping the originating page underneath.
    func openAllPhotos(inMonth month: Date, inSearchStack: Bool = false) {
        allPhotosMonth = month
        if inSearchStack { searchPath.append(.allPhotos) } else { push(.allPhotos) }
    }

    /// Queues a jump so the grid can land and highlight after the Viewer has finished closing.
    func revealInAllPhotosAfterViewer(_ asset: Asset) {
        assetToRevealAfterViewer = asset
    }

    func viewerDidDismiss(inSearchStack: Bool = false) {
        guard let asset = assetToRevealAfterViewer else { return }
        assetToRevealAfterViewer = nil
        openAllPhotos(at: asset, inSearchStack: inSearchStack)
    }

    // MARK: From a photo to a spell or All photos, and back

    /// The photo that back leads to from the page in front, if that was opened from one.
    var photoReturn: PhotoReturn? { photoReturns.last }

    /// Whether back on the top page of `path` leads to the photo it was opened from.
    func leadsToPhoto(from path: [Route], in section: AppSection) -> Bool {
        photoReturn.map { $0.section == section && $0.isOnTop(of: path) } ?? false
    }

    /// Closes the photo page, and search under it, and has `pages` on top of the section's pages at once: a spell's, or
    /// More like this. This belongs behind a picture of the photo page (`SpellPassage`).
    func openPages(_ pages: [Route], from photo: ViewerRequest, button: CGPoint = .zero, picture: UIView? = nil) {
        leave(photo, for: paths[section, default: []] + pages, button: button, picture: picture)
    }

    /// The same for All photos, which shows `asset`. `flight` holds up the picture of the photo page if the photo flies
    /// into its tile.
    func openAllPhotos(
        at asset: Asset, from photo: ViewerRequest, flying flight: PhotoFlight? = nil, button: CGPoint = .zero,
        picture: UIView? = nil
    ) {
        photoFlight?.giveUp()
        photoFlight = flight
        // Under search, All photos may be in front already.
        let path = paths[section, default: []]
        leave(photo, for: path.last == .allPhotos ? path : path + [.allPhotos], button: button, picture: picture)
        allPhotosAsset = AllPhotosAssetTarget(asset)
    }

    private func leave(_ photo: ViewerRequest, for path: [Route], button: CGPoint, picture: UIView?) {
        var back = PhotoReturn(
            photo: photo, section: section, underneath: paths[section, default: []], path: path, button: button,
            picture: picture)
        if showSearch { back.search = .init(path: searchPath, page: searchPage) }
        // One picture is enough: the ways back before this one do without.
        var returns = photoReturns
        for index in returns.indices { returns[index].picture = nil }
        assetToRevealAfterViewer = nil
        withoutAnimation {
            viewer = nil
            searchViewer = nil
            showSearch = false
            paths[section] = path
        }
        photoReturns = returns + [back]
    }

    /// Opens the photo page again as it was left, and takes the pages opened from it away under it. Deleted photos are left out;
    /// without any left, the page underneath is in front.
    func returnToPhoto(without removed: Set<String>) {
        guard let back = photoReturns.last else { return }
        let earlier = Array(photoReturns.dropLast())
        let photo = back.photo.without(removed)
        if let photo { photo.model?.resume(photos: photo.photos, index: photo.index) }
        withoutAnimation {
            if let search = back.search {
                searchPath = search.path
                searchPage = search.page
                showSearch = true
                photoOverSearch = photo
            } else {
                viewer = photo
            }
            paths[back.section] = back.underneath
        }
        photoReturns = earlier
    }

    /// Search is there again: now the photo page over it. Opened together with search it would slide in.
    func openPhotoOverSearch() {
        guard let photo = photoOverSearch else { return }
        photoOverSearch = nil
        withoutAnimation { searchViewer = photo }
    }

    /// Neither the photo page nor the one that is about to open over search is there.
    var isPhotoPageClosed: Bool { viewer == nil && searchViewer == nil && photoOverSearch == nil }

    /// The picture may not last in the background, and it is large.
    func dropPhotoPicture() {
        guard !photoReturns.isEmpty else { return }
        photoReturns[photoReturns.count - 1].picture = nil
    }

    private func forgetPhotoIfLeft() {
        guard let back = photoReturns.last else { return }
        if !back.holds(section: section, path: paths[section, default: []], showsSearch: showSearch) {
            photoReturns = []
        }
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    /// Reveals an asset in the current stack, reusing All photos when it is already on top.
    func openAllPhotos(at asset: Asset, inSearchStack: Bool = false) {
        let currentPath = inSearchStack ? searchPath : paths[section] ?? []
        let isAllPhotosRoot = !inSearchStack && section == .allPhotos && currentPath.isEmpty
        if !isAllPhotosRoot && currentPath.last != .allPhotos {
            if inSearchStack { searchPath.append(.allPhotos) } else { push(.allPhotos) }
        }
        allPhotosAsset = AllPhotosAssetTarget(asset)
    }

    /// Same, but the photo flies from the page into its tile instead of the page sliding in.
    func openAllPhotos(at asset: Asset, flying flight: PhotoFlight) {
        photoFlight?.giveUp()
        photoFlight = flight
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { openAllPhotos(at: asset) }
    }

    /// Nil when nothing is flying there, or it took too long and already faded out.
    func takePhotoFlight(for assetID: String) -> PhotoFlight? {
        guard let flight = photoFlight, flight.assetID == assetID else { return nil }
        photoFlight = nil
        return flight.isOver ? nil : flight
    }

    func openViewer(
        _ assets: [Asset], at index: Int, followsTimeline: Bool = false,
        soundStart: TimeInterval? = nil, onSoundEnd: (() -> Void)? = nil,
        zoomID: String? = nil, fromFan: Bool = false, onPhoto: ((Asset) -> Void)? = nil
    ) {
        guard assets.indices.contains(index) else { return }
        present(
            ViewerRequest(
                photos: ViewerPhotos(assets), index: index, followsTimeline: followsTimeline,
                soundStart: soundStart, onSoundEnd: onSoundEnd, zoomID: zoomID, onPhoto: onPhoto), fromFan: fromFan)
    }

    /// Opens a photo among all photos loaded so far, without gathering them in one array first.
    /// It can grow out of the place `zoomID` and tell `onPhoto` where you go from there.
    func openViewer(
        _ asset: Asset, in timeline: TimelineStore, zoomID: String? = nil, fromFan: Bool = false,
        onPhoto: ((Asset) -> Void)? = nil
    ) {
        let photos = ViewerPhotos(months: timeline.shownMonths)
        guard let index = photos.index(of: asset) else {
            return openViewer([asset], at: 0, zoomID: zoomID, fromFan: fromFan, onPhoto: onPhoto)
        }
        present(
            ViewerRequest(photos: photos, index: index, followsTimeline: true, zoomID: zoomID, onPhoto: onPhoto),
            fromFan: fromFan)
    }

    private func present(_ request: ViewerRequest, fromFan: Bool = false) {
        var request = request
        let path = showSearch ? searchPath : paths[section] ?? []
        let root = showSearch ? AppSection.search : section
        request.underneath = .top(path: path, root: root)
        request.isOverAllPhotos = path.isEmpty ? root == .allPhotos : path.last == .allPhotos
        request.spell = path.isEmpty ? root.spell : path.last?.spell
        if case .similar(let page) = path.last { request.similar = page }
        if fromFan, !showSearch, path.isEmpty {
            var flying = request
            flying.flies = true
            if FanFlight.open(flying, router: self) { return }
        }
        if showSearch { searchViewer = request } else { viewer = request }
    }

    func openViewer(_ asset: Asset, in assets: [Asset], followsTimeline: Bool = false) {
        let i = assets.firstIndex { $0.id == asset.id }
        if let i { openViewer(assets, at: i, followsTimeline: followsTimeline) } else { openViewer([asset], at: 0) }
    }

    /// The same, growing out of the place `zoomID` and telling `onPhoto` where you go from there.
    func openViewer(_ asset: Asset, in assets: [Asset], zoomID: String, onPhoto: @escaping (Asset) -> Void) {
        guard let index = assets.firstIndex(where: { $0.id == asset.id }) else { return }
        openViewer(assets, at: index, zoomID: zoomID, onPhoto: onPhoto)
    }

    /// Long-press a face anywhere → People over time for that person.
    /// Opens a person's People page on top of the current page, so there is no section bar. A People page
    /// already on top switches to them instead of stacking another.
    func openPeople(_ personId: String) {
        viewer = nil
        searchViewer = nil
        showSearch = false
        let path = paths[section] ?? []
        if case .people = path.last {
            peopleFocus = personId
        } else if path.isEmpty && section == .people {
            peopleFocus = personId
        } else {
            push(.people(personId))
        }
    }

    /// iPad sidebar: the People section itself, on this person.
    func showPeopleSection(_ personId: String) {
        viewer = nil
        searchViewer = nil
        showSearch = false
        peopleFocus = personId
        section = .people
        paths[.people] = []
    }

    func openSearch(_ seed: String? = nil) {
        if !showSearch {
            searchPath = []
            searchPage = nil
        }
        searchSeed = seed
        showSearch = true
    }
}

/// Matched-geometry namespace for grid → viewer zoom transitions.
private struct ZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var zoomNamespace: Namespace.ID? {
        get { self[ZoomNamespaceKey.self] }
        set { self[ZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder func zoomSource(_ id: String, _ ns: Namespace.ID?) -> some View {
        if let ns { matchedTransitionSource(id: id, in: ns) } else { self }
    }
}
