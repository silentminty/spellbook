# SpellBook architecture

How the app is built, for someone who wants to understand it or contribute. These pages describe the code as it is, not as
it should be. What could be better is in [findings.md](findings.md).

SpellBook is an unofficial Immich client and is not affiliated with Immich or FUTO.

## In one minute

- One SwiftUI app for iPhone and iPad, with UIKit where a screen needs it (the All photos grid, some gestures). No
  third-party dependencies.
- After you connect, one **`Session`** object owns everything for that server: the API client, the image pipeline and all
  stores. Signing out throws it away.
- The server's timeline is loaded month by month into **`TimelineStore`**. **`LibraryIndex`** turns all months into one
  list of the whole library.
- **Spells** are small features that each do one thing with the library (Trips, Atlas, Daydream and so on). Home shows them
  as tiles (Bento) or as objects on a table (Table).
- Everything runs on the main actor unless it says otherwise. Heavy work is moved off it explicitly.
- Photos never leave the Immich server. Trips, saved days and the Home arrangement can sync through iCloud.

![The app's layers and which may use which](layers.svg)

## Pages

| Page | Read it to learn |
|---|---|
| [Layers](layers.md) | What each folder is for, and what it may use |
| [App, session and navigation](app-and-session.md) | How the app starts, who owns which state, how screens open |
| [Data flow](data-flow.md) | How a photo gets from the server to the screen, edits, errors, offline, concurrency |
| [Saving and sync](saving-and-sync.md) | What is stored where, and how iCloud sync works |
| [Spells](spells.md) | How a spell is built, and a checklist for adding one |
| [Testing](testing.md) | Unit tests, the mock server, launch arguments |
| [Findings](findings.md) | The architecture review: what to improve, and what to keep |

## Where to start reading code

1. `immich-native/App/AppModel.swift` and `App/Session.swift`: start and ownership.
2. `App/Router.swift` and `App/RootView.swift`: every page the app can open.
3. `Data/TimelineStore.swift` and `Data/LibraryIndex.swift`: the library.
4. One spell from end to end. Spin is a good one: `Data/SpinStore.swift`, `Features/Home/Spells/SpinCard.swift`,
   `SpinView.swift`, and `immich-nativeTests/SpinTests.swift`.

What the screens should look like and do is in the [spec](../v1-spec.md) and in [one file per spell](../spells).

## Names you will meet

Some names in the code are older than the names in the app. The saved raw values must stay, because saved and synced
arrangements use them.

| In the app | `SpellID` case | Raw value |
|---|---|---|
| By heart | `silver` | `silver` |
| Atlas | `passport` | `passport` |
| Daydream | `impossibleDay` | `impossible-day` |
| Palette | `colorOfYear` | `color-of-year` |
| Trips | `lastTrip` | `last-trip` |
| Echoes | `play` | `play` |

Other words: a **bucket** is one month of the timeline (Immich's term). A **deck** is the set of spells on Home. To **cast**
a spell is to open it. A **shelved** spell is turned off in code but keeps its place in saved arrangements.

File paths on these pages are relative to `immich-native/` (the app's source folder) unless they start with `Tools` or
`immich-nativeTests`. Line numbers are from commit `ce86e49`.
