# Spells

A spell does one thing with the library: it shows a tile on Home and usually opens a page. The specs are in
[docs/spells](../spells).

![The spells system](spells.svg)

## The parts

| Part | Where | Job |
|---|---|---|
| Identity | `SpellID` in `Derive/Spells.swift` | Raw value (saved and synced, so never change it), title, default order, `shelved` |
| Rules | `Derive/Spells.swift` and files such as `Derive/ByHeart.swift` | When it is available, what it picks. Pure and tested |
| Store, if it needs one | `Data/…Store.swift` | What it shows now, what it showed before. Created by `Session` |
| Tile | `Features/Home/Spells/…Card.swift` | Drawn in `SpellCardShell` at three sizes |
| Table object | `Features/Home/Table/Table….swift` | The same spell as a thing on the table, iPhone only |
| Page | `Features/Home/Spells/` or its own folder | Opened with a `Route` |

Spells with their own folder: Atlas, Daydream, Echoes, People, Wide world. The others are in `Features/Home/Spells`.

## From library to tile

1. `SpellDeckHost` watches the library's revision, the day, the named people, the trips and removed photos. When one of them
   changes, or the app goes to the background after a heart, it builds `SpellDeckData` off the main actor. That holds what the simple spells show, and a first answer to
   which spells are available.
2. `Session` gives the same library to the spell stores.
3. `SpellDeck.availability(_:)` starts with the answer in `SpellDeckData` and lets the stores correct it, because they know
   more (for example which wide photos have camera details).
4. `SpellPreferences` adds the user's order, sizes, hidden spells and layout.
5. `SpellBento.pack` puts tiles in rows (2 columns on iPhone, 4 on iPad), or `SpellTable` lays objects on the table.

A tap on a tile goes through `SpellCaster`, which gives a haptic and pushes a `Route`. The Table goes through
`TableSubjects.open`, so that the page opens on the photo the object shows.

## Availability

A spell without data isn't shown on Home. It appears in the tray of spells to add, with the reason ("Needs Live Photos").
A **shelved** spell appears nowhere. To shelve one, or bring it back, change `SpellID.shelved`; saved arrangements keep its
place. Echoes, Golden hour and Where it began are shelved now.

## Adding a spell

"Compiler" means the app won't build until you have added the case; "a test" means a unit test fails.

| Step | File | What tells you |
|---|---|---|
| Add the case, with a new raw value | `Derive/Spells.swift` `SpellID` | |
| Place in the default order | `Derive/Spells.swift` `defaultOrder` | A test |
| Title and availability | `Derive/Spells.swift` | Compiler |
| Usual tile size | `Derive/SpellBento.swift` `usualSize` | Compiler |
| Icon | `Derive/SpellLore.swift` `emblem` | Compiler |
| Tile | `Features/Home/Spells/SpellDeck.swift` `card` | Compiler |
| "More appear as your library grows" | `Features/Home/Spells/SpellDeck.swift` `hasLockedSpell` | **Nothing** |
| What a tap does | `Features/Home/Spells/SpellCaster.swift` `casts` and `cast` | Compiler |
| Object on the Table | `Features/Home/Table/TableHomeView.swift` `spellObject` | Compiler |
| Its line of text on the Table | `Features/Home/Table/TableSubjects.swift` `line` | Compiler |
| What a tap on the object opens | `Features/Home/Table/TableSubjects.swift` `open` | **Nothing** (it has a `default`) |
| Its spot on the Table | `Derive/SpellTable.swift` `rows` | A test |
| Page | `App/Router.swift` `Route` and `backTarget`, `App/RootView.swift` `RouteDestination` | Compiler, once the route exists |

With a store, also:

- create it in `Session.init`, and stop it in `Session.tearDown`;
- give it the library in one of the `observe…` methods in `Session`;
- let it correct the availability in `SpellDeck.availability(_:)` (`SpellDeckHost.swift`);
- if it should pick something new after the app was in the background, tell it in `RootView`.

Then add tests for the rules, data to the mock server if it needs any, a `-debugRoute` name, and a spec in `docs/spells`.
Shortening this list is [finding 3](findings.md#3-adding-a-spell-touches-about-fifteen-places).

## What pages have in common

- Back is at the bottom left (`BackOrb`), the page's own control in the middle, All photos at the bottom right
  (`TimelineOrb`), everything else at the top right.
- From a page about one photo, that photo flies into its tile in All photos (`PhotoFlight`).
- "Today" is wall-clock time. An asset's `localDate` is what the clock said where the photo was taken, kept in a GMT
  calendar (`LocalClock`). Use `LocalClock` for all of it, and never the device's calendar.
- Random picks take a seed (`SeededGenerator`), so tests can repeat them.
