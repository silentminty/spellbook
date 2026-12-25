# Coding practice findings

A review of the code's practices and organization at commit `73e5bf7`, most important first. Nothing has been changed: each
finding is a suggestion for the maintainer to accept, change or turn down. The conventions themselves are in the
[README](README.md).

The [architecture](../architecture/findings.md) and [performance](../review/findings.md) reviews come first. What they
already say is linked here, not repeated.

Paths are relative to `immich-native/`. Sizes: **small** is up to a day, **medium** a few days, **large** more than that or
best done in steps. How things were counted is [at the end](#how-this-was-checked).

| # | Finding | Size | Risk |
|---|---|---|---|
| 1 | [Sharing can leave photos out without saying so](#1-sharing-can-leave-photos-out-without-saying-so) | Small | Low |
| 2 | [Some failures are never shown](#2-some-failures-are-never-shown) | Small | Low |
| 3 | [There is no log](#3-there-is-no-log) | Medium | Low |
| 4 | [The build has 20 warnings](#4-the-build-has-20-warnings) | Small | Low |
| 5 | [Error messages meant for developers reach people](#5-error-messages-meant-for-developers-reach-people) | Small | Low |
| 6 | [Running the tests starts the real app](#6-running-the-tests-starts-the-real-app) | Small | Low |
| 7 | [No code style is written down or checked](#7-no-code-style-is-written-down-or-checked) | Medium | Low |
| 8 | [No view has a preview](#8-no-view-has-a-preview) | Medium | Low |
| 9 | [The design tokens are only half used](#9-the-design-tokens-are-only-half-used) | Medium | Low |
| 10 | [Waits that ignore cancellation](#10-waits-that-ignore-cancellation) | Small | Low |
| 11 | [Names and files that are hard to find](#11-names-and-files-that-are-hard-to-find) | Small | Low |
| 12 | [The app isn't ready for translation](#12-the-app-isnt-ready-for-translation) | Large | Low |
| 13 | [Stores publish their private bookkeeping](#13-stores-publish-their-private-bookkeeping) | Small | Low |
| 14 | [Text used where a type would be safer](#14-text-used-where-a-type-would-be-safer) | Small | Low |
| 15 | [Tests repeat their helpers, and a few depend on timing](#15-tests-repeat-their-helpers-and-a-few-depend-on-timing) | Medium | Low |
| 16 | [Unsafe concurrency marks without a reason](#16-unsafe-concurrency-marks-without-a-reason) | Small | Low |
| 17 | [More code nothing uses](#17-more-code-nothing-uses) | Small | Low |
| 18 | [Smaller things](#18-smaller-things) | Small | Low |

If only a few get done: 1 and 2 are bugs people can meet. 4 and 6 are quick. 3, 7 and 8 help contributors most.

---

## 1. Sharing can leave photos out without saying so

**What.** `ShareHelper.prepare` (`Media/ShareHelper.swift:6`) downloads the originals into one folder, then opens the share
sheet.

- Files keep the server's name. If two photos have the same name, the second replaces the first (`:13`–`:15`), and the same
  file is then in the list twice. `IMG_0001.JPG` from two phones is enough.
- Only the first 100 are taken (`:10`). Nothing says that the rest are missing.
- One failed download fails the whole share, and what was already downloaded is thrown away.
- Nothing in the app deletes the `share-…` folders. They stay until iOS clears the temporary folder.

This was found by reading the code; it was not tried out.

**Why it matters.** Someone who shares or saves photos thinks they have all of them.

**Suggestion.** Give a repeated name a number (`IMG_0001 2.JPG`), or put each file in its own folder. Say it when a selection is
too large, or remove the limit. Delete the folder when the sheet closes. The naming is a small pure function, so it can have
tests.

**Size:** small. **Risk:** low.

## 2. Some failures are never shown

**What.**

- **Sharing.** `ShareFlow` keeps the error, but each screen has to show it. Of the seven places that use `.shareFlow`, two do:
  People (`Features/People/PeopleView.swift:123`) and Echoes (`Features/Echoes/EchoesRadioView.swift:88`). In the Viewer,
  By heart, Wide world and both selection bars (`Features/Select/DeleteConfirm.swift:116`, `:246`) "Preparing originals…"
  goes away and nothing happens.
- **Search on iPad.** The iPhone layout shows the error with Retry, and "No matches"
  (`Features/Search/SearchView.swift:64`, `:74`). The iPad layout (`:37`–`:58`) has neither. A failed search looks like a page
  where nothing was searched.
- **The first load.** When the month list can't be loaded and nothing is cached, `TimelineStore.error` is shown by
  `TimelineGrid` (Trash and iPad Home) and Daydream. Home on iPhone leaves its message out on purpose when there is an error
  (`Features/Home/HomeView.swift:34`), and `LibraryGrid` (All photos) has no message for an empty or failed library. The
  banner in `App/RootView.swift:310` only covers a device that is offline, not a server that is down.

**Why it matters.** The app seems to ignore a tap, or to have no photos.

**Suggestion.** Show the share error inside `ShareFlowModifier`, once, and remove the two copies. Use one view for "error, Try
again" and "nothing found" in both search layouts. Give Home and All photos the same empty state as `TimelineGrid`
(`Features/AllPhotos/TimelineGrid.swift:199`).

**Size:** small. **Risk:** low.

## 3. There is no log

**What.** The app has no `Logger`, `os_log` or `print` for diagnosis (0 lines). At the same time many errors are dropped:

- `try?` is on 262 lines in 80 files. 49 are waits, and most others are caches or optional extras, where it is fine.
- A sync pass that fails is only a comment, "The next pass retries" (`Data/SyncStore.swift:243`).
- The camera list (`Data/CameraPhotoStore.swift:111`, `:143`) and the people of Years ago today
  (`Data/YearsAgoTodayPeopleStore.swift:87`) carry on without a word.

**Why it matters.** When someone reports "my trips don't sync", neither they nor a contributor can find out why.

**Suggestion.** Add one small file with `Logger` categories: network, sync, library, media. Start in the places where an error
is caught and not shown. Never log the API key, the server's address or file names, and leave values private, which is the
default for text. Then make it a rule that a `try?` outside a cache has a comment or a log line.

**Size:** medium in all, small to start. **Risk:** low.

## 4. The build has 20 warnings

**What.** A clean build of the app and its tests gives 20 warnings: 17 in the app and 3 in the tests.

| Kind | Count | Where |
|---|---|---|
| Main-actor state used outside the main actor | 6 | `App/RootView.swift:229` (2), `Features/Home/Spells/ByHeartCard.swift:130`, `Features/Home/Spells/LivePortraitsView.swift:138`, `Media/TripMapArt.swift:176`, `:177` |
| Deprecated API | 7 | `UIScreen.main` (`Features/Search/SearchView.swift:231`, `Features/Viewer/ZoomableImage.swift:81`), `interfaceOrientation` (`Features/Viewer/PhotoSphereView.swift:456`), `Text` + `Text` (`Features/Connect/PermissionList.swift:15`, 2), `placemark` (`Data/LandmarkLookup.swift:11`), `originalFilename` (`Media/LocalPhotos.swift:88`) |
| Different `weak` captures in nested closures | 2 | `App/AppModel.swift:89` |
| Leftover `??` and `await` | 2 | `Features/AllPhotos/LibraryTiles.swift:265`, `Media/ImagePipeline.swift:86` |
| Unused result | 3 | `immich-nativeTests/EchoesTests.swift:261`, `:268`, `:272` |

**Why it matters.** A new warning doesn't stand out among old ones. The first six are the kind a later Swift version may refuse.
`UIScreen.main` can also be wrong: in a narrow iPad window, Search works out the height of its results from the width of the
whole screen.

**Suggestion.** Fix them all in one change. The two `space` names can be `nonisolated static let`. `RootView` can read the
device type before the closure. The search grid can measure its own width. Once there is CI
([architecture finding 17](../architecture/findings.md#17-a-contributors-first-build-and-pull-request)), let it treat
warnings as errors.

**Size:** small. **Risk:** low. Check rotation in the photo sphere and the trip maps by eye.

## 5. Error messages meant for developers reach people

**What.**

- When the server's answer can't be read, the first 300 characters of Swift's `DecodingError` go into the message
  (`API/ImmichClient.swift:139`, shown by `:23`).
- `TripStore.TripError` has no text (`Data/TripStore.swift:6`), and the store also throws plain `CocoaError`s (`:80`, `:84`).
  Trips shows `error.localizedDescription` (`Features/Home/Spells/TripView.swift:444`, `TripChooser.swift:512`), which for
  `TripError` is a type name and a number.
- `(error as? LocalizedError)?.errorDescription ?? error.localizedDescription` is written out in four places
  (`Data/AssetActions.swift:191`, `Data/TimelineStore.swift:192`, `Features/Connect/ConnectView.swift:72`, `:112`). For a
  `LocalizedError` the second half already gives the same text.
- Text has two kinds of apostrophe: "Couldn’t" on 18 lines and "Couldn't" on 29.

**Suggestion.** Say "The server's answer couldn't be read. It may be a different Immich version." and put the details in the log
(finding 3). Make `TripError` a `LocalizedError`. Use `error.localizedDescription` everywhere and remove
`AssetActions.describe`. Pick one apostrophe.

**Size:** small. **Risk:** low.

## 6. Running the tests starts the real app

**What.** The unit tests run inside the app, and `MyApp.swift` starts it as usual: it reads the Keychain, signs in to the last
server and loads the library. During this review's test run the app tried to reach the server it was last connected to in that
simulator.

**Why it matters.** If a contributor ever connected that simulator to their own server, every test run contacts it. It also
makes tests slower and less predictable, since the app and the tests share the main actor.

**Suggestion.** Don't call `app.start()` when the app is only the host of the tests, for example when
`ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"]` is set. Keep it in one place, with a comment. The photo
flight tests need a window scene, so the scene itself must still open.

**Size:** small. **Risk:** low.

## 7. No code style is written down or checked

**Done:** the whole app was formatted once with `swift-format`; the settings are in `.swift-format`.

**What.** Newer files are calm and easy to read (`Data/SpinStore.swift`, `Data/WideWorldStore.swift`). Older ones are dense:

- two or more statements on a line with `;`: about 416 lines in 132 files
- lines over 120 characters: 989 in 192 files; over 160: 49 in 21 files
- several properties declared on one line

There is no format setting in the repo. Until this review there was no page with conventions either.

**Why it matters.** Contributors don't know which style to copy, and dense lines make changes hard to review.

**Suggestion.** `swift-format` comes with Xcode, so it isn't a new dependency. Add a `.swift-format` file with four spaces and
120 characters. Format the whole app once, in a commit with nothing else, and list that commit in `.git-blame-ignore-revs`.
Do it when no other branch is open, because it touches most files. If that is too much, format only files that are being
changed anyway. A trial run of its checks with 140 characters gave about 6,000 remarks, a third of them about indentation.

**Size:** medium. **Risk:** low for behavior, but it conflicts with any open work.

## 8. No view has a preview

**What.** 0 `#Preview`s in 195 views. 62 files take `Session` from the environment, and a `Session` can only be made with a real
client ([architecture finding 7](../architecture/findings.md#7-the-riskiest-stores-cant-be-tested-without-a-server)).

**Why it matters.** To see a change to a button, a contributor has to run the mock server and the app and open the right page.
For an app that is all about looks this is the slowest part of the work.

**Suggestion.** Start with what needs no session: `DesignSystem`, the orbs, `PermissionList`, and drawings that take plain values
(the Table's objects, `SpinTray`, `Postmark`). Later add a `PreviewModifier` that supplies a session with a few made-up photos,
once finding 7 of the architecture review makes that possible.

**Size:** small to start, medium for screens. **Risk:** low.

## 9. The design tokens are only half used

**What.** `DesignSystem/Tokens.swift` has what most views need, but many type the values out again.

| Value | Token | Typed out |
|---|---|---|
| Touch target of 44 | `Tokens.tapTarget`, 47 lines | 60 lines in 28 files |
| White with some opacity | `textSecondary`, `glassStroke` and others | 144 lines in 63 files |
| Corner radius | `Tokens.radius…`, 6 lines | 97 lines in 41 files, from 1 to 28 |
| Animation | `Motion.spring` and `.fade`, 109 lines | 111 lines in 39 files |
| Colors as hex numbers | a few | 275 lines in 67 files |

Most hex colors belong to one drawing and are fine where they are. These mean something and have no name of their own: error red is
`0xFF8A80` in 7 files, `0xFFB4A8` in 2 and `0xFF6961` in 3. "Granted" green, `0x30D158`, is typed out in 5 files.

The round glass button is the clearest case. Nearly the same block is written out 12 times in 7 files, for example
four times in `App/DialBar.swift` (`:168`, `:188`, `:208`, `:262`), and in `Features/Atlas/AtlasView.swift:411`,
`Features/Home/Spells/LivePortraitsStepCloser.swift:211` and `Features/People/PeopleView.swift:796`.

**Why it matters.** Changing the look means finding every copy, and the three reds are already different.

**Suggestion.** Make one `OrbButton(symbol:label:action:)` and use it everywhere. Add `Tokens.error`, `.success` and `.warning`.
Replace the 44s. Leave the rest until a file is changed anyway; don't make a token for a value used once.

**Size:** small for these three, medium for all. **Risk:** low. Choosing one red changes how some text looks.

## 10. Waits that ignore cancellation

**What.** `try? await Task.sleep` returns at once when its task is canceled, and the next line runs. 49 waits are written this
way, and 17 have no check in the two lines after. Several of those are fine: a time limit, a wait that must finish, Debug code.
These are worth changing:

- `Features/Search/SearchView.swift:347`: the placeholder moves on once more when it is canceled
- `Features/Viewer/PhotoBack.swift:194` and `Features/Viewer/PhotoSphereView.swift:85`: an animation starts on a view that is
  going away
- `Features/WideWorld/WideWorldPlacesView.swift:146`: its 50 waits all finish at once
- `Data/TimelineStore.swift:292`: `while openEdits > 0` would run without a pause. Its tasks aren't canceled today, so this is
  only a trap for later.

**Why it matters.** No visible bug was found. It is a trap that is easy to copy.

**Suggestion.** `do { try await Task.sleep(…) } catch { return }`, which the code already uses elsewhere
(`Features/Home/HomeView.swift:151`). For `TimelineStore`, let waiting code be woken by the last edit instead of asking every
100 ms.

**Size:** small. **Risk:** low.

## 11. Names and files that are hard to find

**What.**

- `Id` and `ID` are mixed: `personId` 83 times and `personID` 60; `assetId` 26 and `assetID` 146.
- `Session` is the signed-in account, a type inside `SyncStore`, and `ImmichClient.session` is a `URLSession`.
- A view called `WallHang` exists twice (`Features/Home/Spells/PaletteView.swift:33`, `Features/People/PeopleView.swift:65`), and
  so does a layout that wraps like text (`FlowLayout` in `SearchView.swift:374`, `CenteredFlowLayout` in `PeopleView.swift:960`).
- 23 files have no top-level type with their name. Some are good group names (`DTOs`, `Glass`). These mislead:

| File | What is in it |
|---|---|
| `MyApp.swift` | `ImmichApp` |
| `Derive/Derive.swift` | `GeoPoint`, `HomeLocator`, `AgeCalculator`, `GapBands` |
| `Features/AllPhotos/GridRows.swift` | `ZoomLevel`, `GridLayout` and more |
| `Features/Select/DeleteConfirm.swift` | also `SelectionBar`, `SelectionActions`, `SelectionDeleteFlow` |
| `Features/Home/Spells/SpellDeck.swift` | `SpellDeckView`, `SpellDeckData`, `SpellCardShell`. The `SpellDeck` class is in `SpellDeckHost.swift`. |

- General helpers live where they were first needed: `Array[safe:]` in `DesignSystem/AmbientBackground.swift:215`, `Haptics` in
  `Motion.swift:122`, `Toast` in `AssetActions.swift:3`, `NetworkMonitor` in `AppModel.swift:132`, `SeededGenerator` in
  `Spells.swift:334`, `GlassPillStyle` in `AllPhotosView.swift:193`.

Views shared between features and old spell names are in architecture findings
[9](../architecture/findings.md#9-shared-views-live-inside-one-features-folder) and
[13](../architecture/findings.md#13-old-spell-names-in-the-code). Very large files are in
[11](../architecture/findings.md#11-a-few-very-large-types-do-several-jobs).

**Suggestion.** Move and rename only, a few files per commit, so that history can be followed. Start with the table and the
helpers. One type per file isn't a goal: 112 files have one, and small types next to the one that uses them read well.

**Size:** small. **Risk:** low. Names in saved or synced data must stay as they are.

## 12. The app isn't ready for translation

**What.** The project turns on string catalogs, but there is no catalog, and almost nothing is marked for one (2 lines).

- Many texts are plain `String` values, which are never looked up in a catalog.
- Plurals are made by hand: `count == 1 ? "photo" : "photos"` or similar, 52 lines in 29 files.
- Sentences are glued together (`Data/AssetActions.swift`, `Features/Home/Spells/SpellSubtitle.swift`).
- Search understands English words only (`Features/Search/QueryParser.swift`).

Dates and numbers mostly go through formatters, which is good.

**Suggestion.** Decide first whether translations are wanted. If not, write "English only for now" in the README and stop here. If
so, start with the plurals and `SpellSubtitle`, add the catalog, and do one feature at a time. Until then, avoid new glued
sentences.

**Size:** large. **Risk:** low.

## 13. Stores publish their private bookkeeping

**What.** In an `@Observable` class every stored property is tracked unless it is marked `@ObservationIgnored`. `SpinStore`,
`WideWorldStore` and `SyncStore` mark their tasks and caches. `TimelineStore` has 11 private tracked properties, such as `byID`,
`inflight` and its tasks, and `PeopleStore` has 7, such as `assetCache`. Neither marks them.

Also, 14 of the 43 `@Observable` classes say `@MainActor`, half of them before `@Observable` and half after. It is already the
project's default.

**Why it matters.** A view that reads one of these while it draws is redrawn when it changes. `bucket(_:)`, for example, reads
`byID`. No case that costs much was found, and it wasn't measured, but the marks also tell a reader what is state and what is
bookkeeping.

**Suggestion.** Mark tasks and pure caches. Be careful with `byID`: check first that no view counts on it for updates. If one does, it
should read `revision`.

**Size:** small. **Risk:** low for tasks, medium for `byID` and `assetCache`, where a view could stop updating.

## 14. Text used where a type would be safer

**What.**

- The `face.read` permission is looked up by its text, then asked from the server, in three places
  (`Data/PeopleStore.swift:171`, `:200`, `:311`). Each is an extra request before the real one, every time.
- Settings keeps the detected home's name under the number `-1` in a dictionary (`Features/Settings/SettingsView.swift:69`,
  `:162`).
- Search filters are made with text such as `"desc"` (`Data/PeopleStore.swift:304`).
- `QueryParser` passes dates around as `(String, String, (Date, Date))` (`Features/Search/QueryParser.swift:77`).
- Saved keys have no common form: `spells.order`, `viewer.livePlayback`, `dev.homeHeroStyle`, `padHome.level`.

**Suggestion.** Add `KeyPermission.faceRead` and remember its answer for the session. Use a property for the detected home, enums
that encode to Immich's words in the DTOs, and a small struct in the parser. Don't rename saved keys: people would lose their
settings.

**Size:** small. **Risk:** low.

## 15. Tests repeat their helpers, and a few depend on timing

**What.** The tests are good ([what should stay](#what-is-good-and-should-stay)). Three things make adding one harder than needed:

- 31 private functions in 26 of the 59 files make a test photo, each a little different.
- `ByHeartTests` sets up and clears its `UserDefaults` in 10 tests. `WideWorldTests` does it once, in `init` and `deinit`.
- `ImagePipelineTests` waits 20 or 30 ms in five places and expects another task to have got somewhere
  (`immich-nativeTests/ImagePipelineTests.swift:43`–`:75`). Two tests with 100,000 photos have a time limit: 5 seconds
  (`SavedTripTests.swift:175`) and 15 seconds (`DaydreamRulesTests.swift:158`). All of these can fail on a slow, busy machine.

All 740 tests passed in this review's one run. Their times add up to 28 seconds, and the second of those limits belongs to the
slowest: `oneTownWithManyPhotosFailsQuickly` took 6.

**Suggestion.** Add one `TestAsset.swift` with a photo factory that has defaults for everything, and use it in new tests first. In
`ImagePipelineTests`, let the stub say when it was called, as `TimelineRefreshTests` does. Put the two tests with a time limit in
a suite of their own, so that they can be left out on a slow machine.
Which types have no tests is in [Testing](../architecture/testing.md).

**Size:** medium. **Risk:** low.

## 16. Unsafe concurrency marks without a reason

**What.** 7 types are `@unchecked Sendable`, and 3 values are `nonisolated(unsafe)`. All looked right when read. Three types explain
themselves (`Media/ImagePipeline.swift:10`, `Media/LocalPhotos.swift:121`, `Features/Atlas/AtlasLand.swift:12`), and
`Media/TripMapArt.swift:198` does so on its property. These don't say why they are safe:

- `ProxyResourceLoader` (`Media/VideoPlayerFactory.swift:29`) and its `key` (`:31`)
- `PaperCache` (`Media/TripMapArt.swift:228`)
- `SphereImage` (`Features/Viewer/PhotoSphereView.swift:146`)
- `greyCache` (`DesignSystem/AmbientBackground.swift:55`) and the ThumbHash cache (`Media/Thumbhash.swift:153`)

**Why it matters.** These marks turn the compiler's checks off. The next person to add a property has to know the rule.

**Suggestion.** One line each, such as "`tasks` is only used on `queue`". Four of the ten wrap an `NSCache`; one
small `Sendable` cache type could replace them.

**Size:** small. **Risk:** low.

## 17. More code nothing uses

**What.** In addition to [architecture finding 16](../architecture/findings.md#16-code-nothing-uses):

- Used nowhere: `ImmichClient.originalURL` (`API/ImmichClient.swift:238`), `GeoPoint.bearing` (`Derive/Derive.swift:18`),
  `Tokens.glassFill`, `glassStrokeStrong` and `radiusTileSmall` (`DesignSystem/Tokens.swift:22`, `:24`, `:34`), `hintAllowed`
  (`Features/AllPhotos/LibraryMosaic.swift:248`), and the DTO fields `dateTimeOriginal` and `updatedAt`
  (`API/DTOs.swift:95`, `:203`)
- Used only by tests: `HomeLocator.detect` (`Derive/Derive.swift:33`), `AtlasStore.isFiltering` (`Data/AtlasStore.swift:37`),
  `hasFavorites` (`Derive/LivePortraits.swift:315`), `monthSlots` (`Derive/PersonTimeline.swift:126`), `arrivalDuration`
  (`Derive/ByHeartPage.swift:131`), `MonthColors.neutral` (`Derive/MonthColors.swift:8`)

**Suggestion.** Delete the first group. Look at the second one by one: a test may check something useful through it. The shelved
spells (`SpellID.shelved`, with Echoes) are kept on purpose and aren't part of this.

**Size:** small. **Risk:** low.

## 18. Smaller things

- **Force unwraps.** 55 in the app, 7 of them casts for reused cells. All looked safe, but some are far from what makes them safe.
  Rewrite these when you are there: `Features/Home/Spells/SpellBentoDeck.swift:183`, `Data/PeopleStore.swift:215`,
  `Derive/TripSuggestions.swift:321`, and the date arithmetic in `Features/Search/QueryParser.swift:84`–`:119`.
- **Private API key.** Video headers use the text `"AVURLAssetHTTPHeaderFieldsKey"` (`Media/VideoPlayerFactory.swift:19`), which
  Apple doesn't document. A comment should say so, and what breaks if it goes away.
- **`Task.detached`** is on 25 lines in 17 files, next to 50 `@concurrent` functions that do the same job. Work started with it
  goes on after the page has closed. Use `@concurrent` in new code.
- **Handwritten environment keys.** Four are left (`App/Router.swift:440`, `SpellCaster.swift:101`, `SpellDeck.swift:135`,
  `ColorOfYearCard.swift:92`). `@Entry` does it in one line.
- **Taps without a button.** Search results (`Features/Search/SearchView.swift:217`) and stack photos
  (`Features/Viewer/ViewerView.swift:659`) use `onTapGesture`. VoiceOver works, but a `Button`
  would also show that it is pressed.
- **Fixed text sizes.** `.system(size:)` is on 89 lines in 47 files. Many are symbols in fixed buttons. For text, use a text style or
  `@ScaledMetric`.
- **Long bodies.** 38 functions or bodies are longer than 60 lines, and 5 longer than 100. The longest are `SettingsView` (152) and
  `EchoesRadioView` (137). Settings splits easily into sections.
- **`debugRoute`'s comment** (`App/RootView.swift:112`) says `wideworldplaces`; the code expects `wideworldplace`. The mock
  server's README has it right.
- **Contributor page.** The README has a short Contributing section. Link it to [these conventions](README.md), or move both into
  a `CONTRIBUTING.md`, which GitHub shows when someone opens a pull request.

---

## What is good and should stay

- **Modern and consistent state.** 43 `@Observable` classes and no `ObservableObject`. All 118 classes are `final`, and `private`
  is the habit.
- **Comments that say why.** 233 of 245 files have doc comments. No `TODO`s and no commented-out code turned up.
- **Swift 6 mode with the main actor as default**, and heavy work in `@concurrent` functions on plain values. Most callers then
  check whether the answer is still wanted.
- **Careful optionals.** No `try!`, and few force unwraps for 50,000 lines.
- **Very little copying.** Only 36 pairs of equal blocks of six lines or more, the longest ten lines.
- **Accessibility is built in.** Labels, actions and adjustable controls on custom gestures, and Reduce Motion in 67 files.
- **Tests that read like a specification**, quick to run, with fixed dates and seeds, and made-up servers.
- **Shared pieces with the rules inside**, such as `Motion`, `titleStyle` and `SpellCardShell`.
- **Edits that undo themselves and say what went wrong** (`Data/AssetActions.swift`). This is the model for finding 2.
- **No dependencies**, and a mock server that makes the app usable without a real library.

## How this was checked

- The app has 245 Swift files with 50,664 lines, and 59 test files with 10,674.
- Counts are lines found by text search in the app's Swift files, without the tests, unless it says otherwise. They include the
  odd comment. Function lengths, equal blocks and unused names came from small scripts, and unused names were then searched for
  by hand. Force unwraps were counted with `swift-format`.
- Warnings and tests come from one clean Debug build and test run in the iOS 27.2 simulator.
- The app layer, `API`, `Data` and `DesignSystem` were read closely. Of the large screens, `Derive` and the tests, parts were
  read and the rest was covered by the searches, so there may be more of the same there.

**Not checked:** nothing was reproduced in the running app, including findings 1 and 2. VoiceOver, large text and a Release build
weren't tried, and test coverage wasn't measured.
