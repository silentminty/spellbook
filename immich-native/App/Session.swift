import SwiftUI

/// Everything tied to one signed-in server: the client, image pipeline and stores.
@Observable final class Session {
    let serverURL: URL
    let client: ImmichClient
    let pipeline: ImagePipeline
    let ambient: Ambient

    let timeline: TimelineStore
    let trash: TimelineStore
    let actions: AssetActions
    let people: PeopleStore
    let yearsAgoTodayPeople: YearsAgoTodayPeopleStore
    let library: LibraryIndex
    let palettes: MonthPaletteStore
    let search: SearchStore

    let trips: TripStore
    let placeStates: PlaceStates
    @ObservationIgnored weak var sync: SyncStore?
    @ObservationIgnored var onTripAccountChange: (() -> Void)?

    var user: UserDTO? {
        didSet {
            guard let id = user?.id else { return }
            let previousID = trips.userID
            trips.load(userID: id)
            if id != previousID {
                library.loadHomeOverride(userID: id)
                onTripAccountChange?()
            }
        }
    }
    var version: ServerVersionDTO?
    var features = ServerFeaturesDTO.all
    var lastError: String?
    /// Assets seen outside the timeline (people, search, cities) for quick lookup.
    @ObservationIgnored var assetCache: [String: Asset] = [:]

    /// Play your library keys keep their positions for the session.
    @ObservationIgnored var playKeyIDs: [String] = []
    @ObservationIgnored lazy var places = PlacesModel(session: self)

    func remember(_ assets: [Asset]) { for a in assets { assetCache[a.id] = a } }
    func lookup(_ id: String) -> Asset? { assetCache[id] ?? timeline.asset(id) }

    var serverName: String { serverURL.host() ?? serverURL.absoluteString }

    init(stored: StoredSession, ambient: Ambient) {
        serverURL = stored.serverURL
        client = ImmichClient(server: stored.serverURL, apiKey: stored.apiKey)
        trips = TripStore(server: stored.serverURL)
        placeStates = PlaceStates(client: client)
        pipeline = ImagePipeline(client: client)
        self.ambient = ambient
        timeline = TimelineStore(client: client)
        trash = TimelineStore(client: client, trashed: true)
        actions = AssetActions(client: client, timeline: timeline, trash: trash)
        people = PeopleStore(client: client)
        yearsAgoTodayPeople = YearsAgoTodayPeopleStore(client: client)
        library = LibraryIndex(timeline: timeline, client: client)
        palettes = MonthPaletteStore(cache: timeline.paletteCache)
        search = SearchStore(client: client)
        if let id = trips.userID { library.loadHomeOverride(userID: id) }
    }

    @ObservationIgnored private var ended = false

    func refreshServerInfo() async {
        async let me = try? client.me()
        async let v = try? client.version()
        async let f = try? client.features()
        let (u, ver, feat) = await (me, v, f)
        guard !ended else { return }
        if let u { user = u }
        if let ver { version = ver }
        if let feat { features = feat }
        Task(priority: .background) { await pipeline.trimDisk() }
    }

    /// Launch and foreground refresh: timeline (always reloading the newest month) and people.
    func refreshOnForeground() async {
        async let photos = timeline.refresh(reloadNewest: true)
        await people.refreshIfStale()
        _ = await photos
    }

    func tearDown() {
        ended = true
        sync = nil
        onTripAccountChange = nil
        library.cancel()
        timeline.stopRefreshing()
    }
}
