# Plan: iCloud sync

Trips and other things you set up on one device appear on your other devices. Photos never go to iCloud: they stay on
the Immich server, and only their Immich ids are synced.

Do **one task per session**, in order. Each task ends with: build check, tests written (run them where the sandbox
allows), commit on `v1` (only its own files and hunks, never push), report, stop. Test with the simulator and
`Tools/MockServer` only.

## What syncs

| Synced | Where it lives today | Cloud document |
| --- | --- | --- |
| Trips: name, dates, switches, added and removed photo ids | `Data/TripStore.swift` | account |
| Hidden trip suggestions | `Data/TripStore.swift` | account |
| Home location chosen in Settings | `LibraryIndex.homeOverride` | account |
| Home: spell order, hidden spells, layout | `SpellPreferences` in `Derive/Spells.swift` | shared |
| Home: where things lie on the Table (added 2026-12-24) | `TableMovesStore` in `Derive/TableMoves.swift` | shared |
| Renamed keys in Play your library | `play.label.<asset id>` in UserDefaults | shared |

**Not synced:** photos, videos, thumbnails, face crops and every other cache; the API key and trusted certificates (each
device signs in and trusts for itself); recent searches and recently opened people; grid level, Live Photo playback,
sphere tilt and developer settings; looked-up state names (each device can fetch them again).

## Decisions

- **`NSUbiquitousKeyValueStore`**, behind a small protocol so tests use an in-memory one. The data is a few hundred
  kilobytes at most, and this needs no CloudKit container, schema or push notifications. Limit: 1 MB for the whole app.
- **Local files stay the source of truth.** The app works the same with no iCloud account, offline, or with sync off.
- **The account document is keyed by the Immich user id alone**, not the server URL: one device may use a local address
  and another a public one. Both devices must be signed in to the same Immich user.
- **The newest change wins, per item.** Two trips edited on two devices both survive; the same trip edited on both keeps
  the later edit whole. Deletions are remembered, so a deleted trip doesn't come back.
- **On by default**, with a switch in Settings.

## How it works

**Documents.** `Stamped<Value>` is `{ stamp: Int64, value: Value? }`: milliseconds since 1970, and `nil` means deleted.

- `AccountDocument`: `version`, `trips: [String: Stamped<SavedTrip>]` by UUID string, `hiddenSuggestions: [String: Stamped<Bool>]`,
  `home: Stamped<GeoPoint>?`.
- `SharedDocument`: `version`, `spellOrder`, `hiddenSpells`, `layout` (each optional and stamped, raw strings, so a spell
  id this version doesn't know survives), `playNames: [String: Stamped<String>]`.

Cloud keys: `sync.account.<user id>` and `sync.shared` (keys may be at most 64 bytes). Values are JSON with sorted keys,
compressed with zlib. Missing keys decode to empty. A document with a higher `version` is neither applied nor overwritten.
Bytes that can't be decoded are ignored and replaced by the next push.

**Ledger.** The last document this device agreed on, saved atomically in Application Support, folder `Sync`. The account
ledger's file is named by a hash of **server URL + user id**, like the trips file it is compared with. The shared one is
`shared.json`.

**A pass** (on the main actor, one at a time, in this order):

1. *Collect*: compare the stores with the ledger. A new or different item gets stamp `max(now, old stamp + 1)`; an item
   alive in the ledger but gone locally becomes a deletion. Unchanged items keep their stamp.
2. *Merge* with the cloud document: per item the higher stamp wins. On equal stamps with different content, the greater
   encoded bytes win, with a deletion below any value, so every device picks the same one.
3. *Same trip added on two devices*: live trips with the same dates and the same name (ignoring case and outer spaces)
   become one. Keep the smallest UUID string and its switches, unite the added ids and the removed ids (an id in both
   counts as added), and give it the highest stamp of the group + 1. The others become deletions with that same stamp.
4. *Apply* to the stores, only where something differs. Then save the ledger. If applying or saving fails, don't save the
   ledger or push; the next pass tries again.
5. *Push* only if the result differs from what the cloud holds. This also repairs the case where two devices wrote the
   whole document at once and one write was lost.

Merging must give the same result in either order and when repeated.

**First pass on a device (no ledger).** Items that already exist get stamp 1 on iPhone and 0 on iPad, so an iPhone's
existing choices win over an iPad's, and anything really edited later wins over both. Nothing is a deletion. Settings
never changed on this device (no saved value) produce no item.

**Never mistake lost data for deletions.** If the trips file is missing or unreadable when it is loaded, delete the
account ledger before the first pass: the trips then come back from iCloud. `TripStore` exposes whether it loaded an
existing file.

**When a pass runs.** At sign-in or launch once the user id is known, on every local change (gathered for about a
second), on `didChangeExternallyNotification`, when the app becomes active (call `synchronize()` first), and at once when
the app goes to the background with a change waiting. Every pass handles every reason for the notification, including
initial sync and account change. On a quota violation keep the local data and show the message below. Sign-out, a
rejected key and switching user stop the old session's passes; a late one must never write to another account.

**Switch off:** no reading, no pushing; local data and what is in iCloud stay. **On again:** a normal pass, so changes
made meanwhile count as made now.

## Tasks

### Task 1: Rules and engine (nothing visible, not connected to the app)

- `Derive/SyncDocuments.swift` (pure): the types, collect, merge, same-trip rule, encode and decode. The clock and the
  first-pass stamp are passed in.
- `Data/SyncStore.swift`: cloud protocol with the iCloud implementation, ledger files, and `@Observable` `SyncStore` with
  `start`, `stop`, `changed`, the pass, the switch (`sync.enabled`, default on), `lastReceived: Date?` and `problem`
  (`full`, `newerVersion`). It reads and writes the stores through closures or a small protocol so tests need no server.
- `TripStore`: one atomic `replace(trips:hiddenSuggestions:)` for the apply step, which skips the write when nothing
  differs, and the "loaded an existing file" flag. Its file format doesn't change.
- Tests, with two or three simulated devices over one in-memory cloud: add, edit and delete each way; different trips
  edited offline on both; same trip edited on both; edit against deletion; a deleted trip stays deleted; a lost
  whole-document write repairs itself; clock running behind; equal stamps; merge in either order and repeated; same trip
  on both devices, also with three; iPhone wins the first pass; untouched settings don't overwrite; two server URLs with
  one user id, switching between them; two users stay apart; damaged and missing trips file restore instead of delete;
  unknown spell id survives; newer version untouched; damaged cloud data; switch off and on; failed apply; no push when
  nothing changed; 200 trips with 5,000 photo ids in total stay below 400 KB encoded.

### Task 2: Connect it, Settings, project setup

- `Config/SpellBook.entitlements` with `com.apple.developer.ubiquity-kvstore-identifier` =
  `$(TeamIdentifierPrefix)$(CFBundleIdentifier)`, and `CODE_SIGN_ENTITLEMENTS` for the app target in Debug and Release
  (`project.xcproj`). No CloudKit, no background modes.
- Start it from `AppModel` for real sessions, not from `Session.init`, so tests that make a `Session` never touch iCloud.
  Observe the changes of the trips, hidden suggestions and home location; call `changed` from `SpellArrangeView`'s saves
  and `PlayLibraryModel.rename`.
- Received changes show without a relaunch: Trips, Places and Home's Trips card already follow `TripStore`; make
  `SpellDeckView` re-read its order, hidden spells and layout, but not while Arrange is open (an open Arrange keeps
  working on what it shows; re-read when it closes). Play your library may show new names the next time it opens.
- A trip deleted elsewhere while its page is open: the page behaves as after "Remove trip". No sheet may crash or bring
  the trip back; saving an edit to a deleted trip just closes the sheet.
- Settings: a section "iCloud" after "Account", in the page's existing style. A switch "Sync with iCloud" (44 pt,
  VoiceOver label and value), then "Trips, your home location, how Home is arranged and key names. Photos are never sent
  to iCloud." Below it "Last change received" with a relative time, or "Nothing received yet". Problems replace that line:
  "iCloud storage for SpellBook is full. New changes stay on this device." and "Another device has a newer SpellBook.
  Update this one to sync."
- README: what syncs and what doesn't, and in "Build and run" that iCloud needs a paid Apple developer team; with a free
  team, clear `CODE_SIGN_ENTITLEMENTS` and everything else works. `docs/v1-spec.md`: the Privacy line in section 9.
- Tests: an applied change bumps what `SpellDeckView` re-reads; a stopped session ignores late notifications.

## Rules for every task

- **Not ours:** the working tree has uncommitted edits in `README.md`, `App/Router.swift`,
  `Features/AllPhotos/JumpListView.swift` and `immich-nativeTests/BackTargetTests.swift`. Never commit or revert them. In
  `README.md`, commit only the task's own hunks (a patch with `git apply --cached`).
- No dependencies. American English. Nothing private in code, comments, tests or commits; don't log synced content.
- Swift files in `immich-native/` and `immich-nativeTests/` join their targets by themselves.
- If this document leaves a real decision open, stop and ask in the report.

## Check on real devices (after Task 2)

The simulator can't prove iCloud delivery. On an iPhone and an iPad with the same Apple Account and the same Immich user:
existing iPhone trips appear on the iPad; add, rename and delete a trip each way; rearrange Home; edit in airplane mode,
then reconnect. Delivery usually takes seconds, but iCloud decides when.
