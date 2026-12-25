# Coding practices

The conventions to follow when you change SpellBook. They come from what the code does well today. Where the code does
the same thing in more than one way, this page picks one and says so.

SpellBook is an unofficial Immich client and is not affiliated with Immich or FUTO.

- **[Findings](findings.md)**: where the code doesn't follow these conventions yet, most important first.
- [Architecture](../architecture/README.md): how the app is built, and which folder may use which.
- [Performance](../review/README.md): what is slow, and what to keep fast.

Paths are relative to `immich-native/`. The code is described as it is at commit `73e5bf7`.
**→** marks a rule the code doesn't follow everywhere yet: do it in new code, and in code you are changing anyway.

## Files and names

- Put a rule (plain values in, plain values out) in `Derive`, state and saving in `Data`, and a screen in its folder in
  `Features`. A new spell copies the split of Spin: `Derive/SpinRules.swift`, `Data/SpinStore.swift`,
  `Features/Home/Spells/SpinView.swift` and `SpinCard.swift`, `immich-nativeTests/SpinTests.swift`.
- One main type per file, and the file has its name. Small private helpers of that type stay with it.
- → Around 400 lines, look for a part that can stand alone. 28 of 245 files are longer.
- Use names from the app and Immich: spell, deck, bucket, stack. The [names table](../architecture/README.md#names-you-will-meet)
  lists old names that remain in the code.
- → Write `ID`, not `Id`: `assetID`, `personID`. Types that mirror Immich's JSON (the DTOs) keep Immich's spelling.
- → Spell names out: `client`, not `c`. Short names are fine in a one-line closure and in geometry (`x`, `y`, `w`, `h`).
- American English everywhere, also in comments.

## Layout of the code

- `swift-format`, which comes with Xcode, lays out the code: four spaces, 120 characters, no `;` between statements. Its
  settings are in `.swift-format`. Before you commit, run
  `xcrun swift-format format -i -p -r immich-native immich-nativeTests`.
- → One stored property per line. `let lo = min(i, j), hi = max(i, j)` is fine for a pair that belongs together.
- `// MARK: Name` splits a long file into parts (`Features/Viewer/ViewerView.swift`).

## Comments

- Give each type, and each function that isn't obvious, a `///` comment that says what it is for or what it promises.
- Say **why**, not what. A good one, from `Features/Viewer/ViewerView.swift:418`:

  ```swift
  // Next turn of the run loop, so the card is on screen before it turns.
  ```

- Don't leave a `TODO` or commented-out code. There is none today. Open an issue instead.

## State

- `@Observable` classes, never `ObservableObject`. Every class is `final`.
- `private` unless something else needs it, and `private(set)` for state that others only read.
- Views get `Session`, `Router` and `AppModel` from the environment. Small views take plain values instead: they are
  easier to reuse and to preview.
- → In an `@Observable` class, mark tasks, caches and other bookkeeping `@ObservationIgnored`, as in `Data/SpinStore.swift`.
  Otherwise a view that touches them is redrawn for nothing.
- → New environment values use `@Entry` (`App/Router.swift:6`), not a handwritten `EnvironmentKey`.
- A key for `UserDefaults` is a named constant next to the type that owns it, like `ZoomLevel.storageKey`.

## Concurrency

The project uses Swift 6 mode, and everything is on the main actor unless it says otherwise.

- → Don't write `@MainActor` on a type: it is already the default.
- Plain values and rules are `nonisolated` and `Sendable`.
- Heavy work goes in a `@concurrent nonisolated static` function that takes values and returns a value. The caller then
  checks that the answer is still wanted (from `Data/SpinStore.swift:100`):

  ```swift
  let library = await Self.group(assets, removed: removed, favorites: favorites)
  guard !Task.isCancelled, let self else { return }
  ```

  → Prefer this to `Task.detached`, which isn't canceled along with the task that waits for it.
- Work that belongs to a screen goes in `.task(id:)`, so SwiftUI cancels it.
- → After a wait, stop if the task was canceled:

  ```swift
  do { try await Task.sleep(for: .seconds(3)) } catch { return }
  ```

- `@unchecked Sendable` and `nonisolated(unsafe)` need a comment that says why they are safe, like
  `Media/ImagePipeline.swift:10`.

## Optionals and errors

- No `try!`. Use `!` only where the line itself shows that it can't fail, such as a constant color space.
- `try?` is for things the app can do without: a cache, a placeholder, an optional extra.
- → When the person asked for something and it failed, tell them, with a way to try again if there is one. Undo first, then
  say so, as in `Data/AssetActions.swift`.
- → Errors people can see conform to `LocalizedError`, like `ImmichError`. Then `error.localizedDescription` is enough.
- Never put the API key, the server's address or a file name in a message meant for logs.

## Views

- Colors, text styles and glass come from `DesignSystem`. Animations are `Motion.spring`, `.snappy` and `.fade`.
- → A color or size used in a second file becomes a token. A drawing's own colors (a radio dial, a watch) stay in its file.
- Use the shared pieces before writing a new one: `GlassIconButton`, `Chip`, `PhotoChip`, `GlassPillStyle`, `BackOrb`,
  `TimelineOrb`, `SpellCardShell`, `Haptics`.
- Split a `body` that doesn't fit on a screen into private computed views or small structs.
- Accessibility is part of the view, not an extra:
  - every control has a label, and a drawing that says nothing is hidden from VoiceOver
  - gestures have an `accessibilityAction` too (`Features/Home/HomeView.swift`, `FanStackHero`)
  - touch targets are at least `Tokens.tapTarget`
  - check Reduce Motion before you move something; large text uses `titleStyle` or `@ScaledMetric`

## Tests

- Swift Testing. The function's name is the sentence: `aFailedCheckIsRetried`, `photosStayUntilTheNewOnesArrive`.
- Every new rule gets tests. For a store, pass in the `UserDefaults`, seed, clock and loading closure, and use a
  throwaway suite name.
- Compare with fixed dates and seeds, never with today.
- → Wait for a condition with a time limit, not for a number of milliseconds.
- What is covered and what isn't is in [Testing](../architecture/testing.md).

## Before you open a pull request

1. It builds without new warnings.
2. All tests pass.
3. You tried it against `Tools/MockServer`, never a personal server, also with VoiceOver or Reduce Motion if you changed
   something people touch or see move.
4. No keys, addresses, device names or personal data are in the change.
5. The documentation page or spell file that describes it is still right.
