# Plan: Charms on iPad

Builds [home-table-ipad.md](home-table-ipad.md), which is the source of truth. **One task per session**, in order. Each ends with the
tests for what changed, all unit tests once, swift-format, a commit on `v1` and a report.

The iPhone must look and behave exactly as it does now, in both layouts.

## Where things are

- **Root:** `App/RootView.swift` picks `PadRootView` (regular width) or `PhoneRootView`. The sidebar and today's Search button are in
  `App/PadRootView.swift`; its rules are `SidebarSections` in `Derive/DialSections.swift`.
- **Layout choice:** `SpellLayoutStyle` and `SpellPreferences.layoutStyle` in `Derive/Spells.swift`, `SpellDeck.setLayout` in
  `Features/Home/Spells/SpellDeckHost.swift`, picked in `Features/Home/HomeView.swift`. Synced by `Data/SyncPreferences.swift`.
- **The iPhone's table:** `Features/Home/Table/TableHomeView.swift` (`TableHomeView` gathers the data, `TableBoard` scrolls, wakes and
  edits), `TableLamp.swift` (light and levels), rules in `Derive/SpellTable.swift`, `TableScrolling.swift`, `TableMoves.swift`.
- **Holding and dragging:** `Features/Home/HomeHold.swift`. **Edit bar:** `HomeEditControls` in `HomeEditBar.swift`.
- **Opening pages:** `TableSubjects.open`, `SpellCaster`, and `Router.push`, `leave`, `pop`, `swapPages`. `TileFlight.swift` shows how a
  picture of a page is laid over the window while the pages change underneath. It stays iPhone only.

## Task 1: No sidebar, and the iPad's own layout choice

- `PadRootView` becomes one full-width navigation stack on Home. Remove the sidebar, `SidebarSections` and whatever only they used (search for
  each first), with their tests. Keep `assetInspector`.
- Round Search button at the bottom right of Home, hidden while Home is edited. ⌘F works on every page. Every pushed page must have a way
  back; check the ones that were sidebar sections until now (All photos, People, Atlas, Trash).
- A window changing between compact and regular width keeps a sensible page, as in the spec. That rule is pure and tested.
- The iPad's layout choice under a key of its own, not synced, Charms when nothing is saved. On iPhone nothing changes: the same key,
  synced, Bento when nothing is saved. Tested for both.
- Task 2 enables the layout switch in regular width.
- A very wide iPhone on its side also has regular width: no sidebar there either, and its Home stays as it is.
- Update the places in `docs/v1-spec.md`, `docs/architecture/` and the spell files that describe the sidebar as current. Leave old plans alone.

## Task 2: The table and its lamp

- **Pure rules, tested,** in a new file in `Derive/`: the two arrangements for a window size, places that were moved, which object has the light
  (from the edges, with the stickiness), how bright each one is, and whether a name goes under or above. Test that every spell in
  `SpellID.activeOrder` has a spot in both arrangements, that objects stay in the window from 744 × 1133 to 1376 × 1032, and that a lamp
  on any object's center gives that object the light.
- **The page:** a board of its own for iPad beside `TableBoard`. First move what both need out of `TableBoard` (the objects, their names
  and lines, the VoiceOver actions, the minuses, the edit controls) so nothing is written twice. Don't put iPad branches through the
  iPhone's scrolling code.
- Light, waking, touch, pointer, Pencil hover, holding, editing and saved places as in the spec. The first version starts on Today,
  without the round.
- Look for objects that wait for `onScrollVisibilityChange`, like the projector: without a scroll view it never fires. On iPad they count as visible while
  Home is.
- The lamp's drag must not open the button it started on, must leave the pile its sideways swipe, and must fail once a hold has lifted
  something.
- Home has no pull to refresh here, because nothing scrolls. The minute's refresh in `HomeView` stays.
- Turn on Charms and the switch on iPad.

## Task 3: The welcome round, and pages that open out of their objects

- The round as in the spec. Its order and what ends it are pure and tested. Its state lives as long as the app does, not the view.
- The opening and closing hole. One small type owns the picture over the window and its mask; pages don't need to know about it. It
  must never leave the picture behind or block touches when the page is changed by something else meanwhile (a deep link, signing out, the app
  going to the background, the window changing size).
- The Settings switch on iPad.
- Update `docs/spells/home-table.md` where it says what iPad does, and the status below.

## Status

- Task 1: done 2026-12-27. Still to try on an iPad.
- Task 2: implemented 2026-12-27. Simulator tests and iPad interaction checks remain.
- Task 3: not started.
