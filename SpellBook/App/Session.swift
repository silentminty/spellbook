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
    private(set) var cameraPhotos: CameraPhotoStore?
    /// Photos on this phone that the server doesn't have yet.
    let phonePhotos: PhonePhotoStore
    @ObservationIgnored private let isMetered: @MainActor @Sendable () -> Bool
    @ObservationIgnored private var cameraConnection: Task<Void, Never>?
    let daydream: DaydreamStore
    let spin: SpinStore
    let byHeart: ByHeartStore
    let atlas: AtlasStore
    let wideWorld: WideWorldStore
    let echoes: EchoesStore
    let photoSpells: PhotoSpellStore
    let palettes: MonthPaletteStore
    let search: SearchStore

    let trips: TripStore
    private(set) var savedDayPhotos: [UUID: [Asset]] = [:]
    @ObservationIgnored private var resolvingDays: Task<Void, Never>?
    @ObservationIgnored private var previousAccountRevision: Int?
    let placeStates: PlaceStates
    @ObservationIgnored weak var sync: SyncStore?
    @ObservationIgnored var onTripAccountChange: (() -> Void)?

    var user: UserDTO? {
        didSet {
            guard let id = user?.id else { return }
            let previousID = trips.userID
            trips.load(userID: id)
            if id != previousID {
                savedDayPhotos = [:]
                if previousID != nil { previousAccountRevision = library.revision }
                configureCameraPhotos(for: id)
                if library.state == .ready {
                    updateDaydreamLibrary()
                    updateWideWorldLibrary()
                }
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

    /// What the spells are made from: the library's photos and the edits laid over them.
    private struct SpellPhotos: Equatable {
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
    }

    private var spellPhotos: SpellPhotos {
        SpellPhotos(revision: library.revision, removed: actions.removedIDs, favorites: actions.favoriteOverrides)
    }

    @ObservationIgnored private var tripLibrary: (photos: SpellPhotos, task: Task<TripSuggestions.Library, Never>)?
    /// What the stores were given last, and whether Daydream was told that it is everything.
    @ObservationIgnored private var handedOver: SpellPhotos?
    @ObservationIgnored private var daydreamHasEverything = false
    @ObservationIgnored private var handedToWideWorld: (photos: SpellPhotos, isComplete: Bool)?

    /// The library sorted out for the Trips pages, shared so that opening a trip from all trips doesn't sort it again.
    func libraryForTrips() async -> TripSuggestions.Library {
        let photos = spellPhotos
        if let tripLibrary, tripLibrary.photos == photos { return await tripLibrary.task.value }
        let assets = library.assets
        let task = Task.detached {
            await TripSuggestions.prepare(
                LibraryOrder.applying(removed: photos.removed, favorites: photos.favorites, to: assets))
        }
        tripLibrary = (photos, task)
        return await task.value
    }

    func releaseTripLibrary() { tripLibrary = nil }

    /// For a page that needs it only for a moment: it is kept only when a Trips page already did.
    func libraryForTripsOnce() async -> TripSuggestions.Library {
        let wasKept = tripLibrary != nil
        let library = await libraryForTrips()
        if !wasKept { releaseTripLibrary() }
        return library
    }

    func remember(_ assets: [Asset]) { for a in assets { assetCache[a.id] = a } }
    func lookup(_ id: String) -> Asset? { assetCache[id] ?? timeline.asset(id) }

    /// The photos that come with the app are open, not a server.
    var isSample: Bool { client.samples != nil }
    var serverName: String { isSample ? SampleLibrary.title : serverURL.host() ?? serverURL.absoluteString }

    init(
        stored: StoredSession, ambient: Ambient, echoesAccess: @escaping () -> EchoesRules.Access = { .waitingForWiFi },
        isMetered: @escaping @MainActor @Sendable () -> Bool = { true }
    ) {
        serverURL = stored.serverURL
        self.isMetered = isMetered
        client = ImmichClient(server: stored.serverURL, apiKey: stored.apiKey)
        trips = TripStore(server: stored.serverURL)
        placeStates = PlaceStates(client: client)
        pipeline = ImagePipeline(client: client)
        spin = SpinStore(server: stored.serverURL, pipeline: pipeline)
        byHeart = ByHeartStore(server: stored.serverURL, pipeline: pipeline)
        atlas = AtlasStore(server: stored.serverURL)
        wideWorld = WideWorldStore(server: stored.serverURL)
        echoes = EchoesStore(server: stored.serverURL, tileDefaults: .standard, access: echoesAccess) {
            [client] videoID, access in
            try await EchoesListener.listen(
                videoID: videoID,
                download: { id in
                    try await client.download(
                        "/assets/\(id)/video/playback", allowsMeteredAccess: access == .cellularAllowed,
                        allowsConstrainedAccess: false, fileName: EchoesListener.temporaryName("mp4")
                    ).url
                })
        }
        self.ambient = ambient
        timeline = TimelineStore(client: client)
        trash = TimelineStore(client: client, trashed: true)
        actions = AssetActions(client: client, timeline: timeline, trash: trash)
        phonePhotos = PhonePhotoStore(timeline: timeline, allowsDownload: { !isMetered() }) { [client, trips] in
            guard let user = await trips.userID else { throw ImmichError.unauthorized }
            return try await client.assetIDs(withChecksums: $0, ownedBy: user)
        }
        actions.phonePhotos = phonePhotos
        // Someone's own photos don't belong between the sample photos, and nobody is asked for access to them.
        if client.samples != nil { phonePhotos.stop() }
        people = PeopleStore(client: client)
        daydream = DaydreamStore(
            loadPeople: { [people] id in
                try await people.knownTimelineAssets(for: id, maxAge: 86_400)
            },
            check: { [pipeline] photo in
                let thumbnail: UIImage
                do {
                    thumbnail = try await pipeline.image(photo.id, .thumbnail, maxPixel: 256)
                } catch ImmichError.http(404, _) {
                    return true  // No picture to show: skip the photo like paper.
                }
                // As in Spin, a photo that can't be classified counts as a photo.
                return (try? await SpinPhotoClassifier.classify(thumbnail))?.isPaper ?? false
            })
        yearsAgoTodayPeople = YearsAgoTodayPeopleStore(client: client)
        library = LibraryIndex(timeline: timeline, client: client)
        photoSpells = PhotoSpellStore(
            library: library, actions: actions, trips: trips, placeStates: placeStates,
            byHeart: byHeart, atlas: atlas, wideWorld: wideWorld)
        palettes = MonthPaletteStore(cache: timeline.paletteCache)
        search = SearchStore(client: client) { [pipeline] look, photo in
            let thumbnail: UIImage
            do {
                thumbnail = try await pipeline.image(photo.id, .thumbnail, maxPixel: 256)
            } catch ImmichError.http(404, _) {
                return false
            }
            return try await SearchLooks.shows(look, in: thumbnail)
        }
        if let id = trips.userID {
            configureCameraPhotos(for: id)
            library.loadHomeOverride(userID: id)
        }
        photoSpells.libraryForTrips = { [weak self] in await self?.libraryForTripsOnce() }
        observeSpinLibrary()
        observeAtlasHome()
        observeEchoesLibrary()
        observeWideWorldLibrary()
        observeSavedDays()
    }

    @ObservationIgnored private var ended = false

    private func configureCameraPhotos(for id: String) {
        if let cameraPhotos { Task { await cameraPhotos.stop() } }
        let account = TripStore.accountFileName(server: serverURL.absoluteString, userID: id)
        let file = URL.applicationSupportDirectory.appending(path: "CameraPhotos").appending(path: account)
        let store = CameraPhotoStore(file: file, isMetered: isMetered()) { [client] in
            try await client.metadataSearch($0)
        }
        cameraPhotos = store
        phonePhotos.configure(folder: URL.applicationSupportDirectory.appending(path: "PhonePhotos"), name: account)
        cameraConnection?.cancel()
        cameraConnection = Task { [isMetered] in
            for await metered in Observations({ isMetered() }) { await store.setMetered(metered) }
        }
        daydream.configure(account: account, camera: store)
        wideWorld.configure(
            camera: store, thumbnail: { [pipeline] in try? await pipeline.image($0, .thumbnail).cgImage },
            states: placeStates, landmark: LandmarkLookup.landmark)
    }

    private func updateDaydreamLibrary() {
        daydreamHasEverything = library.hasFreshCompleteTimeline
        daydream.updateLibrary(
            library.assets, removed: actions.removedIDs, favorites: actions.favoriteOverrides,
            complete: daydreamHasEverything)
    }

    private func updateWideWorldLibrary() {
        let isComplete = library.hasFreshCompleteTimeline
        handedToWideWorld = (spellPhotos, isComplete)
        wideWorld.updateLibrary(
            library.assets, removed: actions.removedIDs, favorites: actions.favoriteOverrides,
            complete: isComplete)
    }

    /// Unlike the stores below, this one also needs to hear when the timeline stops or starts being complete.
    private func observeWideWorldLibrary() {
        guard !ended else { return }
        let (isReady, isComplete, photos) = withObservationTracking {
            (library.state == .ready, library.hasFreshCompleteTimeline, spellPhotos)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeWideWorldLibrary() }
        }
        guard isReady, handedToWideWorld?.photos != photos || handedToWideWorld?.isComplete != isComplete else {
            return
        }
        updateWideWorldLibrary()
    }

    private func observeSpinLibrary() {
        guard !ended else { return }
        let (isReady, isComplete, photos) = withObservationTracking {
            (library.state == .ready, library.hasFreshCompleteTimeline, spellPhotos)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeSpinLibrary() }
        }
        guard isReady else { return }
        if photos != handedOver {
            handedOver = photos
            updateDaydreamLibrary()
            spin.updateLibrary(library.assets, removed: photos.removed, favorites: photos.favorites)
            byHeart.updateLibrary(library.assets, removed: photos.removed, favorites: photos.favorites)
            atlas.updateLibrary(library.geotagged, removed: photos.removed, favorites: photos.favorites)
        } else if isComplete, !daydreamHasEverything {
            // Daydream makes a day only from a complete library, which can also come true without other photos.
            updateDaydreamLibrary()
        }
    }

    /// Atlas follows the home picked in Settings at once. Until the library is ready it keeps the one it remembers.
    private func observeAtlasHome() {
        guard !ended else { return }
        let (picked, home, isReady) = withObservationTracking {
            (library.homeOverride, library.home, library.state == .ready)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeAtlasHome() }
        }
        if picked != nil || isReady { atlas.home = home }
    }

    private func observeEchoesLibrary() {
        guard !ended else { return }
        let snapshot = withObservationTracking {
            (
                revision: library.revision, complete: library.hasFreshCompleteTimeline, removed: actions.removedIDs,
                pending: actions.pendingRemovalIDs, favorites: actions.favoriteOverrides
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeEchoesLibrary() }
        }
        echoes.updateLibrary(
            library.assets, removed: snapshot.removed, pendingRemovals: snapshot.pending,
            favorites: snapshot.favorites, complete: snapshot.complete)
    }

    /// When the server listed the library, once all of that list is here. The library alone isn't enough:
    /// it keeps its state while a month that changed on the server is still loading.
    private var completeListDate: Date? {
        library.hasFreshCompleteTimeline && timeline.hasCompleteSnapshot ? timeline.listedAt : nil
    }

    /// Undo puts a photo back in its saved days, so wait until it can't be tapped anymore.
    private var hasUnsettledRemoval: Bool { !actions.pendingRemovalIDs.isEmpty || actions.canUndo }

    /// Resolve all saved strips in one pass. Recheck freshness after suspension:
    /// even a complete snapshot can become stale while a new bucket is loading.
    private func observeSavedDays() {
        guard !ended else { return }
        resolvingDays?.cancel()
        let (days, revision, listedAt, removed, unsettled, favorites) = withObservationTracking {
            (
                trips.days, library.revision, completeListDate, actions.removedIDs,
                hasUnsettledRemoval, actions.favoriteOverrides
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeSavedDays() }
        }
        guard !days.isEmpty else {
            savedDayPhotos = [:]
            return
        }
        // Never compare a newly selected account to the previous account's snapshot.
        guard previousAccountRevision != revision else { return }
        previousAccountRevision = nil
        let account = trips.userID
        let assets = library.assets
        // An empty answer is more likely a server being restored than every photo deleted.
        let completeAsOf = !unsettled && !assets.isEmpty ? listedAt : nil
        resolvingDays = Task { [weak self] in
            let result = await SavedDay.resolve(
                days, library: assets, completeAsOf: completeAsOf,
                removed: unsettled ? [] : removed, favorites: favorites)
            guard !Task.isCancelled, let self, !ended, trips.userID == account, trips.days == days,
                library.revision == revision, actions.removedIDs == removed
            else { return }
            savedDayPhotos = result.photos
            guard completeListDate == listedAt, hasUnsettledRemoval == unsettled else { return }
            do {
                try trips.replaceDays(result.days)
            } catch {
                actions.show(Toast(message: "Couldn’t update saved days.", isError: true))
            }
        }
    }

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
        async let photos = refreshPhotos(reloadNewest: true, retries: true)
        await people.refreshIfStale()
        _ = await photos
    }

    /// Checks the server for new photos, and this phone for photos that aren't there yet.
    @discardableResult func refreshPhotos(reloadNewest: Bool = false, retries: Bool = false) async -> Bool {
        let uploaded = await phonePhotos.recheck()
        // The rest of the phone takes longer, and may wait for an answer about access to Apple Photos.
        defer { phonePhotos.startScan() }
        let isFresh =
            retries
            ? await timeline.refresh(reloadNewest: reloadNewest || !uploaded.isEmpty)
            : await timeline.refreshOnce(reloadNewest: reloadNewest || !uploaded.isEmpty)
        if isFresh { phonePhotos.replaced(uploaded) }
        return isFresh
    }

    /// Edits are written in the background: keeps the app awake until they are on disk and in the library.
    func finishSaving() {
        let app = UIApplication.shared
        var awake = UIBackgroundTaskIdentifier.invalid
        func done() {
            guard awake != .invalid else { return }
            app.endBackgroundTask(awake)
            awake = .invalid
        }
        awake = app.beginBackgroundTask(withName: "Saving", expirationHandler: done)
        Task {
            await timeline.finishSaving()
            await people.finishSaving()
            await library.takeInEdits()
            done()
        }
    }

    func tearDown() {
        ended = true
        phonePhotos.stop()
        resolvingDays?.cancel()
        sync = nil
        onTripAccountChange = nil
        daydream.stop()
        cameraConnection?.cancel()
        if let cameraPhotos { Task { await cameraPhotos.stop() } }
        spin.stop()
        byHeart.stop()
        atlas.stop()
        wideWorld.stop()
        echoes.stop()
        search.looks.stop()
        library.cancel()
        timeline.stopRefreshing()
    }
}
