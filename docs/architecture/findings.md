# Architecture findings

A review of the whole app at commit `ce86e49`, most important first. Every finding was checked in the code. Each one is a
suggestion for the maintainer to accept, change or turn down. What has been fixed since is marked **Fixed**.

Paths are relative to `immich-native/`. Sizes: **small** is up to a day, **medium** a few days, **large** more than that or
best done in steps.

| # | Finding | Size |
|---|---|---|
| 1 | [Most caches are kept per server, not per account](#1-most-caches-are-kept-per-server-not-per-account) | Medium |
| 2 | [`Session` does too many jobs](#2-session-does-too-many-jobs) | Medium |
| 3 | [Adding a spell touches about fifteen places](#3-adding-a-spell-touches-about-fifteen-places) | Medium |
| 4 | [`Derive` is not the pure bottom layer it is meant to be](#4-derive-is-not-the-pure-bottom-layer-it-is-meant-to-be) | Small, then large |
| 5 | [Views keep the library index up to date](#5-views-keep-the-library-index-up-to-date) | Small |
| 6 | [Screens call the server themselves](#6-screens-call-the-server-themselves) | Medium |
| 7 | [The riskiest stores can't be tested without a server](#7-the-riskiest-stores-cant-be-tested-without-a-server) | Medium |
| 8 | [Every view that edits Home must remember to sync](#8-every-view-that-edits-home-must-remember-to-sync) | Small |
| 9 | [Shared views live inside one feature's folder](#9-shared-views-live-inside-one-features-folder) | Small |
| 10 | [`Router` is also a mailbox between screens](#10-router-is-also-a-mailbox-between-screens) | Medium |
| 11 | [A few very large types do several jobs](#11-a-few-very-large-types-do-several-jobs) | Large |
| 12 | [Two timeline grids do the same job](#12-two-timeline-grids-do-the-same-job) | Large |
| 13 | [Old spell names in the code](#13-old-spell-names-in-the-code) | Small |
| 14 | ["Now" is worked out in seven places](#14-now-is-worked-out-in-seven-places) | Small |
| 15 | [Hidden global state](#15-hidden-global-state) | Small |
| 16 | [Code nothing uses](#16-code-nothing-uses) | Small |
| 17 | [A contributor's first build and pull request](#17-a-contributors-first-build-and-pull-request) | Small |

If only a few get done: 1 can show the wrong photos. 8, 13, 14 and 16 are cheap. 3 and 4 help new contributors most.

---

## 1. Most caches are kept per server, not per account

**What.** Trips, home location, the camera list and Daydream are saved per account (server address plus user id). These are
saved per server only:

- months and the month list (`Data/TimelineStore.swift:35`) and people with their photo lists (`Data/PeopleStore.swift:36`)
- images (`Media/ImagePipeline.swift:123`)
- history of By heart (`Data/ByHeartStore.swift:60`), Spin (`Data/SpinStore.swift:75`), Atlas (`Data/AtlasStore.swift:55`)
  and Wide world (`Data/WideWorldStore.swift:61`)
- recent searches (`Data/SearchStore.swift:20`) and people (`Data/PeopleRecents.swift:10`)

Signing out clears the API key and Echoes, and nothing else (`App/AppModel.swift:71`).

**Why it matters.** Two people who use the same server from one device see each other's data. After the second one signs in:

- The first person's months show until the server's list arrives (`TimelineStore.swift:127`).
- A month that has the same number of photos in both accounts counts as unchanged (`TimelineStore.swift:202`), and its saved
  photos are accepted (`:47`). Except for the newest month, which is always reloaded, the first person's photos stay there. A
  month with one photo each is enough.
- The first person's people show for up to an hour (`PeopleStore.swift:57`).

There is a second effect. The key is saved without the user id (`API/Keychain.swift:6`), so `Session` is created before it
knows the account. It starts with the last account used on that server and switches later (`App/Session.swift:34`). Most of
the account switching code exists for that.

**Suggestion.** Save the user id with the key. Make one small `Account` value (server and user id) that gives stores their
folder and key prefix, and pass it to every store instead of `server: URL`. Then a session has one account for life, and
`user.didSet` can go. Decide what happens to an existing sign-in, which has no user id yet: fetch it once, then move or drop
the old caches. This also removes the "SHA-256 of the server address" expression, which is now written out in four files,
and gives `TripStore.accountFileName` a better home. Also decide whether signing out should delete that account's caches.

**Size:** medium.

## 2. `Session` does too many jobs

**What.** `App/Session.swift` creates about 20 objects, watches four of them for changes (`:149`–`:243`), switches accounts (`:34`),
matches saved days to photos and saves the result (`:210`), prepares the library for Trips (`:61`), and keeps a cache of
assets (`:56`). The five watchers repeat the same re-registering code, and what each one feeds is hard to guess:
`observeSpinLibrary` also updates Daydream, By heart and Atlas (`:160`).

Six stores take the library through a method called `updateLibrary`, each with other parameters: with or without `complete`,
`pendingRemovals`, or only the located photos.

**Why it matters.** Every new spell with a store changes this file in four places. The wiring decides when stores get data,
which is where subtle bugs are, and no test creates a `Session`.

**Suggestion.**

1. Make one value, `LibrarySnapshot` (assets, located, removed, pending removals, favorites, complete), and one protocol,
   `LibraryFollower { func update(_: LibrarySnapshot); func stop() }`.
2. Keep the followers in an array. One observer feeds all of them, and `tearDown` stops all of them.
3. Move saved-day matching to its own `SavedDayPhotos` type.

Stores that ignore some changes today would hear about all of them, so check that each one does nothing when its input is
the same.

**Size:** medium.

## 3. Adding a spell touches about fifteen places

**What.** The full list is in [Spells](spells.md#adding-a-spell). The compiler asks for most of them. Tests catch a spell missing from
`SpellID.defaultOrder` or without a spot on the Table. Nothing catches these:

- The list in `hasLockedSpell` (`Features/Home/Spells/SpellDeck.swift:50`).
- `TableSubjects.open`, which has a `default` (`Features/Home/Table/TableSubjects.swift:105`).
- For a spell with a store: its line in `SpellDeck.availability(_:)` (`Features/Home/Spells/SpellDeckHost.swift:15`), its
  library updates and its `stop()` in `Session`.

**Why it matters.** Spells are the app's main idea and the thing a contributor is most likely to add.

**Suggestion.** In steps, each useful alone:

1. Work out `hasLockedSpell` from the availability instead of a list, and remove the `default` in `TableSubjects.open`.
   (Small.)
2. Put the fixed facts of a spell (title, emblem, usual size, whether it opens) in one `SpellInfo` value per spell, in one
   switch. (Small.)
3. Give the spell stores a small protocol with `spellAvailability`, and let `SpellDeck` loop over them. (Small, after 2.)

Keep the switches that build views. They are checked by the compiler and easy to follow; a plug-in system would be harder to
read than what it replaces.

**Size:** medium in all.

## 4. `Derive` is not the pure bottom layer it is meant to be

**What.** The README calls it "Pure logic". Three things don't fit.

*Types it needs live in higher layers:*

| Used in `Derive` | Type | Lives in |
|---|---|---|
| Most rules files | `Asset` | `Data/Asset.swift` |
| `TripStory`, `TripScene`, `ByHeartPage` | `SpellSubtitle` | `Features/Home/Spells/SpellSubtitle.swift` |
| `DaydreamTile`, `SavedDayChoice` | `DaydreamTrack` | `Features/Daydream` |
| `WideWorldTurning` | `SphereMath`, `SphereCrop` | `Features/Viewer/PhotoSphereView.swift` |
| `ZoomStep` | `ZoomLevel` | `Features/AllPhotos/GridRows.swift` |
| `MonthColors`, `SpellPalette` | `Palette`, `Thumbhash` | `DesignSystem/AmbientBackground.swift`, `Media` |
| `DialSections` | `AppSection` | `App/Router.swift` |

*Some files do real work:* `FaceAligner` and `SpinPhotoClassifier` run Vision, `EchoesListener` reads and writes audio
files, and `SpellPreferences` and `TableMovesStore` save to `UserDefaults`.

*Rules take server types:* `Spells.yearsAgoTodayCover` takes `PersonDTO` (`Derive/Spells.swift:180`), and `DaydreamStats`
takes `AssetDTO`.

The layers above have smaller cases. `DesignSystem/YearBar.swift:42` needs `DialStyle` from `App`,
`DesignSystem/HorizontalPan.swift:32` needs a rule from `Features/AllPhotos`, and `API/DTOs.swift:345` uses `LocalClock`.

**Why it matters.** A newcomer can't rely on the folder names, and the rules can't be compiled or tested without the whole
app.

**Suggestion.** First move files; no code changes, because it is one target:

1. A `Model` folder for `Asset`, `GeoPoint`, `PersonInfo` and `LocalClock`.
2. `SpellSubtitle`, `DaydreamTrack`, `SphereMath`, `SphereCrop`, `ZoomLevel` and `Palette` into `Derive` or `Model`.
3. The files that do work into `Media` (Vision, audio) and `Data` (preferences).

Later, `Model` and `Derive` could become a local Swift package. Then the compiler enforces the rule, and those tests run
without starting the app. Only do this once the moves are done.

**Size:** small for the moves, large for the package.

## 5. Views keep the library index up to date

**Fixed.** `LibraryIndex` watches the timeline once `ensureLoaded()` has asked for the first load, whichever screen shows. When it
rebuilds is in [performance finding 8](../review/findings.md#8-any-change-recalculates-everything). Views only read.
`ensureLoaded()` remains in the two root views and behind "Try again". Daydream, saved days, the Trips pages and the watch call
`catchUp()` when they open, which starts a waiting rebuild at once.

**What.** `LibraryIndex` doesn't follow the timeline. It is refreshed when a view calls `ensureLoaded()`, and more than ten
places do: Home after 1.5 seconds (`Features/Home/HomeView.swift:142`), Daydream, both Trips pages, the Table's watch, the
Daydream tile, Settings, both root views, and `Session.refreshOnForeground` (`App/Session.swift:262`).

**Why it matters.** Whether spells have current data depends on which screen is showing. On iPad only the current section
exists, so an edit made in the All photos section doesn't refresh the index until something else asks. Until then
`hasFreshCompleteTimeline` is false, and the stores that need it wait. A new page has to know that it must ask.

**Suggestion.** Let `LibraryIndex` or `Session` watch `timeline.revision` and refresh after a short delay, once the first load
has been asked for. Views then only read. Keep one `ensureLoaded()` for the first load and "Try again". How often the index
should be rebuilt is a question for the performance review.

**Size:** small.

## 6. Screens call the server themselves

**What.** `session.client` is used directly in 18 files of `Features` and `App`. Some uses only pass it on, for sharing
or video. These load data:

- asset details: `Features/Viewer/ViewerModel.swift:42`, `App/PadRootView.swift:99`,
  `Features/Echoes/EchoesRadioView.swift:222`, `Features/Select/DeleteConfirm.swift:128`,
  `Features/Search/SearchModel.swift:174` (for 16 results per search)
- faces: `ViewerModel.swift:51`, `App/PadRootView.swift:100`
- place names and permissions: `Features/Settings/SettingsView.swift:161`

The Viewer and the iPad inspector load the same details and faces, each with its own rules: the Viewer keeps results and
checks that face recognition is on, the inspector does neither.

**Why it matters.** The same data is loaded in several ways, and most of these calls use `try?`, so a missing permission or a
server error looks like "no details".

**Suggestion.** Add an `AssetDetailStore` to `Session` with `detail(for:)` and `faces(for:)`: shared requests, a small cache,
errors the view can show. Use it in these five places. `ShareFlow` and `VideoPlayerFactory` can keep taking the client.

**Size:** medium.

## 7. The riskiest stores can't be tested without a server

**What.** `AssetActions`, `PeopleStore`, `SearchStore`, `LibraryIndex` and `YearsAgoTodayPeopleStore` take the concrete
`ImmichClient`. No test creates `AssetActions`, `PeopleStore`, `SearchStore` or `Session`. `AssetActions` deletes photos and
undoes failed edits; the timeline's `rollback` has a test, the code that decides to call it doesn't.

`AssetActions` also mixes three jobs: edits, the toast (`Data/AssetActions.swift:37`) and haptics. Because the toast is
there, unrelated code uses it to show messages, and `AssetActions.describe` has become the app's way to turn an error into
text, even in `PeopleStore` (`:91`). `canUndo` is read from the toast (`:24`), and saved days depend on it
(`App/Session.swift:206`), so data logic waits for a message to disappear.

**Why it matters.** The only code that can lose photos has no tests of its own.

**Suggestion.** Do what `TimelineSource` already does: a small protocol per store with just the calls it needs (`AssetEditing`:
delete, restore, setFavorite, emptyTrash, restoreAll), which `ImmichClient` conforms to. Avoid one big client protocol. Move
the toast to a `ToastCenter` in `App`, keep "can still be undone" as its own value in `AssetActions`, and move `describe` to an
extension on `Error` in `API`. Then test: a failed delete puts the photo back, undo, and an edit during a refresh.

**Size:** medium.

## 8. Every view that edits Home must remember to sync

**What.** `TripStore` and `LibraryIndex` report changes to sync themselves. The Home arrangement doesn't: views save it and then
call `session.sync?.changed()`, at ten places in `SpellBentoDeck.swift`, `SpellEditChrome.swift` and `TableHomeView.swift`.
`SpellDeck` saves through a new `SpellPreferences()` each time (`Features/Home/Spells/SpellDeckHost.swift:40`), and the
Table's places have their own store that the view saves (`Features/Home/Table/TableHomeView.swift:526`).

**Why it matters.** Forget the call and the change waits for the next sync pass, usually the next time the app is opened. Nothing warns you.

**Suggestion.** One `HomeArrangementStore`, owned by `AppModel` next to `SyncPreferences`, that holds order, sizes, hidden
spells, layout and Table places, saves them, and calls `onChange`, like `TripStore`. `SyncPreferences.spellRevision` can go
then, because the store itself is observable. It also lets tests use `SpellDeck` without the real `UserDefaults`.

**Size:** small.

## 9. Shared views live inside one feature's folder

**What.** Views used by several features stay where they were first written:

| Type | Lives in | Also used by |
|---|---|---|
| `PhotoFlight`, `PhotoFlightAnchor` | `AllPhotos` | Daydream, Echoes, Home, People, Wide world, `Router` |
| `PhotoSectionGrid` | `AllPhotos` | Atlas, Home, People |
| `AssetTile` | `AllPhotos` | Home, Search, Viewer, `RootView` |
| `LivePortraitGalleryWall`, `LivePortraitsRuler` | `Home/Spells` | People (both), Palette (the wall) |
| `AtlasPeoplePanel` | `Atlas` | Daydream |
| `WithOnlySwitch` | `People` | Atlas |

`AssetGridScreen`, `ToastView` and `OfflineBanner` are in `App/RootView.swift`. Spell pages are split too: five have their own
folder, the others are among Home's 66 files.

**Why it matters.** It is hard to find what already exists, and a change for one feature can break another without warning.

**Suggestion.** Add `Features/Shared` and move these there. Rename the two that carry a feature's name (`GalleryWall`,
`PeopleFilterPanel`). Give every spell its own folder, with its page and tile together, so `Features/Home` holds only Home.

**Size:** small. Moves and renames; best done when no large branch is open.

## 10. `Router` is also a mailbox between screens

**What.** Besides sections and paths, `App/Router.swift` holds requests that a page picks up and clears (`allPhotosMonth`,
`allPhotosDay`, `allPhotosAsset`, `allPhotosTopRequest`, `allPhotosJumpRequest`, `peopleFocus`), things that belong to one spell
(`daydreamTileMinute`, `atlasTilePlace`, `wideWorldJourney`) and an animation in progress (`photoFlight`). The rules that
clear one request when another is set are spread over `didSet`s (`:177`–`:232`). Search has its own stack, so most methods
have an `inSearchStack` parameter.

**Why it matters.** The three All photos requests exclude each other, but the type allows all of them at once. Pages that stay
alive in the background must work out whether a request is for them (`Features/AllPhotos/AllPhotosView.swift:21`).

**Suggestion.**

1. Replace the three with one `enum AllPhotosRequest { case month(Date), day(Date), asset(AllPhotosAssetTarget) }?`. (Small,
   and it removes three `didSet`s.)
2. Put a page's opening in its `Route`, as `.spin(startSpinning:)` and `.byHeart(opening:)` already do, for Daydream and
   Atlas.
3. Treat search as one more stack: `paths[.searchCover]` in place of `searchPath` and most `inSearchStack` parameters.
   (Medium.)

**Size:** medium in all.

## 11. A few very large types do several jobs

**What.**

- `Features/AllPhotos/LibraryGridController.swift` (1,801 lines) has loading, date requests, selection, taps and drags,
  keyboard, pointer, pinch, scrubber, mosaic, live heroes and Reduce Motion in one class.
- `Features/People/PeopleView.swift` (1,004) has both layouts (Portrait and Wall), playback, the person picker and loading.
- `Features/Viewer/ViewerView.swift` (866) and `Features/Home/Table/TableHomeView.swift` (707) are similar.
- `Derive/Spells.swift` (529) has spell identity, rules for several spells, the random generator, and saved preferences.

**Why it matters.** These are the files most changes have to touch, and where a newcomer gets lost.

**Suggestion.** Split only when working there anyway. The grid's sections are already marked: pinch and selection are the best
first pieces, each as its own object that the controller owns (the layout math is already separate and tested). In People,
move loading and filtering to a model, as Search and the Viewer do. `Spells.swift` can become four files today, without
changing code.

**Size:** large for the grid, small for `Spells.swift`.

## 12. Two timeline grids do the same job

**What.** All photos uses `LibraryGrid` (UIKit). Trash (`Features/AllPhotos/AllPhotosView.swift:133`) and Home on iPad
(`Features/Home/PadHome.swift:31`) use the older `TimelineGrid` (SwiftUI). Both have zoom levels, a pinch, a scrubber, loading
near the screen, and selection. (`PhotoSectionGrid` is something else: a finished list in sections.)

**Why it matters.** Every change to grids has to be made twice, or the two drift apart.

**Suggestion.** Choose one. `LibraryGrid` reads `session.timeline` directly, so it first needs to take a store, a header and
"no Viewer" as `TimelineGrid` does. If Trash can do without zoom, `PhotoSectionGrid` may be enough for it, and only iPad Home
is left.

**Size:** large.

## 13. Old spell names in the code

**What.** Three spells have an old name as their `SpellID` case, with a comment to explain it: `.silver` is By heart,
`.passport` is Atlas, `.impossibleDay` is Daydream (`Derive/Spells.swift:20`–`:25`). `.play` is Echoes, `.colorOfYear` is
Palette and `.lastTrip` is Trips. The stores, views and most routes already use the new names.

**Why it matters.** `availability[.silver] = byHeart` needs explaining to every new reader.

**Suggestion.** Rename the cases and keep the raw values: `case byHeart = "silver"`. The raw values are written out, so nothing
saved or synced changes. Do the same for `Route.lastTrip` and `AppSection.play`, whose raw value must stay as well. The tests check
most raw values already; make that one list with all of them.

**Size:** small. The compiler finds every use.

## 14. "Now" is worked out in seven places

**What.** The app keeps wall-clock dates in a GMT calendar, so "today" needs a conversion. It is written out in
`Features/Home/Spells/SpellDeck.swift:113` (as `SpellDeckView.today()`, used in 12 files, also outside Home),
`Features/Home/HomeView.swift:29`, `Features/Search/QueryParser.swift:114`, `Features/Echoes/EchoesRadioView.swift:430`,
`Data/SpinStore.swift:67` and `Data/WideWorldStore.swift:56`. `Data/PeopleStore.swift:295` leaves it out and uses
`LocalClock.dayKey(Date())`.

**Why it matters.** The last one shows how easy it is to get wrong: that day changes at midnight GMT, not at midnight where
you are, so a person's portrait for the day changes in the afternoon or evening in the Americas.

**Suggestion.** Add `LocalClock.now(_ date: Date = Date(), in: TimeZone = .current)` and use it everywhere.

**Size:** small.

## 15. Hidden global state

**What.**

- `ImmichClient` can be given a `TrustStore`, but `map` reads `TrustStore.shared` (`API/ImmichClient.swift:181`), and so does
  `VideoPlayerFactory` (`Media/VideoPlayerFactory.swift:10`). A client with another trust store reports the wrong
  certificate.
- Views keep caches in `static var`s: `TableGlobe.swift:128`, `LenticularPlate.swift:12`, `ByHeartView.swift:473`,
  `PeoplePortrait.swift:158`, `WideWorldPathStage.swift:464`. They outlive the session, and there is no one place to empty
  them.
- `NetworkMonitor`, in `App/AppModel.swift:134`, also holds the Echoes cellular setting.

**Why it matters.** This state isn't visible in any initializer, so it surprises people and gets in the way of tests.

**Suggestion.** Keep the trust store that was passed in and use it in `map`. Put caches of photos and faces on `Session` or in
`ImagePipeline`, so they end with the session. `SharedDeviceMotion.shared` is fine: there is one device.

**Size:** small.

## 16. Code nothing uses

**What.** Nothing in the app calls these:

- `Route.assetGrid` and `AssetGridScreen` (`App/RootView.swift:326`): nothing pushes it
- `ImmichClient.mapMarkers` (`API/ImmichClient.swift:268`) and `MapMarkerDTO`. It would also need a permission the app doesn't
  ask for.
- `FaceAligner.crop`, `align` and their disk cache (`Derive/FaceAligner.swift:12`–`:152`). The face finding in that file is
  used.
- `Spells.tripAssets`, `tripPhotos`, `RouteProjection` and `routePoints` (`Derive/Spells.swift:246`–`:319`), and
  `AgeCalculator` (`Derive/Derive.swift:66`): only their tests use them
- `VideoPlayerFactory.asset`, `PeopleStore.cachedAssets`, `Session.lastError`, `GlassPanel`,
  `AssetText.cameraLine`, `Tokens.yearColor`

**Why it matters.** A newcomer reads it and builds on it. `FaceAligner.crop` is also why a rules file seems to need the network.

**Suggestion.** Delete it, with its tests. Golden hour and Where it began are different: shelved on purpose.

**Size:** small.

## 17. A contributor's first build and pull request

**What.**

- There is no CI, so nothing checks a pull request.
- There is no shared scheme in the project. Xcode makes one up, which works, but test settings can't be shared.
- The app target lists Mac and Vision Pro as platforms, and device family 7 (Vision Pro), while the app is made for iPhone and
  iPad.
- `docs/v1-spec.md` has a "suggested module layout" with stores that don't exist, such as `AssetStore` and `TrashStore`. The
  README's folder table is older than most spells.

**Suggestion.** Share the scheme. Add a workflow that builds and runs the tests, once hosted runners have the Xcode version the
project needs. Remove the platforms nobody tests. Replace the layout in the spec with a link to these pages.

**Size:** small.

---

## What is good and should stay

- **Rules apart from views, with tests.** About 740 tests, most of them on plain values. This is the app's best habit.
- **One `Session` per sign-in, and `.id(session)` on the root.** Nothing on screen can leak into the next session.
- **`TimelineStore`.** The guards against edits during a refresh are careful, commented and tested, and `TimelineSource` is
  the right size for a test seam.
- **Edits show at once and are undone on failure**, all in one place.
- **`ImagePipeline`.** Shared downloads, newest first, canceled when nobody waits, and testable without a server.
- **Sync.** A stamp for every item, a ledger that detects deletions, a version check, and a small protocol for the cloud.
  `SyncStore` knows nothing about the things it syncs.
- **Stores with a seed, a clock and their own `UserDefaults` passed in.** Copy this for new stores.
- **Exhaustive switches** for spells and routes. Finding 3 is about the few places without one.
- **`KeyPermission` and the mock server that enforces it.** The app asks for little, and a missing permission is noticed
  during development.
- **Trips are written safely**: the whole file at once, and an unreadable file is kept.
- **No third-party dependencies.**

## Not covered here

Performance, and code style and organization inside files, have their own reviews. This one was made by reading the code;
nothing was measured, and the account mix-up in finding 1 was not reproduced on a device.
