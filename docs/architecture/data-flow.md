# Data flow

![From the server to a screen](data-flow.svg)

## Requests

`ImmichClient` is an actor, one per session. Every request carries `x-api-key`. Endpoints are methods in an extension at the
end of `API/ImmichClient.swift`; they return DTOs. Errors become `ImmichError`. Two are special: 401 signs out, and
`canceled` is never shown.

The app speaks Immich 3.4.2. The timeline endpoint answers in columns (one array per field); `TimelineAdapter` turns that
into `[Asset]`. **`Asset`** (`Data/Asset.swift`) is the app's own value for a photo or video, and the only one that rules and
screens should need. Search results and single assets become an `Asset` too, through `Asset(dto:)`.

## Timeline

`TimelineStore` holds months, newest first. Each `TimelineBucket` is its own observable object, so a grid redraws one month
when that month changes. There are two stores: the timeline and the trash.

1. At launch the saved month list and saved months are read from disk, newest first. Home has photos before the network
   answers.
2. The server's month list replaces the saved one. A month whose count changed is loaded again; until then the old photos
   stay on screen.
3. The newest month is always reloaded at launch, on returning to the app and on pull to refresh, because one photo added
   and one deleted leave the count the same. For older months, an equal count means "unchanged".
4. Other months load when a grid gets near them, or when `loadAll` asks for the whole library.
5. Restoring photos calls `reload` with their months, which are fetched again whatever their count. Those months are marked, also
   on disk, until they have arrived.

Each saved month is read once per launch. `SavedFiles` writes in the background, in order: hand it the value and go on.

`revision` goes up whenever loaded photos change. A failed refresh tries again after 2, 5 and 15 seconds.

## Library index

`LibraryIndex` loads every month and publishes the whole library as one array, sorted once for everyone (newest first by the
clock on the wall, `ByHeart.newestFirst`), plus the located photos, the detected home and city counts.

- The root views call `ensureLoaded()` once. From then on it follows the timeline by itself: one rebuild when the timeline has
  been quiet for 2 seconds, at the latest 10 seconds after the first change (`RebuildTiming`). A page that needs the current
  library when it opens calls `catchUp()`.
- `revision` goes up only when the photos are different, and not for hearts and removals made in the app. Those start no
  rebuild either, so `assets` can still have a deleted photo or an old heart. **Whoever uses `assets` lays
  `AssetActions.removedIDs` and `favoriteOverrides` over them**, with `LibraryOrder.applying` or the store's own parameters, and
  does its work again when one of the three changes. `TimelineStore.serverRevision` is how the index tells these edits apart.
- `state == .ready` means it has loaded once. `hasFreshCompleteTimeline` means every month is loaded and nothing but those
  edits has changed since. Code that concludes "this photo was deleted" must check the second one.

Spells use the index in two ways: Home builds `SpellDeckData` from it, and `Session` passes it to the spell stores.
See [Spells](spells.md).

## Images

Views use `AssetImage`. It shows, in order: the image from memory, a smaller one from memory, the ThumbHash, a gray tile.
`ImagePipeline` looks in memory (about 300 MB), then on disk (about 2 GB, oldest removed first), then downloads. Two views
asking for the same image share one download, at most 6 downloads run at once with the newest request first, and a download
nobody waits for is canceled.

Video goes through `VideoPlayerFactory`, which adds the key header. For a server with a pinned certificate it sends the
requests through the client's own `URLSession`, because AVFoundation can't use the pin.

## Edits

Deleting, restoring and favoriting go through `AssetActions`, never straight to the client:

1. The photo leaves `TimelineStore` at once, which returns a snapshot. The id goes into `removedIDs`.
2. The request runs inside `timeline.whileEditing`, so a list read at the same time can't bring the photo back.
3. If the request fails, the snapshot is put back and a message is shown.

Lists that don't come from the timeline (search, people, spells) filter by `removedIDs` and look favorites up in
`favoriteOverrides`. So does everything made from the library index.

## Errors and offline

| What happens | What you see |
|---|---|
| Offline | A banner. Saved months and images still show |
| A refresh fails | Old photos stay. Home shows a message only after pull to refresh |
| A month fails to load | Its bucket is marked `failed` |
| An edit fails | The change is undone, and a toast says why |
| An image fails | Two more tries while it is on screen, then the ThumbHash stays |
| 401 | Back to Connect |
| 403 | "The API key is missing a permission this needs", or an empty part of the screen where the call uses `try?` |
| The certificate isn't trusted | Connect shows its fingerprint and offers to trust it |

There is no queue for offline edits: they fail and are undone.

## Concurrency

The project builds in Swift 6 mode with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and approachable concurrency. In
practice:

- **No annotation means main actor.** Stores, views and models need nothing.
- **Values and rules are `nonisolated`**, so they can be used anywhere. New types in `Derive` should be too.
- **Heavy work** is a `@concurrent nonisolated static func` that takes values and returns values. The store calls it with
  `await`, checks that the result is still wanted, and assigns it. Some views use `Task.detached` for the same thing.
- **Actors** guard work that isn't about UI: `ImmichClient`, `ImagePipeline`, `CameraPhotoStore`, `PlaceStates`,
  `YearsAgoTodayPeopleStore`, `TripMapArt`, `EchoesRadioAudio`.

After every `await`, assume things have changed: check `Task.isCancelled`, and compare the revision or id you started with.
