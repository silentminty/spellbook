# Spells Home + dial bar: build plan

Approved 2026-12-14. Replaces the bottom of Home (the People/Places tiles and the Play row) and the iPhone bottom bar.
Do **one task per session**, in order. Each task ends with: build check, tests, install on the owner's phone, update the code notes it touches, commit on branch `v1`, report, stop.

## Design source

- Canvas: https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e, page "Ambient glass", row 6 ("Spells — Home that isn't
  like other photo apps"). Artboards: `SpellHome`, `SpellHomeScrolled`, `SpellLibrary`, `SpellEmpty`, `SpellArrange`.
- Local copies of those artboards (HTML, open in a browser or read for sizes): `docs/mockups/spells/*.dc.html`.
- Look and motion rules: `docs/v1-spec.md` §3 (Ambient glass, Rise/Bloom/Bob/Sheen, Reduce Motion, 44 pt targets,
  WCAG 4.5:1).

## What it is

- **Home (iPhone):** keep the header, the fanned stack and the This week row exactly as they are. Below them, a section
  titled "Spells" with a "Hold to arrange" hint, then a vertical deck of spell cards. No photo grid on Home.
- **A spell** is a small animated glass card that does one thing with the library. A spell appears **only when the
  library has data for it**: never a grey placeholder. While data is still loading, a spell that may appear is simply
  not shown yet (no spinner cards).
- **Bar (iPhone):** a glass **dial** of section names (Library · Home · People · Places) with the current section in the
  middle, bold, with a twinkling four-pointed star above it; neighbours dimmer and fading out at the capsule's edges.
  Tap a name or swipe the dial to switch. Next to it, search is a **glowing orb** (thin white ring, radial gradient
  white → ambient accent → dark, dark magnifier, soft accent glow). Sections with no data leave the dial.
- **Library scroll:** while All photos is being scrolled (and about 1.5 s after), the dial shows Years · Months · Days
  for the grid's zoom level instead of the sections; then it returns to the sections.
- **Hold to arrange:** a long press on the deck opens a carousel of all spells (available or not) to reorder and hide
  them. Unavailable ones are dimmed with the reason ("Needs named people").

## Spells in this build

| Spell | Shows when | Card | Tap |
|---|---|---|---|
| Years ago today | Library has assets on today's month/day (wall clock, `LocalClock`) in an earlier year | Title, "Dec 14", "4 years · 38 photos"; a small fan of up to 3 cards, one per year, each with a year chip | Viewer over those assets, newest year first |
| Color of your year | Current year has at least one month with assets | 12-column ribbon, one bar per month colored from the thumbhashes of that month (2–3 color gradient, same palette code as the ambient tint); months with no assets are faint; month initials under | That month in All photos |
| Spin | Library has at least 20 assets | Three reels (year, month, day) that spin and land on a random day that has photos (sound-free haptic ticks; instant under Reduce Motion) | Lands, then opens the Viewer at that day |
| Live portraits | At least 1 Live Photo | Dark warm wall with up to 4 Live Photos in gilt frames, each in its photo's shape; every ~8 s one plays its motion once and settles (no auto-play under Reduce Motion) | Viewer over the Live Photos |
| People over time | `PeopleStore.named` not empty | Row of the top named faces (bobbing), names under | People section |
| Last trip | `LibraryIndex.lastTrip` not nil | Route drawn over a dark map shape with 3 photo thumbnails along it; "Last trip", name, dates · days · count | Places (that trip) |
| Play your library | At least 1 video or Live Photo | Existing slim Play row look | Play your library |

Default order: Years ago today, Color of your year, Live portraits, People over time, Last trip, Spin, Play.
"Then and now" is out of this build.

## Decisions (defaults; the owner may change them before the task that uses them)

- Section order in the dial: Library · Home · People · Places. Play is a spell, not a section.
- People leaves the dial when there are no named people; Places leaves when no loaded asset has GPS. Until
  `LibraryIndex` / `PeopleStore` have loaded, both stay (no jumping on launch).
- The search pill's rotating examples move into the Search screen's empty field placeholder.
- Pull down on Home still opens Search.
- Spell order and hidden spells are stored locally (UserDefaults), not per server.
- All data comes from what the app already loads (`TimelineStore`, `LibraryIndex`, `PeopleStore`). **No new Immich
  endpoints and no new API-key permissions.**

## Tasks

### Task 1: Spell rules (pure logic + tests) — **done** (9efc682)
- New `immich-native/Derive/Spells.swift`: `SpellID` (the 7 above, stable raw values), default order, and pure functions
  that take plain inputs (asset arrays, people count, last trip, today's local date) and return: availability with an
  unavailable reason string per spell; Years ago today's per-year groups; Color of your year's per-month asset groups
  for the current year; Spin's random day picker (seedable for tests); Live portraits pick (newest up to 4).
- A small `SpellPreferences` (order + hidden set, UserDefaults-backed, injectable store for tests) that merges new spell
  ids into a saved order.
- Unit tests in `immich-nativeTests/` for every rule, including the empty-library and wall-clock (`LocalClock`) cases.
- No UI changes.

### Task 2: Deck on iPhone Home with the always-available spells — **done** (d3307f6)
- `immich-native/Features/Home/Spells/` (new folder): `SpellDeck` (section header + cards in saved order, availability
  from Task 1, Rise/Bloom entrances), and the cards Years ago today, Color of your year, Spin.
- Remove `HomeCards` (People/Places tiles and `PlayRow`) from the iPhone Home only. Keep `PeopleCard`, `PlacesCard`,
  `PlayCard`, `TripRouteSketch`, `PlayKeys` (iPad still uses them until Task 6).
- Match `SpellHome` / `SpellHomeScrolled` / `SpellEmpty`.

### Task 3: Data spells — **done** (449ea12)
- Cards Live portraits, People over time, Last trip, Play your library (reuse `PlayKeys`, `PersonAvatar`, the trip route
  code from `TripRouteSketch`, and `VideoPlayback` for the Live Photo motion).
- Each appears only when Task 1 says so; check with the mock server and with an empty / no-GPS / no-faces library.

### Task 3b: American English (added 2026-12-14, before Task 4) — **done** (08cfed9)
- The owner wants American spelling everywhere. Rename `colourOfYear` → `colorOfYear` (and the raw value
  `colour-of-year` → `color-of-year`: safe, because `SpellPreferences` drops unknown saved ids and appends missing ones,
  and no one has arranged spells yet), `ColourOfYearCard` → `ColorOfYearCard`, `monthColours` → `monthColors`, and the
  title to "Color of your year".
- Sweep the repo for other British spellings in UI strings, identifiers and comments (colour, favourite, centre,
  normalise, "Cancelled." in user-facing text, …). Leave Apple API names (`Task.isCancelled`, `CancellationError`).
- Fix the code notes the same way. Tests still pass.

### Task 4: Hold to arrange — **done** (aa880be)
- Long press on the deck → full-screen carousel overlay (`SpellArrange`): swipe to pick, Earlier / Later, Hide/Show,
  Done. Unavailable spells dimmed with their reason. Saves through `SpellPreferences`. VoiceOver: each card is an
  element with actions Move earlier, Move later, Hide/Show.

### Task 5: Dial bar + search orb (iPhone) — **done** (3e92d99)
- Replace `BottomBar` in `App/RootView.swift` with `DialBar` + `SearchOrb`. Hide sections with no data (rules above).
  Keep 26 pt clearance above the home indicator, the hide-on-push behaviour and the existing toast offset.
- Accessibility: the dial is an adjustable element (swipe up/down changes section) plus each name as a button; the orb
  is a "Search" button.

### Task 6: Library zoom in the dial + iPad — **done** (28c1395)
- While `AllPhotosView` scrolls, the dial shows Years · Months · Days bound to the grid's `ZoomLevel`; picking one zooms
  the grid; it returns to sections ~1.5 s after scrolling stops.
- iPad: `PadHomeView` shows the spell deck as a 2-column grid in place of its cards; the sidebar hides People / Places
  with no data, as the dial does. Hero variants unchanged.

### Task 7: Clean up and docs — **done** (2aae499 (code) plus docs outside the repo)
- Delete code no longer used (only after checking with `grep`, and list what was removed in the commit message).
- Update `docs/v1-spec.md` §4 (bar) and §5.2 (Home) to describe what was built; code notes `HomeScreen`, `AppShell`,
  `Router`, `AllPhotos`, a new `Spells` note linked from `_Index.md`.

---

# Spells v2: rethink (started 2026-12-21)

The app has no users yet, so every spell may be redone or redesigned from scratch. Order of work:

1. **Home + how spells look:** pick a layout for the deck (canvas row "Home + spells — layout options").
2. **Then each spell, one at a time:** review what it does, design its card, build it.

**Spells are Home's doors.** Since d537b83 the Home bar is search only, so Home reaches People, Places and Play
through spells. Decide whether hiding a door spell is allowed, or whether doors live somewhere else too.
One impossible day can't be reached from Home today.

## The set (all to be reworked)

| Spell | Status | Data (all already loaded, no new endpoints/permissions) | Opens |
|---|---|---|---|
| Years ago today | built, rework | assets on today's month/day, earlier years | Viewer |
| People over time | built, rework; door | `PeopleStore.named` | People |
| Last trip | built, rework; door | `LibraryIndex.lastTrip` | Places at that trip |
| Live portraits | built, rework | Live Photos | Viewer |
| Color of your year | built, rework (weak tap action) | thumbhashes per month | All photos at that month |
| Play your library | built, rework: real card, or a link; door | videos + Live Photos | Play |
| Spin | built, maybe cut (overlaps Years ago today as the surprise) | 20+ assets | Viewer at a random day |
| Silver | new | `isFavorite`; ties to the heart "silvering" viewer idea | Viewer over favorites |
| Passport | new | `country` per asset; stamps in the photo-back postmark style | Places |
| One impossible day | new; door | GPS + time | One impossible day (5.7) |
| Wide world | new | `isPanorama` / `isPhotoSphere` | Viewer over panoramas |
| Golden hour | new | GPS + time, sun position computed on device | Viewer |
| Where it began | new | oldest asset, library size and age | Viewer at the oldest photo |

## Layout decisions so far (2026-12-21)

- The fan and day row stay as built; spells start below the fold.
- Out: SA (column of full-bleed scenes), SB (spellbook: too many swipes to reach a spell).
- SC (today's reading): the idea of three drawn for today is interesting, but not hiding every other card.
- Favorites: SD (bento, today's spell big) and SE (sky of stars).
- Idea: Hold to arrange offers more than one layout. Then each spell needs art at a few sizes (tile, wide, large, star).
- New options to review: SF sky that blooms, SG cabinet of curiosities, SH orrery, SI rolodex, SJ table of contents,
  SK full-screen stories.
- "Today's spell" rule (proposal): Years ago today if it has photos; else a spell with something new (trip just ended,
  new country, golden-hour photos last night); else rotate daily.
