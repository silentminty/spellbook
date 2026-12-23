# Plan: Echoes

Builds what `docs/spells/echoes.md` describes; that document is the source of truth. Do **one task per session**, in
order. Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with
`Tools/MockServer` only.

**Stop after Task 1.** The owner listens to what the finder found on real recordings. Tasks 2 and 3 are only built if the
sounds are good enough.

## Status

Task 1 is built *(2026-12-23)*. Next: judging the sounds it finds on real recordings.

## As it is now

- The page: `Features/PlayLibrary/PlayLibraryView.swift` (`ClipEngine`, `PlayModel`, `KeyView`). The clip:
  `Derive/AudioClipFinder.swift`, with tests in `DeriveTests.swift`.
- The card: `Features/Home/Spells/PlayRowCard.swift`; `PlayKeys` in `Features/Home/HomeView.swift`; the Arrange preview in
  `SpellArrange.swift`.
- Names and icons: `SpellID` in `Derive/Spells.swift`, `SpellLore.swift`, `SpellSubtitle.swift`, `App/Router.swift`
  (`Route.play`, the iPad section), `PadRootView.swift`.
- To copy: Spin. `Data/SpinStore.swift` (a store owned by `Session`, with its check passed in and per-server state),
  `Derive/SpinRules.swift` (pure rules), `Derive/SpinPhotoClassifier.swift` (labels and limits in one place),
  `SpinView.swift` (page and bottom bar), `SpinCard.swift` (the tile that plays once each time the app opens).

## Tasks

### Task 1: Find the sounds
- Pure rules in `Derive/`: which recordings to listen to next, grouping labels into named sounds, choosing the moment from
  classified windows, scoring, and what to replace when full. The random generator is passed in, so tests can repeat it.
- The listener in its own file, off the main thread: read the sound track, run SoundAnalysis, cut the clip, even out its
  loudness, save it. Pass the classifier in, so tests use a fake one. A recording that can't be downloaded is tried again
  another time; one that can't be read, or has no sound, counts as listened to.
- Don't hold a whole recording's sound in memory at full quality: analyze it as a stream, then read only the chosen moment.
- A store owned by `Session`: the found sounds, the ids already listened to, and a round that can be started, stopped and
  carried on. Saved on the device, separately for each server, never synced, left out of backups. Signing out deletes
  the clips and the list. A sound leaves when its recording is trashed or deleted.
- Wi-Fi only by default, using the network path's expensive and constrained flags, with the **Use cellular data** switch
  in its own Echoes section of Settings (not under Developer). When a round can't run, the list says why: "Waiting for
  Wi-Fi" or "Paused in Low Data Mode".
- **The list,** in Settings → Developer → "Echoes sounds". A plain screen, only for judging:
  - A **Listen for sounds** button that runs one round of 40, with progress ("12 of 40 · 5 found") and a Stop button. In
    this task, nothing listens unless this button is pressed.
  - The found sounds, newest first: thumbnail, name, date, confidence. A tap plays the clip, another tap stops it.
  - Voices in a section of their own. A line with the totals: recordings listened to, sounds found, thrown away for wind,
    without sound.
  - A swipe marks a sound **Bad**. The list can copy a short summary to the clipboard: for each name, how many were found
    and how many are bad. No dates, places, file names or ids in it.
  - **Start over**, which deletes the list and the clips.
- The old Play your library stays as it is. No change on Home.
- Tests for each rule, plus: a round that's stopped and carried on, a failed download, a trashed recording, no Wi-Fi with
  the switch off and on, Low Data Mode, two servers, and a library with 100,000 assets (choosing must not block the main thread).

### Task 2: The radio page
- `Route.play` opens the new page; its back target and iPad section are renamed. The page: photo, text, dial, bottom bar,
  share, Viewer, All photos on that day.
- The dial as its own view, usable at any size, drawn in one pass (`Canvas`), and redrawn only while it moves. Positions,
  spacing, strength and settling are pure functions with tests.
- The audio engine: one player for the hiss and one per sound, volumes from the strength, ready before it's needed so that
  tuning in has no gap. Interruptions, unplugged headphones, background, other audio.
- The grain: a few small images made once and swapped, not new noise for every frame.
- Moving on by itself, haptics, Reduce Motion, VoiceOver, iPad. The swipe back from the screen's edge keeps working.
- With fewer than 10 sounds the page can only be reached from the Developer list, which gets an "Open the radio" button.

**Measurements from the mockup:**
- Years are 92 pt apart. In the 152 pt band: year numbers 25 pt light, baseline at y 48; ticks end at y 102 and start at 60
  (year), 74 (quarter) and 82 (month); dots at y 122, radius 3.5, growing to 6.5 and turning white on the current sound.
- Colors: band `#140D0A`; light, a radial gradient `#FFB04A` → `#A8551C` → clear; ticks `#FFE7C2`; numbers `#FFF1DA`; dots
  `#FFC56E`; needle `#FF4B32`, 2.5 pt. Numbers and ticks fade toward both ends, and the band darkens there to `#0C0807`.
- Strength: `q = clamp(1 − (d − 0.03) / 0.36)` with `d` the distance in years, then `q² × (3 − 2q)`. Where two sounds are
  closer than that, use half their distance in place of 0.36.
- The run to the next sound: `850 + 110 × years` ms, at most 1700, eased in and out (cubic).
- Text block: left 22, title's top at y 474. Middle control: 48 pt high, y 754.

### Task 3: The Home tile and clean-up
- The Bento tile at its three sizes, using Task 2's dial, showing the store's current sound; tuning once each time the app
  opens; opening the page on it.
- The spell shows with 10 sounds. The finder now runs by itself: the first round once the library has loaded, then up to
  8 recordings each time the app opens.
- New name, line, description and icon everywhere, and the dial in place of the keys in Book and Arrange. The iPad sidebar
  item shows only when the spell does.
- Remove what nothing uses any more: the old page, `PlayKeys`, `AudioClipFinder`, their tests, and the old clip cache
  folder. Leave the saved and synced key names alone, so an older version of the app on another device keeps them.
- Update `docs/v1-spec.md` (§4, §5.2, §5.10, Q3, Q4), the README and this plan's status.
