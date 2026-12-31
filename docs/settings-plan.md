# Plan: Settings, and sign-in in landscape

Builds [settings.md](settings.md), which is the source of truth; [connect.md](connect.md) for the book and everything about signing in. **One task per session**, in
order. Each ends with the tests for what changed, swift-format, a commit on `ipad` and a report that says what wasn't tried. The full unit tests run once, at the end of Task 3.

## Where things are

- **Sign-in:** `Features/Connect/ConnectView.swift` (pages, `content(height:scale:)`), `ConnectBook.swift` (book and photos, placed for 390 × 844), `ConnectModel.swift`,
  `PermissionList.swift`.
- **Settings:** `Features/Settings/SettingsView.swift`, opened as `Route.settings` (`App/Router.swift`, `App/RootView.swift`).
- **The account button:** `AccountMenu` in `Features/Home/HomeView.swift`, also used by `PadBentoView.swift`.
- **Signing out:** `AppModel.disconnect`, which goes through `.launching` to `.connect`.
- **Data:** `LibraryIndex.homeCandidates`, `homeOverride`, `detectedHome`; `KeyPermission` and `ImmichClient.permissionStatus()`; `SyncStore`; `TrustStore`; `TileMotion`.

## Task 1: One book for both, and sign-in in landscape

- A pure rule in `Derive` gives, for a window size, the layout (phone, portrait, landscape) and the book's middle and scale for each state, for sign-in and Settings.
- `ConnectBook` takes a placement and whether the photos are out, in the book or opened, instead of a sign-in page, so Settings can use it.
- Sign-in's landscape layout. One view tree for both layouts, so turning the iPad keeps the text and the focus.
- **Tests:** iPhone and portrait give today's numbers; landscape as in the spec from 1000 × 700 to 1376 × 1032; the book and photos stay inside the window and off the right
  side; which layout 744 × 1133, 1032 × 1376 and narrow windows get.

## Task 2: Settings, the list and its pages

- `SettingsView` becomes the list and pages of the spec. Split it: the frame with the book, the list, and one file per page. The old sections go.
- Lines, values and the server line are a plain type made from plain values, so tests can reach them.
- All pages work completely, with plain content where Task 3 brings a drawing: candidates as lines, `PermissionList` for the key, switches.
- Back, swipe, Esc, focus, sample photos, Developer.
- **Tests:** the lines and values in each case of the spec's table, with sample photos and with Developer; the server line's order; one and several missing.

## Task 3: The drawings, signing out and the way in

- The map with its lights and house, the ring of keys (it replaces `PermissionList` on this page), the cloud with its threads, the growing tile.
- Signing out as in the spec. A rejected key still goes to sign-in's key page with its message.
- The account button opens Settings; `AccountMenu` becomes that button.
- **Tests:** the ring's places (every key at least 44 pt to tap, none on top of another at the sizes used), the map's region for one, close and far-apart
  candidates, and for candidates on both sides of the 180° meridian.
- **Docs:** `connect.md` (landscape, and its lines about Settings), 4 and 5.2 in `v1-spec.md` (the account menu), and the status below. Then the full unit tests, once.

## Status

- Task 1: built.
- Task 2: built.
- Task 3: built.
