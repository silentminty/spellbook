# Plan: Years ago today

Approved 2026-12-21. Builds what `docs/spells/years-ago-today.md` describes; that document is the source of truth.
Do **one task per session**, in order. Each task ends with: build check, unit tests, install on the owner's phone,
update the code notes it touches, commit on `v1` (only its own files), report, stop. Test on the simulator with
`Tools/MockServer` only; no simulator screenshots or visual checks: the owner tests on the phone.

## Where things are today

- Rule: `Spells.yearsAgoToday` in `immich-native/Derive/Spells.swift` (tests: `immich-nativeTests/SpellsTests.swift`).
- Card: `Features/Home/Spells/YearsAgoTodayCard.swift`; subtitle in `SpellSubtitle.swift`; data built in
  `SpellDeckData.build` (`SpellDeck.swift`) from the whole-library index.
- Tap: `SpellCaster.cast` opens the Viewer over every match (`router.openViewer`).
- People search: `ImmichClient.metadataSearchAll(filter:…withPeople:)`; `AssetDTO.people`.
- Bottom bar orbs: `HomeOrb`, `JumpOrb`, `SearchOrb` in `App/DialBar.swift`. Pushed routes hide the bar.
- All photos lands on a month through `Router.allPhotosMonth` (`LibraryGrid` honors it).

## Tasks

### Task 1: Rules (pure logic + tests)
- Feb 29: in a non-leap year, Feb 28 also matches Feb 29 photos.
- Page model: sections by year, newest year first; inside a year, oldest first. Each section has its year, the
  "Last year" / "N years ago" line and its assets. A flat list in page order (for the Viewer).
- Cover pick per year: favorite (newest favorite) → asset with a named person → asset with any person → newest.
  Takes the day's assets plus an optional map of asset id → people (named or not); with no map, favorite → newest.
- Card fan and subtitle use the new cover pick (no people yet) and wording.
- Unit tests for every rule, including Feb 28/29 in leap and non-leap years and the wall-clock (`LocalClock`) case.

### Task 2: Who's in the photos
- A small store on `Session` that, for a given day and list of years, asks `/search/metadata` with a taken-date
  window from one day before to one day after (UTC) and `withPeople: true`, keeps only assets whose local date
  matches, and returns asset id → people. Cached per day in memory (and on disk next to the other caches);
  asks only for years on screen. Failure or no network: no people, rules fall back.
- The Home card asks for its fan years and re-picks covers when the answer comes.
- Mock server: `/search/metadata` returns `people` when `withPeople` is true (add it if missing).
- No new permission (`asset.read` is already required); confirm in `KeyPermission.all`.

### Task 3: The page
- New route for the page (today's month and day). Card tap, Book/Sky/Reading cast and Arrange cast open it
  instead of the Viewer.
- Layout as in the spell document: thin lowercase date title, "N years · N photos", one section per year with
  the big thin year, the "N years ago" line, the cover as a 2×2 hero, then tiles. 3 columns on iPhone, 6 on
  iPad, no pinch. Covers use Task 2.
- Swipeable Home fan (spell document, Home card): sideways swipe cycles all years on the card (Bento only; not in
  Book), front year's cover loads through Task 2's store, tap opens the page at the front year's section. Reuse
  the feel of `FanStackHero`'s drag in `HomeView.swift`. VoiceOver adjustable; crossfade under Reduce Motion.
- Tap a tile: Viewer over the whole page in page order, at that photo.
- Select, share and delete as in All photos (`Selection`).
- Bottom: a `HomeOrb` (back to Home) on the leading side. Leave room on the trailing side for Task 4.
- VoiceOver labels, Reduce Motion (crossfade) and 44 pt targets as in the spell document.

### Task 4: Jump and Timeline orbs
- `JumpOrb` on the trailing side opens a years-only jump list: one row per year (year, count, a color strip from
  that day's photos), tap to scroll to that year's section. Reuse the All photos jump list's look.
- A Timeline orb beside it (in place of Search) opens All photos at the Days level, scrolled to this month and day
  in the year at the top of the page. Add a day-level request to `Router` next to `allPhotosMonth` and make
  `LibraryGrid` honor it (nearest day with photos when that day has none).
- Update `docs/v1-spec.md` §5.2 (Years ago today) to point at the spell document.

## Status

- Task 1 implementation is done in `50e48af`. The unit tests compile and simulator execution is pending.
- Task 2 implementation is done in `4d5d72e`. The generic simulator build and build-for-testing passed.
  Simulator test execution is pending.
- Task 3 is done in `1093317`. The generic simulator build and build-for-testing passed.
  The three fan and scroll navigation cases passed on macOS. All 205 tests pass on the iOS 27.2 simulator.
- Task 4 is done in `453f5a9`. The generic simulator build and build-for-testing passed.
  Five new tests cover jump rows, the Timeline target and nearest-day fallback. Simulator test execution is pending.
