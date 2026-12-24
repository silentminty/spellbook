# Plan: Home layout, the Table

Builds what `docs/spells/home-table.md` describes; that document is the source of truth. Do **one task per session**, in order.
Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with `Tools/MockServer` only.

**Only Sky, Book and Reading are removed (Task 1).** Bento, today's fan and the day row keep working and looking exactly as they do now.
Moving code so it can be shared is fine when behavior stays the same.

## Status

All six tasks done (2026-12-24). After Task 5 the rows were changed to zig-zag, see "Layout" in the spec. After Task 6 came one more
round: the pocket watch, the larger heart, locking on while scrolling, the thrown photo, more room above "Edit" and synced places (see
"Decisions" in the spec).

## Where things are

- **Shapes and colors:** `docs/mockups/spells/HomeTable.dc.html`. The array `O` holds each object's id, name, line, center x and y, width, height
  and tilt on a 390 pt wide table. Each object's drawing is the SVG under `o.<id>`; copy its geometry and colors into SwiftUI
  `Path`/`Shape`/`Canvas`. The `lens` object is left out.
- **Layout choice:** `SpellLayoutStyle` in `Derive/Spells.swift` (`available(isPhone:)` feeds the switch, `shown(isPhone:)` picks Home's
  page), `title` and `LayoutPreview` in `Features/Home/Spells/SpellArrange.swift`, saved by `SpellPreferences` and synced as a plain string.
- **Home:** `Features/Home/HomeView.swift` (`HomeData`, `phone`, `HomeHeader`, `FanStackHero`, the refresh tasks that must keep running
  for every layout). iPad is `PadHome.swift`.
- **The deck:** `Features/Home/Spells/SpellDeck.swift` has `SpellDeckData` and the Bento. `SpellDeckHost.swift` has what both layouts
  share: `SpellDeck` (data, `availability` with the stores laid over it, opening Arrange) and the modifier that fills it.
- **The table:** rules in `Derive/SpellTable.swift` and, for what the objects draw and when they move (`TableWake`),
  `Derive/TableArt.swift`; the page and one file per object in `Features/Home/Table/`. `TableSubjects.swift` there has each spell's
  data line and how its page opens.
- **Opening pages:** `SpellCaster.swift`. Look at each Bento card for how it passes the subject it shows.
- **Data lines:** `SpellSubtitle.swift` and each Bento card's kicker line.
- **Subjects:** `session.echoes`, `session.byHeart`, `session.spin.current`, `session.daydream`, `session.atlas`, `session.wideWorld`, `session.people`,
  `LivePortraits.todaysPortrait`, `LenticularFrames` (`LenticularPlate.swift`), and `palette`, `yearsAgo`, `tripStory` in `SpellDeckData`.
- **Images:** `AssetImage`, `PeoplePortraitImage`. **Motion:** `DesignSystem/Motion.swift`. `HomeScrollActivity` in `DaydreamCard.swift` says when Home scrolls.
- The search button floats over Home in `App/DialBar.swift` and stays.

## Tasks

### Task 1: Remove Sky, Book and Reading
- Delete the three layouts: their views, rules, tests, `LayoutPreview` drawings, `SpellLayoutStyle` cases, and the code in `SpellDeck.swift` that only
  they use. Then delete what nothing uses anymore: search for each type and helper first (for example the `spellBookArt` environment value and
  the drawings the cards make only for it, `SpellLore` captions, `BookLoop`). Keep whatever Bento, Arrange, the spell pages, the back buttons or the put-away
  spells (Golden hour, Where it began) still use, such as `SpellLore.emblem` and `StandInSpellCard`.
- A saved or synced `sky`, `book` or `reading` shows Bento, tested. Syncing must not crash or lose other values because of it.
- With one layout left, Arrange shows no switch until Task 2 adds the Table. Keep the switch's code, driven by `available`.
- Bento must look and behave exactly as before. Update `docs/v1-spec.md` (5.2 and other mentions). Old plan documents stay as history.

### Task 2: The table, its light, the pile and the box
- **Pure rules** in `Derive/SpellTable.swift`, `nonisolated`, tested. `TableObject` is Today, All photos or a spell. Given which objects are
  there and the table's width: each object's center, size and tilt, the table's height, rows that close up, and a lone object in the middle.
  Also the awake object for a scroll offset and viewport height; test that **every** object wakes at some offset, in order from top to
  bottom row, for a small and a large iPhone, with all objects and with only a few.
- **The layout choice:** `SpellLayoutStyle.table`, titled "Table", offered in Arrange on iPhone only (iPad has only Bento, so no switch). On iPad `.table` shows as
  Bento. The switch reads Bento · Table. Add its `LayoutPreview` (a pile, a dot of light, two objects). Update the tests that list the layouts.
- **Switching:** Home changes between the table and today's page when Arrange closes and when a synced choice arrives.
- **The page** in `Features/Home/Table/`: table surface, light, header, scrolling, waking, name and line, the bare-table hold and the
  "Arrange" button. Use `onScrollGeometryChange` reduced to the awake object, so scrolling alone never re-renders.
- **The pile and the box** as finished objects. The pile cycles through all of the day's photos like `FanStackHero`, whose swipe must not
  block vertical scrolling. The box takes the newest photo of up to three years.
- The other spells are stand-ins for now: a 72 pt glass disc with the spell's emblem, at its right spot, that wakes, shows its name and opens
  its page.

### Task 3: Six objects
- Calendar, radio, locket, globe, strip and color fan replace their stand-ins, one file each in `Features/Home/Table/`. Each is a view that gets its subject
  and `awake`, and draws a finished still picture when asleep.
- The radio must not play a sound or move Echoes to another station. The globe is a drawn picture (one still image of the earth with the user's lights,
  made once off the main actor and moved sideways inside the circle), not a second SceneKit or map view.
- The current favorite is the one By heart has now; the table doesn't bring a new one. If the Bento tile is what normally moves it on, the table may do the
  same once per app opening, through the same store call.

### Task 4: Five objects
- Projector, gilt frame, map, day wheel and glass ring, with the same rules.
- The frame reuses `LenticularFrames`, decodes only when awake, and stops when it sleeps. The ring is the panorama in two clipped bands
  (far side, then the near side at half strength over the figure), moved sideways, no SceneKit. The projector's lamp is a drawn cone. The map's route is
  the trip's own, simplified, fitted on the paper.
- Each has a good picture for missing data: no trip, a photo that doesn't load, no portrait frames.
- Remove the stand-in discs if nothing uses them.

### Task 5: Picking things up and editing
- Touch and hold, moving, scrolling along at the edges, putting down, and saved places. Saved as a distance from the object's own spot in
  390 pt units, on this device, not synced. The rules (clamping to the table, stacking order, unknown ids ignored) are pure and tested.
- Use a `UILongPressGestureRecognizer` through `UIGestureRecognizerRepresentable`, so vertical scrolling and taps keep working, and a hold on an
  object never also starts editing.
- "Editing the table" in the spec: the edit bar, the minus, the tray of hidden spells and Tidy up. Build the bar and the tray so Bento can use
  them too (`home-bento-arrange.md`). The table no longer opens the old sheet; Bento still does, until that plan's Task B deletes it.

### Task 6: Finishing
- VoiceOver, Reduce Motion, larger text for the names, landscape on a phone (the table is centered at most 520 pt wide).
- **Smoothness pass:** go through every rule under "Smoothness" in the spec, and check with Instruments or signposts on the simulator that sleeping objects
  don't update while scrolling. Report what you measured, not what you expect.
- Docs: `docs/v1-spec.md` 5.2 (two layouts, Bento and the Table), and this plan's Status.
