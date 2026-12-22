# Plan: People over time

Approved 2026-12-22. Builds what `docs/spells/people.md` describes; that document is the source of truth.
Do **one task per session**, in order. Each task ends with: build check, unit tests where the sandbox allows, commit
on `v1` (only its own files), report, stop. Test on the simulator with `Tools/MockServer` only; no simulator
screenshots or visual checks: the owner tests on the devices.

## Where things are today

- Spell id `SpellID.peopleOverTime` in `immich-native/Derive/Spells.swift` (availability: named people). Card
  `Features/Home/Spells/PeopleOverTimeCard.swift`; tap in `Features/Home/Spells/SpellCaster.swift`
  (`router.go(.people)`).
- People data: `immich-native/Data/PeopleStore.swift` (`ranked`, `named`, `assets(for:)` via
  `ImmichClient.metadataSearchAll(filter:order:withPeople:)`, cached on disk). Per-asset people with
  `withPeople: true` are already decoded for Years ago today (`Data/YearsAgoTodayPeopleStore.swift`,
  `AssetDTO.people` in `API/DTOs.swift`). Face boxes: `FaceDTO.unitRect`, `ImmichClient.faces(assetId:)`.
  Eye alignment: `Derive/FaceAligner.swift`.
- Old page: `Features/People/PeopleView.swift` (`PeopleModel`, picker, `TimeLapsePortrait`, `TogetherStage`,
  `PeriodGrid`). Routes: `Route.people(String?)` in `App/Router.swift`, `Router.openPeople`, destinations in
  `App/RootView.swift` and `App/PadRootView.swift`.
- Pages to copy the shape of: `Features/Home/Spells/YearsAgoTodayView.swift` (+ `YearsAgoTodayJumpList.swift`,
  `Derive/YearsAgoTodayNavigation.swift`), `BackOrb` / `BackTarget` (`App/DialBar.swift`, `App/Router.swift`),
  `router.openAllPhotos(on:)` / `openAllPhotos(inMonth:)`, `router.openViewer`.
- Viewer: `Features/Viewer/ViewerView.swift` (`moreMenu`). All photos landing: `Router.allPhotosDay` read by
  `Features/AllPhotos/LibraryGrid.swift` / `LibraryGridController.swift`.

## Tasks

### Task 1: Rules and data (pure logic + tests)
- Decode each asset's people with their face boxes (`AssetResponseDto.people[].faces[]`, checked against the
  v3.4.2 OpenAPI). Add a new DTO type or optional field; existing decoding must keep working (DTO tests).
- `PeopleStore.assets(for:)` fetches with `withPeople: true` and also keeps, per asset, the other named person ids
  in it and this person's face box (unit rect). Bump the disk cache's format so old caches are refetched.
- A pure, `Sendable` model (new file, e.g. `Derive/PersonTimeline.swift`) built from one person's assets and
  their per-asset people and faces:
  - picks exactly as in the spell document (≤ 2 a month on different days; favorites, then largest face, then
    newer; tiny faces skipped unless nothing else; > 120 picks → 1 a month; videos and trashed never picked),
    oldest first, each with its reason;
  - years with photos and each year's count (for the ruler);
  - partners: other named people ranked by shared photos, top 6 (for the halo), with counts;
  - the year page: months with photos, oldest first, each with its cover (the month's first pick, else its
    newest photo) and photos.
- Recents: a small store of the last 5 opened person ids, on the device, per server.
- Unit tests for every rule (pick order and ties, one per day, tiny faces, the 120 cap, videos/trashed excluded,
  partners ranking, year sections, `LocalClock` wall-clock months, an empty person).
- No UI changes yet.

### Task 2: The People page
- Replace the old page in `Features/People/PeopleView.swift` with the new one (same `Route.people(String?)`; the
  People section's root and the pushed page are the same view). Don't delete files: if any file becomes unused,
  leave it and say so in the report.
- Card tap and the Book / Sky / Reading / Arrange casts push `Route.people(nil)` from Home instead of switching
  sections; its back orb wears the house.
- Layout and behavior exactly as in the spell document: full-bleed face-positioned photo with crossfades, name and
  year over it, swipe left/right between picks, tap → Viewer over all the person's photos; recents row and the All
  sheet (search + grid); year ruler; Play (1.5 s a pick, stops on touch and at the end); the "Who Maya is with"
  pill / swipe up → halo of 6; bottom bar with back orb, "Maya in 2024 · 331 ›" (wired in Task 3; until then it
  can be disabled), share orb.
- Build the Task 1 model off the main actor; prefetch the next and previous picks' images.
- Accessibility and Reduce Motion as specified. iPad: the same page in the content column.

### Task 3: The year page
- New route (e.g. `Route.personYear(personId: String, year: Int, month: Int?)`) with its `BackTarget` (People icon),
  destinations on iPhone and iPad. Wire the People page's middle pill.
- Layout as in the spell document, reusing the Years ago today page's pieces where they fit: title with face,
  month sections oldest first, 2×2 cover then tiles (3 columns iPhone, 6 iPad, no holes), opens scrolled to the
  given month, tap → Viewer over the page, select/share/delete, Jump orb (months) and Timeline orb.

### Task 4: Viewer "Show in All photos"
- `ViewerView.moreMenu` gains "Show in All photos" (with an icon, e.g. `photo.on.rectangle`). It closes the Viewer
  and pushes All photos at Days scrolled to that asset with a brief highlight. If the Viewer came from All photos,
  it closes and scrolls there instead. Add a `Router` entry point for "All photos at this asset" and
  make the grid honor it; tests for the router/landing logic.

## After each task (done by the reviewing session, not the builder)

Run the simulator tests, install on the owner's iPhone and iPad (install only, never launch), and update the vault
notes the task touched (`PeopleOverTime`, `PeopleStore`, `Router`, `Viewer`, `Spells`).
