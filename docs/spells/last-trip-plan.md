# Plan: Last trip, your trips

Approved 2026-12-22. **All five tasks were built on 2026-12-22**; "Where things are today" describes the code before
them. Builds what `docs/spells/last-trip.md` describes; that document is the source of truth. The pop-up
map page and Bento tile already exist (commit `8381618`) and keep their design.

Do **one task per session**, in order. Each task ends with: build check, tests written (run them where the sandbox
allows), commit on `v1` (only its own files and hunks, never push), report, stop. Use the simulator with
`Tools/MockServer` only. No simulator screenshots: the owner tests on the devices.

## Where things are today

- `Derive/TripStory.swift`: `LastTrip` (which detected trip to show; goes away) and `TripStory` (a trip day by day).
- `Derive/TripBoard.swift`: `TripBoard` (geometry of the map) and `TripCutout` (land from map pixels).
  `Media/TripMapArt.swift`: Apple Maps picture to paper, cached.
- `Features/Home/Spells/TripView.swift` (page), `TripBoardView.swift` (map, shared), `LastTripCard.swift`
  (`TripPopUpCard` for Bento, `TripRouteCard` for the Book).
- `Features/Home/Spells/SpellDeck.swift` builds `SpellDeckData.trip`, `tripStory`, `tripBoard`; `SpellSubtitle.swift`;
  `SpellCaster.swift` pushes `Route.lastTrip(tripID:)`; availability in `Derive/Spells.swift`.
- `Derive/Derive.swift`: `Trip`, `TripDetector`, `HomeLocator`. `Data/LibraryIndex.swift`: `trips`, used by
  `Features/Places/PlacesModel.swift`, `App/PadRootView.swift`, `Features/ImpossibleDay/ImpossibleDayView.swift`.
- Month strip: `Features/Home/Spells/LivePortraitsRuler.swift` and `LivePortraitScrubMap` in `Derive/LivePortraits.swift`.
- Details with the state name: `ImmichClient.asset(_:)`, `ExifDTO.state` in `API/DTOs.swift`.
- Per-account file example: `Data/YearsAgoTodayPeopleStore.swift` (a cache; trips must not live in Caches).
- Tests: `immich-nativeTests/LastTripTests.swift`, `DeriveTests.swift`, `SpellsTests.swift`, `SpellCasterTests.swift`.

**Not ours:** the working tree has uncommitted edits by someone else in `README.md`, `App/Router.swift`,
`Features/AllPhotos/JumpListView.swift` and `immich-nativeTests/BackTargetTests.swift`. Never commit or revert them. When a
task edits `Router.swift`, commit only its own hunks (a patch with `git apply --cached`).

## Rules for every task

- Libraries have 30,000 to 100,000 photos: whole-library work runs off the main actor in about one pass over sorted
  data; no nested loops over all photos.
- No dependencies. American English. Nothing private in code, comments, tests or commits.
- Local days always through `LocalClock`. VoiceOver, Reduce Motion and 44 pt targets as in the spell document.
- If the document leaves a real decision open, stop and ask in the report.

## Tasks

### Task 1: Rules, storage and test data (no UI)
- `Derive/SavedTrip.swift`: `SavedTrip` (UUID id, name, startDay, endDay, `includesUnplaced`, `includesPlane`,
  `addedAssetIDs`; `Codable`, `Sendable`, tolerant of missing keys).
- `Data/TripStore.swift`: observable, on `Session`. Load, add, update, remove, `last`, trips oldest first, hidden
  suggestions. JSON with a version number in Application Support, atomic writes, one file per server + user id (hashed
  name). Remember the user id per server so it also loads offline. An unreadable file is renamed aside, not overwritten.
- `Derive/TripSuggestions.swift` (pure): usual places, plane photos, stretches, parts, on the way, and names, exactly as in
  "Suggestions". Names take a `[city + country: state]` table, so they can be recomputed when states arrive.
- `Data/PlaceStates.swift`: looks up and remembers states, one photo per city, at most 4 requests at once, only for the
  cities it is asked about. Failures are not remembered.
- `TripStory.build` from a `SavedTrip` ("What belongs to a trip"), with parts, a friends group for added photos dated after
  the trip, and plane photos kept out of names, places, covers and route. Keep the present callers working.
- `Tools/MockServer/server.py`: an Alaska trip as in the document's test case (photos from the plane between the stops,
  a few hours in Denver, five Alaska cities on different days, some photos without a location during the trip and in the
  week after), and `state` in asset details. Update its README.
- Tests for each rule: old home, second home, yearly vacation spot, quiet days, two trips to one city in a year, single
  plane photo, burst of plane photos, gate photos not counted as plane photos, both Alaska cases, names, overlaps, first
  and last day at a usual place, store round trip, damaged file, and a 100,000-photo library in a few seconds in Debug.

### Task 2: Your trips on the page and on Home; Add a trip; Check the trip
- `TripView`, `SpellDeck`, `SpellSubtitle`, `SpellCaster` and availability use `TripStore`. `Route.lastTrip` carries the
  saved trip's id. Remove `LastTrip` and tests that only covered it.
- Add a trip and Check the trip as in the document, including search, Choose dates myself, live preview, Edit trip and
  Remove trip. Leave the "saved after you got home" row for Task 3. The trip arrows stay until Task 4.
- The empty Home tile at the three Bento sizes, and the empty line for Book, Sky and Reading.

### Task 3: Photos from friends
- The From friends picker (nothing selected at first), its row in Check the trip, its entry in the … menu, and the
  friends tab on the trip page.

### Task 4: Trip strip, Play and several parts
- Take a shared strip view out of `LivePortraitsRuler`, used by both spells. Live portraits must look and behave exactly
  as before; its tests stay unchanged.
- The trip strip replaces the arrows in the bottom bar; Play moves in front of the day numbers. Pure, tested strip layout.
- Small sheets and flight lines for other parts; the "Been somewhere?" line.

### Task 5: Places, sidebar and cleanup
- Places, the iPad sidebar and One impossible day use `TripStore`; a trip tapped in the sidebar still opens Places on it.
- Remove `LibraryIndex.trips` and `TripDetector` when nothing uses them. Update `docs/v1-spec.md`.

## After each task (done by the reviewing session, not the builder)

Run the simulator tests, review the diff, install on the owner's devices (install only, never launch), and update the
code notes.
