import CoreGraphics
import Foundation
import Testing
@testable import SpellBook

@MainActor
struct SyncStoreTests {
    private static let local = URL(string: "http://immich.local")!
    private static let publicURL = URL(string: "https://photos.example.com")!

    private final class Cloud: SyncCloud {
        var values: [String: Data] = [:]
        var writes: [String] = []
        var reads = 0
        var synchronizations = 0
        var observers: [UUID: @MainActor (SyncCloudChange) -> Void] = [:]

        func data(forKey key: String) -> Data? {
            reads += 1
            return values[key]
        }

        func set(_ data: Data, forKey key: String) {
            writes.append(key)
            values[key] = data
        }

        func synchronize() { synchronizations += 1 }

        func observe(_ receive: @escaping @MainActor (SyncCloudChange) -> Void) -> @MainActor () -> Void {
            let id = UUID()
            observers[id] = receive
            return { [weak self] in self?.observers[id] = nil }
        }

        func notify(_ change: SyncCloudChange = .external) {
            for observer in Array(observers.values) { observer(change) }
        }
    }

    private final class Local {
        var home: GeoPoint?
        var shared = SharedSyncValues()
        var fails = false
        var afterApplyingAccount: (() throws -> Void)?
        var accountApplies = 0
        var sharedApplies = 0
        var now: Int64 = 100
    }

    private final class Device {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = UUID().uuidString
        let defaults: UserDefaults
        let local = Local()
        let sync: SyncStore
        private(set) var trips: TripStore!

        var ledgers: URL { root.appending(path: "Sync") }
        var tripFiles: URL { root.appending(path: "Trips") }

        init(_ cloud: Cloud, firstStamp: Int64 = 1) throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            sync = SyncStore(
                cloud: cloud, directory: root.appending(path: "Sync"), defaults: defaults,
                firstPassStamp: firstStamp, now: { [local] in local.now })
        }

        func open(server: URL = SyncStoreTests.local, user: String = "alice") {
            trips = TripStore(server: server, directory: tripFiles, defaults: defaults)
            trips.load(userID: user)
        }

        func start(server: URL = SyncStoreTests.local, user: String = "alice") {
            let trips = trips!
            sync.start(
                server: server, userID: user, loadedExistingTrips: trips.loadedExistingFile,
                stores: .init(
                    readAccount: { [local] in
                        AccountSyncValues(
                            trips: trips.trips, days: trips.days, hiddenSuggestions: trips.hiddenSuggestions,
                            home: local.home)
                    },
                    applyAccount: { [local] values in
                        if local.fails { throw CocoaError(.fileWriteUnknown) }
                        try trips.replace(
                            trips: values.trips, hiddenSuggestions: values.hiddenSuggestions, days: values.days)
                        local.home = values.home
                        local.accountApplies += 1
                        try local.afterApplyingAccount?()
                    },
                    readShared: { [local] in local.shared },
                    applyShared: { [local] values in
                        local.shared = values
                        local.sharedApplies += 1
                    }))
        }

        func connect(server: URL = SyncStoreTests.local, user: String = "alice") {
            open(server: server, user: user)
            start(server: server, user: user)
        }

        func cleanUp() {
            sync.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        func pass() { sync.becameActive() }
    }

    private func trip(_ name: String, day: Int = 1) -> SavedTrip {
        SavedTrip(name: name, startDay: 20240100 + day, endDay: 20240100 + day)
    }

    @Test func bookmarkPersistsPerAccountUntilRemoved() throws {
        let device = try Device(Cloud())
        defer { device.cleanUp() }
        device.open()
        let day = SavedDay(people: ["p"], only: true, photoIDs: ["early", "late"])
        let pick = PersonTimeline.Together(ids: ["p"], only: true)
        try device.trips.saveDay(day)
        device.open()
        #expect(device.trips.bookmarked(day.photoIDs, pick: pick) == day)
        #expect(device.trips.bookmarked(["early"], pick: pick) == nil)
        #expect(device.trips.bookmarked(day.photoIDs, pick: .init()) == nil)
        device.trips.load(userID: "second")
        #expect(device.trips.days.isEmpty)
        device.open()
        #expect(device.trips.days == [day])
        try device.trips.removeDay(day.id)
        device.open()
        #expect(device.trips.days.isEmpty)
    }

    @Test func failedWritePreservesTheEntireAccount() throws {
        let device = try Device(Cloud())
        defer { device.cleanUp() }
        device.open()
        let day = SavedDay(photoIDs: ["one"])
        try device.trips.saveDay(day)
        let files = FileManager.default
        try files.moveItem(at: device.tripFiles, to: device.root.appending(path: "backup"))
        try Data().write(to: device.tripFiles)
        #expect(throws: (any Error).self) {
            try device.trips.replace(trips: [trip("Coast")], hiddenSuggestions: ["hidden"], days: [])
        }
        #expect(device.trips.days == [day])
        #expect(device.trips.trips.isEmpty)
        #expect(device.trips.hiddenSuggestions.isEmpty)
    }

    @Test func savedDaysTravelWithTripsAndDeletionBeatsAnOlderEdit() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        let coast = trip("Coast")
        try phone.trips.add(coast)
        phone.pass()
        let key = "sync.account.alice"
        let old = try #require(cloud.values[key])
        #expect(try SyncDocuments.decode(AccountDocument.self, from: old).version == 1)
        pad.connect()
        var day = SavedDay(people: ["p"], only: true, photoIDs: ["early", "late"])
        try phone.trips.saveDay(day)
        phone.pass()
        pad.pass()
        #expect(pad.trips.days == [day])
        #expect(pad.trips.trips == [coast])
        let bytes = try #require(cloud.values[key])
        #expect(try SyncDocuments.decode(AccountDocument.self, from: bytes).version == 2)
        pad.local.now = 200
        day.name = "Morning"
        day.photoIDs = ["early"]
        day.changedAt = Date()
        try pad.trips.updateDay(day)
        pad.pass()
        let edit = try #require(cloud.values[key])
        phone.local.now = 300
        try phone.trips.removeDay(day.id)
        phone.pass()
        cloud.values[key] = edit
        phone.pass()
        pad.pass()
        #expect(phone.trips.days.isEmpty && pad.trips.days.isEmpty)
        let final = try SyncDocuments.decode(AccountDocument.self, from: #require(cloud.values[key]))
        #expect(final.version == 2)
        #expect(final.days[day.id.uuidString] == Stamped(stamp: 300, value: nil))
        #expect(final.localValues.trips == [coast])
    }

    @Test func lateNotificationsFromStoppedAccountAreIgnored() throws {
        let cloud = Cloud()
        let device = try Device(cloud)
        defer { device.cleanUp() }
        device.connect()
        let late = try #require(cloud.observers.values.first)

        try device.trips.add(trip("Local draft"))
        device.sync.changed()
        device.sync.stop()
        let reads = cloud.reads
        let writes = cloud.writes
        late(.external)
        late(.quotaViolation)
        #expect(cloud.reads == reads)
        #expect(cloud.writes == writes)
        #expect(device.sync.problem == nil)

        device.connect(user: "bob")
        let newReads = cloud.reads
        let newWrites = cloud.writes
        late(.external)
        late(.quotaViolation)
        #expect(cloud.reads == newReads)
        #expect(cloud.writes == newWrites)
        #expect(device.sync.problem == nil)
        #expect(device.trips.trips.isEmpty)
    }

    @Test func legacyHomeMigratesToTheLoadedAccount() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = ImmichClient(server: Self.local, apiKey: "test")
        let legacyKey = "home.override." + Self.local.absoluteString
        let original = GeoPoint(lat: 10, lon: 20)
        defaults.set(try JSONEncoder().encode(original), forKey: legacyKey)
        let library = LibraryIndex(timeline: TimelineStore(client: client), client: client, defaults: defaults)

        library.loadHomeOverride(userID: "alice")
        #expect(library.homeOverride == original)
        #expect(defaults.object(forKey: legacyKey) == nil)
        library.loadHomeOverride(userID: "bob")
        #expect(library.homeOverride == nil)
        let other = GeoPoint(lat: 30, lon: 40)
        library.homeOverride = other
        library.loadHomeOverride(userID: "alice")
        #expect(library.homeOverride == original)
        library.loadHomeOverride(userID: "bob")
        #expect(library.homeOverride == other)
    }

    @Test func receivedArrangementRefreshesHomeAndKeepsRawPreferences() throws {
        let cloud = Cloud()
        let device = try Device(cloud)
        defer { device.cleanUp() }
        let defaults = device.defaults
        let prefs = SyncPreferences(defaults: defaults, domain: device.suite)
        let spells = SpellPreferences(store: defaults)
        let future = "futureSpell"
        defaults.register(defaults: [SpellPreferences.layoutKey: "registered"])
        #expect(prefs.read() == SharedSyncValues())

        device.open()
        let tripStore = device.trips!
        device.sync.start(
            server: Self.local, userID: "alice", loadedExistingTrips: tripStore.loadedExistingFile,
            stores: .init(
                readAccount: { AccountSyncValues() }, applyAccount: { _ in },
                readShared: prefs.read, applyShared: prefs.apply))
        let remote = SharedDocument(
            spellOrder: Stamped(stamp: 10, value: [future, SpellID.silver.rawValue]),
            hiddenSpells: Stamped(stamp: 10, value: [future, SpellID.spin.rawValue]),
            layout: Stamped(stamp: 10, value: "sky"),
            playNames: ["asset": Stamped(stamp: 10, value: "First take")])
        cloud.values["sync.shared"] = try SyncDocuments.encode(remote)
        cloud.notify()

        #expect(prefs.spellRevision == 1)
        #expect(spells.arrangement.order.first == .silver)
        #expect(spells.arrangement.hidden == [.spin])
        // A layout this version no longer has shows the Bento; the saved value and the rest stay.
        #expect(spells.arrangement.layout == .bento)
        #expect(prefs.read() == remote.localValues)
        cloud.notify()
        #expect(prefs.spellRevision == 1)

        spells.setOrder([.spin, .silver])
        spells.setHidden(.spin, false)
        #expect(prefs.read().spellOrder == [future, SpellID.spin.rawValue, SpellID.silver.rawValue])
        #expect(prefs.read().hiddenSpells == [future])

        var cleared = remote
        cleared.spellOrder = Stamped(stamp: 1_000, value: nil)
        cleared.hiddenSpells = Stamped(stamp: 1_000, value: nil)
        cleared.layout = Stamped(stamp: 1_000, value: nil)
        cleared.playNames["asset"] = Stamped(stamp: 1_000, value: nil)
        cloud.values["sync.shared"] = try SyncDocuments.encode(cleared)
        cloud.notify()
        #expect(prefs.spellRevision == 2)
        #expect(prefs.read() == SharedSyncValues())
        #expect(spells.arrangement.order == SpellID.activeOrder)
        #expect(spells.arrangement.hidden.isEmpty)
        #expect(spells.arrangement.layout == .bento)
    }

    @Test func phoneLayoutSyncsIndependentlyOfThePadsLocalChoice() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud, firstStamp: 0)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()

        let prefs = SyncPreferences(defaults: pad.defaults, domain: pad.suite)
        let spells = SpellPreferences(store: pad.defaults, isPad: true)
        spells.setLayoutStyle(.bento)
        #expect(prefs.read().layout == nil)
        phone.local.shared = SharedSyncValues(layout: SpellLayoutStyle.table.rawValue)
        phone.pass()
        cloud.notify()
        prefs.apply(pad.local.shared)
        #expect(spells.arrangement.layout == .bento)
        #expect(prefs.read().layout == "table")
        spells.setLayoutStyle(.table)
        prefs.apply(SharedSyncValues(layout: "bento"))
        #expect(pad.defaults.string(forKey: SpellPreferences.padLayoutKey) == "table")
        #expect(prefs.read().layout == "bento")
    }

    @Test func padPlacesAndTidyStayLocalToEachShape() throws {
        let pad = try Device(Cloud())
        defer { pad.cleanUp() }
        let prefs = SyncPreferences(defaults: pad.defaults, domain: pad.suite)
        let phone = TableMovesStore(store: pad.defaults)
        let wide = TableMovesStore(board: .wide, store: pad.defaults)
        let tall = TableMovesStore(board: .tall, store: pad.defaults)
        let narrow = TableMovesStore(board: .narrow, store: pad.defaults)
        let moved = TableMoves().putting(.today, at: CGSize(width: 10, height: -5))
        wide.save(moved)
        tall.save(moved.putting(.allPhotos, at: .zero))
        narrow.save(moved.putting(.spell(.spin), at: .zero))
        #expect(prefs.read().tablePlaces == nil)
        prefs.apply(SharedSyncValues(tablePlaces: moved.moves))
        #expect(phone.load() == moved)
        wide.save(wide.load().tidied())
        #expect(wide.load() == TableMoves())
        #expect(tall.load() == moved.putting(.allPhotos, at: .zero))
        #expect(narrow.load() == moved.putting(.spell(.spin), at: .zero))
        #expect(prefs.read().tablePlaces == moved.moves)
        prefs.apply(SharedSyncValues(tablePlaces: []))
        #expect(phone.load() == TableMoves())
        #expect(tall.load() == moved.putting(.allPhotos, at: .zero))
    }

    @Test func placesOnTheTableSyncWithTheirStacking() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let other = try Device(cloud, firstStamp: 0)
        defer { phone.cleanUp(); other.cleanUp() }
        phone.connect()
        other.connect()
        let prefs = SyncPreferences(defaults: other.defaults, domain: other.suite)
        let places = TableMovesStore(store: other.defaults)
        func arrive() {
            cloud.notify()
            prefs.apply(other.local.shared)
        }

        let moves = TableMoves([.init(id: "a-later-spell", x: 1, y: 2)])
            .putting(.spell(.spin), at: CGSize(width: -12.5, height: 40)).putting(.today, at: .zero)
        phone.local.shared.tablePlaces = moves.moves
        phone.pass()
        arrive()
        #expect(places.load() == moves)
        #expect(prefs.spellRevision == 1)
        #expect(prefs.read().tablePlaces == moves.moves)
        arrive()
        #expect(prefs.spellRevision == 1)

        // Tidy up syncs too, and keeps what this version doesn't know.
        phone.local.now = 200
        phone.local.shared.tablePlaces = moves.tidied().moves
        phone.pass()
        arrive()
        #expect(places.load().moves.map(\.id) == ["a-later-spell"])
    }

    @Test func aDocumentWithoutPlacesStaysReadableAndLosesNone() throws {
        let old = Data(#"{"version":1,"layout":{"stamp":5,"value":"table"},"playNames":{}}"#.utf8)
        let document = try SyncDocuments.decodeJSON(SharedDocument.self, from: old)
        #expect(document.localValues == SharedSyncValues(layout: "table"))
        var mine = SharedDocument()
        mine.tablePlaces = Stamped(stamp: 3, value: [.init(id: "spin", x: 1, y: 2)])
        #expect(try mine.merged(with: document).tablePlaces == mine.tablePlaces)
        #expect(try document.merged(with: mine).tablePlaces == mine.tablePlaces)
    }

    @Test func tileSizesSyncAndKeepWhatThisVersionDoesNotKnow() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let other = try Device(cloud, firstStamp: 0)
        defer { phone.cleanUp(); other.cleanUp() }
        phone.connect()
        other.connect()
        let prefs = SyncPreferences(defaults: other.defaults, domain: other.suite)
        let spells = SpellPreferences(store: other.defaults)
        func arrive() {
            cloud.notify()
            prefs.apply(other.local.shared)
        }

        let sizes = ["a-later-spell": "wide", SpellID.spin.rawValue: "large", SpellID.silver.rawValue: "huge"]
        phone.local.shared.spellSizes = sizes
        phone.pass()
        arrive()
        #expect(spells.sizes == [.spin: .large])
        #expect(prefs.spellRevision == 1)
        #expect(prefs.read().spellSizes == sizes)
        arrive()
        #expect(prefs.spellRevision == 1)

        // A change made here keeps what this version can't read.
        spells.setSize(.small, of: .wideWorld)
        #expect(prefs.read().spellSizes == sizes.merging([SpellID.wideWorld.rawValue: "small"]) { $1 })

        // A change of size alone arrives too.
        phone.local.now = 200
        phone.local.shared.spellSizes = [SpellID.spin.rawValue: "small"]
        phone.pass()
        arrive()
        #expect(spells.arrangement.size(of: .spin) == .small)
        #expect(prefs.spellRevision == 2)
    }

    @Test func aDocumentWithoutSizesStaysReadableAndLosesNone() throws {
        let old = Data(#"{"version":1,"spellOrder":{"stamp":5,"value":["spin"]},"playNames":{}}"#.utf8)
        let document = try SyncDocuments.decodeJSON(SharedDocument.self, from: old)
        #expect(document.localValues == SharedSyncValues(spellOrder: ["spin"]))
        var mine = SharedDocument()
        mine.spellSizes = Stamped(stamp: 3, value: ["spin": "large"])
        for merged in try [mine.merged(with: document), document.merged(with: mine)] {
            #expect(merged.spellSizes == mine.spellSizes)
            #expect(merged.spellOrder == document.spellOrder)
            #expect(try SyncDocuments.decode(SharedDocument.self, from: SyncDocuments.encode(merged)) == merged)
        }
    }

    @Test func roundTripEditsAndDeletionsInBothDirections() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud, firstStamp: 0)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()

        var one = trip("Coast")
        try phone.trips.add(one)
        try phone.trips.hideSuggestion("20240101")
        phone.local.home = GeoPoint(lat: 10, lon: 20)
        phone.local.shared = SharedSyncValues(
            spellOrder: ["places"], hiddenSpells: ["trips"],
            layout: "bento", playNames: ["photo": "Coast"])
        phone.pass()
        cloud.notify()
        #expect(pad.trips.trips == [one])
        #expect(pad.trips.hiddenSuggestions == ["20240101"])
        #expect(pad.local.home == phone.local.home)
        #expect(pad.local.shared == phone.local.shared)
        #expect(pad.sync.lastReceived != nil)

        one.name = "West Coast"
        try pad.trips.update(one)
        let two = trip("Hills", day: 2)
        try pad.trips.add(two)
        try pad.trips.replace(trips: [one, two], hiddenSuggestions: [])
        pad.local.home = nil
        pad.local.shared.layout = "list"
        pad.local.shared.playNames = [:]
        pad.pass()
        phone.pass()
        #expect(phone.trips.trips == [one, two])
        #expect(phone.trips.hiddenSuggestions.isEmpty)
        #expect(phone.local.home == nil)
        #expect(phone.local.shared == pad.local.shared)

        try phone.trips.remove(two.id)
        try pad.trips.remove(one.id)
        phone.pass()
        pad.pass()
        phone.pass()
        #expect(phone.trips.trips.isEmpty && pad.trips.trips.isEmpty)
        let fresh = try Device(cloud)
        defer { fresh.cleanUp() }
        fresh.open()
        try fresh.trips.add(one)
        fresh.start()
        #expect(fresh.trips.trips.isEmpty)
    }

    @Test func offlineEditsOfDifferentTripsAndWholeTripConflicts() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        var one = trip("Coast")
        var two = trip("Hills", day: 2)
        try phone.trips.add(one)
        try phone.trips.add(two)
        phone.pass()
        pad.connect()

        one.name = "West Coast"
        two.name = "Big Hills"
        try phone.trips.update(one)
        try pad.trips.update(two)
        phone.pass()
        pad.pass()
        phone.pass()
        #expect(phone.trips.trips == [one, two] && pad.trips.trips == [one, two])

        var older = one
        older.name = "Outer Coast"
        one.includesPlane = false
        phone.local.now = 200
        pad.local.now = 300
        try phone.trips.update(older)
        try pad.trips.update(one)
        phone.pass()
        pad.pass()
        phone.pass()
        #expect(phone.trips.trips == [one, two])

        two.name = "Even Bigger Hills"
        try phone.trips.update(two)
        try pad.trips.remove(two.id)
        phone.pass()
        pad.pass()
        phone.pass()
        #expect(phone.trips.trips == [one] && pad.trips.trips == [one])
    }

    @Test func lostWholeDocumentWriteRepairsItself() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()
        let one = trip("Coast")
        let two = trip("Hills", day: 2)
        try phone.trips.add(one)
        try pad.trips.add(two)
        let beforeWrites = cloud.values
        phone.pass()
        cloud.values = beforeWrites
        pad.pass()
        phone.pass()
        pad.pass()
        #expect(phone.trips.trips == [one, two] && pad.trips.trips == [one, two])
    }

    @Test func firstPassPhoneWinsAndUntouchedSettingsDoNotOverwrite() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud, firstStamp: 0)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.open()
        pad.open()
        var existing = trip("Coast")
        try pad.trips.add(existing)
        pad.local.shared = SharedSyncValues(spellOrder: ["future-spell", "places"], layout: "list")
        existing.name = "West Coast"
        try phone.trips.add(existing)
        phone.local.shared.layout = "bento"
        pad.start()
        phone.start()
        pad.pass()
        #expect(pad.trips.trips == [existing])
        #expect(pad.local.shared.layout == "bento")
        #expect(phone.local.shared.spellOrder == ["future-spell", "places"])
        phone.local.shared.playNames["photo"] = "Coast"
        phone.pass()
        pad.pass()
        #expect(pad.local.shared.spellOrder == ["future-spell", "places"])
    }

    @Test(arguments: [2, 3])
    func duplicateTripsFromDevicesKeepTheirPhotoChoices(deviceCount: Int) throws {
        let cloud = Cloud()
        let devices = try (0..<deviceCount).map { _ in try Device(cloud) }
        defer { for device in devices { device.cleanUp() } }
        var trips: [SavedTrip] = []
        for (index, device) in devices.enumerated() {
            device.connect()
            var duplicate = trip(index == 0 ? " Coast " : "COAST")
            duplicate.addedAssetIDs = ["photo-\(index)"]
            duplicate.removedAssetIDs = ["photo-0", "out"]
            duplicate.includesPlane = index == 0
            try device.trips.add(duplicate)
            trips.append(duplicate)
        }
        for device in devices { device.pass() }
        cloud.notify()
        var expected = try #require(trips.min { $0.id.uuidString < $1.id.uuidString })
        expected.addedAssetIDs = Set((0..<deviceCount).map { "photo-\($0)" })
        expected.removedAssetIDs = ["out"]
        #expect(devices.allSatisfy { $0.trips.trips == [expected] })
    }

    @Test func sameUserUsesOneCloudKeyAndSeparateServerLedgers() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        phone.connect()
        let one = trip("Coast")
        try phone.trips.add(one)
        phone.pass()
        phone.connect(server: Self.publicURL)
        #expect(phone.trips.trips == [one])
        let two = trip("Hills", day: 2)
        try phone.trips.add(two)
        phone.pass()
        phone.connect()
        #expect(phone.trips.trips == [one, two])
        #expect(cloud.values.keys.filter { $0.hasPrefix("sync.account.") } == ["sync.account.alice"])
        let files = try FileManager.default.contentsOfDirectory(atPath: phone.ledgers.path)
        #expect(files.filter { $0 != "shared.json" }.count == 2)

        phone.connect(user: "bob")
        #expect(phone.trips.trips.isEmpty)
        let three = trip("City", day: 3)
        try phone.trips.add(three)
        phone.pass()
        phone.connect()
        #expect(phone.trips.trips == [one, two])
        phone.connect(user: "bob")
        #expect(phone.trips.trips == [three])
    }

    @Test(arguments: [false, true])
    func lostTripsFileIsRestoredWithoutPublishingDeletions(damaged: Bool) throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        phone.connect()
        let one = trip("Coast")
        try phone.trips.add(one)
        try phone.trips.hideSuggestion("dates")
        phone.pass()
        phone.sync.stop()
        let file = try #require(
            FileManager.default.contentsOfDirectory(at: phone.tripFiles, includingPropertiesForKeys: nil).first)
        if damaged {
            try Data("bad trips file".utf8).write(to: file)
        } else {
            try FileManager.default.removeItem(at: file)
        }
        let writes = cloud.writes
        phone.open()
        #expect(!phone.trips.loadedExistingFile)
        #expect(phone.trips.trips.isEmpty)
        phone.start()
        #expect(phone.trips.trips == [one] && phone.trips.hiddenSuggestions == ["dates"])
        #expect(cloud.writes == writes)
        phone.open()
        #expect(phone.trips.loadedExistingFile)
    }

    @Test func tripsLostWhileSyncIsOffComeBackWhenItIsOnAgain() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        phone.connect()
        let one = trip("Coast"), two = trip("Hills", day: 2)
        try phone.trips.add(one)
        phone.pass()

        phone.sync.enabled = false
        phone.sync.stop()
        try FileManager.default.removeItem(at: phone.tripFiles)
        phone.connect()
        try phone.trips.add(two)
        phone.sync.stop()

        phone.connect()
        #expect(phone.trips.trips == [two])
        phone.sync.enabled = true
        #expect(phone.trips.trips == [one, two])
    }

    @Test func documentsMayLeaveOutParts() throws {
        let json = Data(#"{"version":1}"#.utf8)
        #expect(try SyncDocuments.decodeJSON(AccountDocument.self, from: json) == .empty)
        #expect(try SyncDocuments.decodeJSON(SharedDocument.self, from: json) == .empty)
    }

    @Test func newerVersionIsUntouchedAndDamagedDataIsRepaired() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        let future = try SyncDocuments.compress(Data(#"{"version":3,"trips":[false]}"#.utf8))
        cloud.values["sync.account.alice"] = future
        cloud.values["sync.shared"] = Data("damaged".utf8)
        phone.open()
        let one = trip("Coast")
        try phone.trips.add(one)
        phone.local.shared.layout = "list"
        phone.start()
        #expect(phone.sync.problem == .newerVersion)
        #expect(cloud.values["sync.account.alice"] == future)
        #expect(phone.trips.trips == [one] && phone.local.accountApplies == 0)
        let repaired = try #require(cloud.values["sync.shared"])
        #expect(try SyncDocuments.decode(SharedDocument.self, from: repaired).layout?.value == "list")
        #expect(cloud.writes == ["sync.shared"])
    }

    @Test func switchDisablesCloudIOAndResumesLocalChanges() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()
        #expect(phone.sync.enabled)
        phone.sync.enabled = false
        #expect(!phone.defaults.bool(forKey: "sync.enabled"))
        let one = trip("Coast")
        try phone.trips.add(one)
        let reads = cloud.reads
        let synchronizations = cloud.synchronizations
        let writes = cloud.writes
        phone.sync.changed()
        phone.sync.enteredBackground()
        phone.pass()
        #expect(cloud.reads == reads && cloud.writes == writes && cloud.synchronizations == synchronizations)
        #expect(pad.trips.trips.isEmpty)
        phone.local.now = 200
        phone.sync.enabled = true
        pad.pass()
        #expect(pad.trips.trips == [one])
        let data = try #require(cloud.values["sync.account.alice"])
        #expect(try SyncDocuments.decode(AccountDocument.self, from: data).trips[one.id.uuidString]?.stamp == 200)
    }

    @Test func failedApplyLeavesLedgersAndCloudAloneUntilRetry() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()
        let one = trip("Coast")
        try phone.trips.add(one)
        phone.pass()
        pad.local.fails = true
        pad.local.shared.layout = "list"
        let writes = cloud.writes
        let before = try FileManager.default.contentsOfDirectory(at: pad.ledgers, includingPropertiesForKeys: nil)
        let ledgers = try before.map { try Data(contentsOf: $0) }
        pad.pass()
        #expect(pad.trips.trips.isEmpty)
        #expect(cloud.writes == writes)
        #expect(try before.map { try Data(contentsOf: $0) } == ledgers)
        pad.local.fails = false
        pad.pass()
        #expect(pad.trips.trips == [one])
        #expect(cloud.writes == writes + ["sync.shared"])
    }

    @Test func failedLedgerWriteDoesNotPushOrRestampAnAppliedChange() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        let pad = try Device(cloud)
        defer { phone.cleanUp(); pad.cleanUp() }
        phone.connect()
        pad.connect()
        var one = trip("Coast")
        try phone.trips.add(one)
        phone.pass()
        pad.local.shared.layout = "list"
        let writes = cloud.writes
        let backup = pad.root.appending(path: "Ledger backup")
        pad.local.afterApplyingAccount = {
            try FileManager.default.moveItem(at: pad.ledgers, to: backup)
            try Data().write(to: pad.ledgers)
        }
        pad.pass()
        pad.local.afterApplyingAccount = nil
        #expect(pad.trips.trips == [one])
        #expect(cloud.writes == writes)
        try FileManager.default.removeItem(at: pad.ledgers)
        try FileManager.default.moveItem(at: backup, to: pad.ledgers)

        one.name = "West Coast"
        phone.local.now = 200
        try phone.trips.update(one)
        phone.pass()
        pad.local.now = 300
        pad.pass()
        #expect(pad.trips.trips == [one])
        #expect(cloud.writes == writes + ["sync.account.alice", "sync.shared"])
    }

    @Test func savedDaysRespectTheSpaceUsedBySharedSettings() throws {
        let cloud = Cloud()
        let device = try Device(cloud)
        defer { device.cleanUp() }
        device.connect()
        let day = SavedDay(photoIDs: ["first"])
        try device.trips.saveDay(day)
        let future = try SyncDocuments.compress(Data(#"{"version":2}"#.utf8))
        cloud.values["sync.shared"] = future + Data(count: 1_048_576 - future.count)
        device.pass()
        #expect(device.trips.days == [day])
        #expect(cloud.values["sync.account.alice"] == nil)
        cloud.values["sync.shared"] = nil
        device.pass()
        let data = try #require(cloud.values["sync.account.alice"])
        #expect(try SyncDocuments.decode(AccountDocument.self, from: data).localValues.days == [day])
    }

    @Test func quotaViolationKeepsLocalEditsAndReportsFull() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        phone.connect()
        let one = trip("Coast")
        try phone.trips.add(one)
        cloud.notify(.quotaViolation)
        #expect(phone.sync.problem == .full)
        #expect(phone.trips.trips == [one])
        #expect(cloud.writes.isEmpty)
        phone.pass()
        #expect(cloud.writes == ["sync.account.alice"])
        #expect(phone.sync.problem == nil)
    }

    @Test func steadyStateSkipsWritesAndBackgroundFlushesPendingChanges() throws {
        let cloud = Cloud()
        let phone = try Device(cloud)
        defer { phone.cleanUp() }
        phone.connect()
        let one = trip("Coast")
        try phone.trips.add(one)
        phone.sync.changed()
        let before = cloud.writes
        phone.sync.enteredBackground()
        #expect(cloud.writes == before + ["sync.account.alice"])
        let writes = cloud.writes
        let accountApplies = phone.local.accountApplies
        phone.pass()
        cloud.notify()
        #expect(cloud.writes == writes)
        #expect(phone.local.accountApplies == accountApplies && phone.local.sharedApplies == 0)
        #expect(phone.sync.lastReceived == nil)
    }

    @Test func tripReplacementSkipsUnchangedDataAndRejectsAnInvalidReplacement() throws {
        let phone = try Device(Cloud())
        defer { phone.cleanUp() }
        phone.open()
        let one = trip("Coast")
        try phone.trips.replace(trips: [one], hiddenSuggestions: ["dates"])
        let file = try #require(
            FileManager.default.contentsOfDirectory(at: phone.tripFiles, includingPropertiesForKeys: nil).first)
        let before = try Data(contentsOf: file)
        var invalid = one
        invalid.endDay = 20231231
        #expect(throws: TripStore.TripError.invalidDates) {
            try phone.trips.replace(trips: [invalid], hiddenSuggestions: [])
        }
        #expect(phone.trips.trips == [one] && phone.trips.hiddenSuggestions == ["dates"])
        #expect(try Data(contentsOf: file) == before)

        try FileManager.default.removeItem(at: file)
        try phone.trips.replace(trips: [one], hiddenSuggestions: ["dates"])
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

struct SyncDocumentTests {
    private func trip(_ number: Int, name: String = "Coast") -> SavedTrip {
        SavedTrip(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!,
            name: name, startDay: 20240101, endDay: 20240102)
    }

    @Test func clockRunningBehindAdvancesTheItemStamp() {
        let one = trip(1)
        let ledger = AccountDocument.collect(.init(trips: [one]), since: nil, now: 1_000, firstPassStamp: 1)
        var renamed = one
        renamed.name = "West Coast"
        let edit = AccountDocument.collect(.init(trips: [renamed]), since: ledger, now: 40, firstPassStamp: 0)
        let deletion = AccountDocument.collect(.init(), since: edit, now: 10, firstPassStamp: 0)
        #expect(ledger.trips[one.id.uuidString]?.stamp == 1)
        #expect(edit.trips[one.id.uuidString]?.stamp == 40)
        #expect(deletion.trips[one.id.uuidString] == Stamped(stamp: 41, value: nil))
        #expect(AccountDocument.collect(.init(), since: deletion, now: 10_000, firstPassStamp: 0) == deletion)
    }

    @Test func equalStampsUseCanonicalBytesAndPreferLiveValues() throws {
        var one = trip(1)
        one.addedAssetIDs = ["a", "z"]
        var two = one
        two.addedAssetIDs = ["a", "y"]
        let key = one.id.uuidString
        let a = AccountDocument(trips: [key: Stamped(stamp: 9, value: one)])
        let b = AccountDocument(trips: [key: Stamped(stamp: 9, value: two)])
        let deletion = AccountDocument(trips: [key: Stamped(stamp: 9, value: nil)])
        #expect(try a.merged(with: b) == a)
        #expect(try b.merged(with: a) == a)
        #expect(try deletion.merged(with: a) == a)
        #expect(try a.merged(with: deletion) == a)
        #expect(try a.merged(with: a) == a)
        one.addedAssetIDs = []
        one.addedAssetIDs.insert("z")
        one.addedAssetIDs.insert("a")
        let reordered = AccountDocument(trips: [key: Stamped(stamp: 9, value: one)])
        #expect(try SyncDocuments.encode(a) == SyncDocuments.encode(reordered))
    }

    @Test func duplicatesMergeInEitherOrderAndAcrossThreeDevices() throws {
        var one = trip(1, name: "   Coast  ")
        one.includesPlane = false
        one.addedAssetIDs = ["a"]
        one.removedAssetIDs = ["b", "x"]
        var two = trip(2, name: "COAST")
        two.addedAssetIDs = ["b"]
        var three = trip(3)
        three.addedAssetIDs = ["c", "x"]
        three.removedAssetIDs = ["a", "z"]
        let values = [one, two, three]
        let docs = values.map {
            AccountDocument.collect(.init(trips: [$0]), since: .init(), now: 100, firstPassStamp: 0)
        }
        let pair = try docs[0].merged(with: docs[1])
        #expect(try docs[1].merged(with: docs[0]) == pair)
        #expect(try pair.merged(with: docs[1]) == pair)
        #expect(pair.trips[two.id.uuidString] == Stamped(stamp: 101, value: nil))
        let merged = try pair.merged(with: docs[2])
        #expect(try docs[2].merged(with: pair) == merged)
        #expect(try merged.merged(with: docs[0]) == merged)
        #expect(try merged.merged(with: merged) == merged)
        var combined = one
        combined.addedAssetIDs = ["a", "b", "c", "x"]
        combined.removedAssetIDs = ["z"]
        #expect(merged.localValues.trips == [combined])
        #expect(merged.trips[one.id.uuidString]?.stamp == 102)
        #expect(merged.trips[three.id.uuidString] == Stamped(stamp: 102, value: nil))
    }

    @Test func fiveHundredDaysAndTwoHundredTripsLeaveSpaceForSharedSettings() throws {
        let days = (0..<500).map { _ in
            SavedDay(
                people: [UUID().uuidString, UUID().uuidString],
                photoIDs: (0..<12).map { _ in UUID().uuidString })
        }
        let trips = (1...200).map { number in
            var item = trip(number)
            item.addedAssetIDs = Set((0..<25).map { _ in UUID().uuidString })
            return item
        }
        let document = AccountDocument.collect(.init(trips: trips, days: days), since: nil, now: 100, firstPassStamp: 1)
        let data = try SyncDocuments.encode(document)
        #expect(data.count < 900_000)
        #expect(try SyncDocuments.decode(AccountDocument.self, from: data) == document)
    }

    @Test func twoHundredTripsWithFiveThousandPhotoIDsFit() throws {
        let trips = (1...200).map { number in
            var item = trip(number, name: "Vacation \(number)")
            item.addedAssetIDs = Set((0..<20).map { _ in UUID().uuidString })
            item.removedAssetIDs = Set((0..<5).map { _ in UUID().uuidString })
            return item
        }
        let document = AccountDocument.collect(.init(trips: trips), since: nil, now: 100, firstPassStamp: 1)
        let data = try SyncDocuments.encode(document)
        #expect(data.count < 400_000)
        #expect(try SyncDocuments.decode(AccountDocument.self, from: data) == document)
    }
}
