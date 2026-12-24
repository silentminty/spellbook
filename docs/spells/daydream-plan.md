# Plan: Daydream

Builds what `docs/spells/daydream.md` describes; that document is the source of truth. Do **one task per session**, in order.
Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with `Tools/MockServer`
only.

## Status

All five tasks complete. The three Bento sizes show the nearest photo and open Daydream at its capture minute.
The visible tile shares one wake-up schedule for the light, photo changes and the 5 AM reset. Arrange shows the arc.
The other Home layouts open at the photo closest to now. The bookmark saves a snapshot, and Saved days opens the shelf by year.
A saved day can be renamed, changed photo by photo, and removed.
Before the camera list is available, Home uses the timeline to rule out libraries that cannot qualify.
The camera list and paper check refine availability for everyone, independent of the people pick.

The developer test remains in `Derive/DaydreamStats.swift` and `Features/Settings/DaydreamStatsView.swift`.
The mock server supports camera and upload-date filters.

## Where things are

- The stand-in: `SpellID.impossibleDay` in `Derive/Spells.swift` (raw value `impossible-day` stays); its words in
  `Derive/SpellLore.swift` and `Features/Home/Spells/SpellSubtitle.swift`; its art in `StandInSpellCard.swift` and
  `SpellArrange.swift`; its tap in `SpellCaster.swift`. The page: `Features/Daydream/DaydreamView.swift`,
  `Route.daydream`, debug route `daydream`.
- The closest model for store, page and tile is Spin: `Data/SpinStore.swift`, `Derive/SpinRules.swift`, `SpinView.swift`,
  `SpinCard.swift`; the paper check is `Derive/SpinPhotoClassifier.swift`. Its observers are in `App/Session.swift`.
- The library: `LibraryIndex.assets` (newest first), `AssetActions.removedIDs` and `favoriteOverrides`. Wall-clock time:
  `LocalClock` and `Asset.localDate`.
- Search: `ImmichClient.metadataSearch`, `SearchFilterDTO` (`make = .init()` means "has a value").
- People: `PeopleStore.named` and `knownTimelineAssets(for:)` (no `/faces` calls), `PersonTimeline.Together` (With and Only).
  The panel and capsule: `Features/Atlas/AtlasPeoplePanel.swift` and `AtlasView.swift`. Share them, don't copy them.
- Sky colors by minute: `DaydreamTrack.sky(minute:)`. Orbs: `BackOrb` and `TimelineOrb` in `App/DialBar.swift`.
- Saved things that sync: `Data/TripStore.swift` and `Data/SyncStore.swift` (`docs/icloud-sync-plan.md`). The shelf:
  `TripsShelfView.swift`. Choosing photos: `TripPhotoGrid` and `TripPhotoChooser` in `TripFriendsPicker.swift`.

## Tasks

### Task 1: The shared camera list, the rules and the store
- **The shared list,** a store owned by `Session` and not named after Daydream: the ids of photos with camera details. It
  loads only when a spell asks; one request at a time with a short rest between pages; saved on the device per server and
  account, never synced. A top-up asks for photos added since the last one (`createdAt`, two days of overlap, because the
  server reads the details after the upload), at most once a day; the full list again after a month. It drops ids that left
  the library. A failed or canceled load keeps the old list and tries again later, not in a loop. Two callers share one load.
- **Pure rules** in `Derive/`: which photos count (images only, no trash, no WhatsApp file names where the name is known),
  the 12 parts of the day from 5 AM to midnight, years, neighbors, 40 minutes, favorites, the last 30 days' photos, the paper
  check with at most 3 tries per part, and the smallest day. The random generator and the check are passed in.
  The timeline has no file names: get the WhatsApp ones from two `originalFileName` searches ("whatsapp" and "-WA") with the
  camera filter as part of the shared list's load, and keep them out of the list.
- **The store,** shared by page and tile: today's day, the people pick, making another, the photo closest to a time, and
  which part of the day changes next. The finished day, the pick and recently used photos are saved on the device per server.
  It follows removals and hearts without making a new day; a removed photo just goes.
- Fast with 100,000 assets, off the main actor.
- **Name:** "Daydream", blurb "A day you never lived, made from your photos.", emblem `sun.horizon.fill`, availability by the
  spec. The tap still opens the old page until Task 2, and the stand-in art stays.
- Tests for each rule, a tiny library, one year only, no camera details at all, a failing check, top-up, monthly reload,
  a failed page in the middle, and midnight to 5 AM.

### Task 2: The page
- `Route.daydream` with its back target, opened from every Home layout. The photo, the melt, the sky line with sun and moon,
  time and place, play, people, Make another day, All photos, the Viewer, loading and empty states, Reduce Motion, VoiceOver,
  iPad. The bookmark and Saved days come in Task 4: leave them out.
- Dragging must hold 60 frames a second or more: two photos on screen at most, and no SwiftUI layout of the whole page per
  frame.
- Remove `ImpossibleDay` and what only it used; keep the sky colors. Update the debug route and the mock server's README.

**Looks from the mockup** (390 × 844): photos 520 pt apart, melting over 130 pt; photo height 610 pt; the fade into the sky
color starts at 360 pt and is full at about 600. The sky's colors at 42% brightness behind and below. Time 60 pt ultralight with
"am" at 24 pt, top 548; place 16 pt semibold, top 614. Sky line from x 20 to 370, horizon at y 692, the curve
`692 - 26 × cos((minute - 750) / 720 × π)`, dots 7 pt, sun 26 pt `#FFFBE8` to `#FFD36B` with a 92 pt glow, moon `#FFFFFF` to
`#C9D2EA`; sun from 6:30 AM to 6:30 PM. Touch area of the line: 92 pt high. A swipe settles in 0.26 s; play moves in 0.95 s and
rests 1.3 s.

### Task 3: The Home tile
- The Bento tile at its three sizes, and its small art in Arrange. It follows the real clock while Home is on screen, with one
  timer for the next change instead of a running one. A tap opens the page on the tile's photo. The Book and the other layouts
  keep the stand-in art.
- Nothing is fetched while the tile is off screen.

**Measurements from the mockup,** from the tile's top left. The sun's arc is half an ellipse, given as left end, baseline, width,
height: large (350 × 204) 28, 128, 294, 100; wide (350 × 104) 30, 62, 290, 44; small (169 × 160) 16, 92, 137, 70. Sun 26 pt on
large, 19 on the others. It runs from 6:30 AM to 7 PM; then the moon starts again at the left and crosses until 6:30 AM. The arc is
dotted, white at 60%.

### Task 4: Saved days
- The bookmark and the Saved days orb on the page; the store with sync, like trips: id, the date it was saved, optional name,
  people and With or Only, photo ids with the time it was changed; removed days must not come back from another device.
- The Saved days page and a saved day opened from it, as the spec describes. Strips use thumbnails and load as they scroll in.
- The top right buttons of a saved day: the bookmark until Task 5.

**Measurements from the mockups** (390 × 844 pt). The top orbs are 44 pt with 8 pt gaps and a 20 pt trailing
margin. From right to left at y 14, Saved days, bookmark, Make another day. A saved day has the bookmark
alone and a saved date below the title. The confirmation sits at y 68 for 1.5 seconds.

The shelf has 16 pt side margins and 130 pt of bottom clearance. The light title is 46 pt, the count 14 pt,
the year 30 pt. Strips are 358 × 128 pt with 22 pt corners, a 1 pt white edge at 20% opacity and six samples
about 60 pt apart, blending across 36 pt. Captions sit 6 pt below with 4 pt side insets, 16 pt bold for the
name or date and 12 pt for people and count. Rows are 16 pt apart. The year capsule is 48 pt tall with
64 pt per year. The bottom fade covers 150 pt. Text scales and captions stack when space is tight.

**Storage and sync.** Trips and days share the account file so one atomic write covers a sync pass. The
account document switches to version 2 with the first saved day and keeps that version for deletion records.
Version 1 clients pause account sync, including trips, until updated. Shared settings stay at version 1.
A device only drops missing photos from a day when its library was listed after the day last changed, so a photo it hasn't
heard of yet is never removed. It also waits while Undo is on screen, and ignores an empty library.
The shelf uses the save date for grouping. Opening a saved day uses the closest photo to now.

### Task 5: Changing a saved day
- The … menu: Rename, Choose photos, Remove from saved. Choose photos shares the trip grid, over the whole library by month, with
  the panel that shows the day filling up.
- **As built:** Done saves and swiping the sheet down cancels. A calendar button jumps to a year. Photos from before 5 AM can be
  chosen and sit at the start of the sky line. The grid has its own rows instead of the trip grid's, because it covers the
  whole library: rows are made off the main thread, and a tap only updates the tiles and the panel.
- Update `docs/v1-spec.md` (screens table, 5.2, 5.7, components, build order), `README.md` if it names the old spell, and this
  plan's status. Leave the developer test in place.
