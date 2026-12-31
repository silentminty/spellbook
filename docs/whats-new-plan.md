# Plan: What's new

Builds [whats-new.md](whats-new.md), which is the source of truth. One task, one commit on `ipad`. No server calls, no new
dependencies.

## Task 1: Everything

- **Rules, pure and tested:** `Derive/WhatsNew.swift`, a `nonisolated enum WhatsNew` with the entries, the log and these rules.
  Tests in `SpellBookTests/WhatsNewTests.swift`.
  - Compare versions number by number: 1.10 is newer than 1.9, and 1.0 equals 1.0.0.
  - At launch: from the app's version, the seen version (or none), signed in or not, and saved photos or not, get the entry to
    show or nothing, and whether to save the current version as seen. Test every case under "When it shows".
  - The newest entry and the earlier ones for a version. An entry newer than the app never shows.
  - Choosing photos: favorites, then newest; what is left out; no repeats; how many are missing.
  - The log itself: newest first, no version twice, two or three things each (none for 1.0, which is only an earlier update), no empty text.
- **Launch:** `AppModel.start()` works it out once, before it makes a session (a session creates `Caches/timeline`), and keeps
  the entry waiting. Taking it hands it out once, so two windows don't both show it, and saves the version as seen.
  Signed-out people with a seen version keep the entry until they have signed in.
- **Showing it:** `RootView`. Home in front is `router.showsRoot(of: .home)`, with `router.arrangingHome` false and the scene
  active. Wait a second in a cancellable task and check again before taking the entry. Pass the environments the covers there
  pass. The Viewer and Search must still open normally after the sheet closes.
- **The sheet:** `Features/WhatsNew/WhatsNewSheet.swift`. Use `titleStyle`, `Tokens`, `AssetImage` (with `maxPixel` for the
  small fans) and `Motion`. Favorites come from `session.library.assets` if they are loaded, the newest from
  `session.timeline.loadedAssets`; don't wait for either. Read sample photos away from the main thread, as `ConnectBook` does.
- **Settings:** the row in About, with `navRow`.
- **Simulator testing:** `-debugRoute whatsnew` opens the sheet, in `RootView.debugRoute`, `#if DEBUG` like the others.
- Run swift-format, then commit.

Say in the report what wasn't tried.
