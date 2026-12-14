# SpellBook

> **Built by AI.** SpellBook is written by AI coding agents, mainly Claude Code with some work by OpenAI Codex. They follow
> spec-driven development and test-driven development, using the [Superpowers](https://github.com/obra/superpowers)
> skills. A human owner sets the direction, reviews the work and tests every build on a real device.

**SpellBook is an unofficial, native iPhone and iPad client for [Immich](https://immich.app), the self-hosted photo and
video server.** It is not affiliated with Immich or FUTO.

SpellBook isn't a copy of a stock gallery app. Its look, "Ambient glass", is dark glass tinted by the photo in front of
you, with gentle motion everywhere. The idea is to spend time with your library, not just scroll through it.

## Status

Early and in active development. Nothing has been released on the App Store yet. Expect rough edges and breaking changes.

## What it does

- **Home:** the newest day's photos as a fanned stack, this week day by day, and a deck of **spells**. Each spell is a
  small card that does one thing with your library:
  - **Years ago today:** what you took on this day in earlier years.
  - **Color of your year:** each month's colors, taken from its photos.
  - **Spin:** lands on a random day.
  - **Live portraits:** Live Photos hung on a wall, coming alive now and then.
  - **People over time** and **Last trip.**
  - **Play your library:** every video is a key.

  A spell only appears when your library has data for it. Hold the deck to rearrange it.
- **Library:** every photo and video, with one continuous pinch zoom through years, months and days, a scrubber, and
  selection.
- **Search:** smart search (CLIP), file name, description and text in photos (OCR), with filters for people, places,
  dates and type.
- **People over time:** watch faces change across the years, eye-aligned.
- **Places + time:** your map with a time slider, trips, and "tip the map on its side".
- **Viewer:** photos, videos, Live Photos, RAW (as server previews), panoramas, 360° spheres and stacks.
- **Delete safely:** move to Trash (the default), restore, delete permanently, and undo.
- **iPad:** a sidebar, multi-column layouts, an inspector and keyboard shortcuts.

Not in this version: upload and backup, editing, sharing links, album editing and offline mode.

## Requirements

- iOS or iPadOS **27.2** or later; Xcode **27.2** to build.
- An Immich server, version **3.4.2**. Other versions may work but aren't tested.
- An Immich **API key** with these permissions: `user.read`, `asset.read`, `asset.view`, `asset.delete`,
  `asset.download`, `asset.update`, `person.read`, `person.statistics`, `face.read`, `map.search`, `stack.read`.
  The Connect screen checks each permission before you sign in. You don't need the "All" permission.

SpellBook signs in with an API key only (no password or OAuth). It talks only to the server you enter, keeps the key
in the Keychain and has no analytics.

## Build and run

1. Clone the repo and open `immich-native.xcodeproj`.
2. Under **Signing & Capabilities**, choose your own team and change the bundle identifier. These are the only
   per-developer settings.
3. Run the `immich-native` scheme on a device or simulator, enter your server URL and API key, and connect.

### Without a server

`Tools/MockServer` is a small fake Immich 3.4.2 server with generated photos, people, trips, videos and Live Photos,
so you can run the app in the simulator without real data. See [its README](Tools/MockServer/README.md):

```sh
cd Tools/MockServer
./gen_media.sh       # once; needs ffmpeg
python3 server.py    # http://127.0.0.1:2283, API key: testkey
```

### Tests

```sh
xcodebuild test -project immich-native.xcodeproj -scheme immich-native \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## Project layout

| Folder | What's in it |
|---|---|
| `immich-native/App` | App entry, root views (iPhone bar, iPad split view), routing |
| `immich-native/API` | `ImmichClient` (`x-api-key`), DTOs, Keychain, certificate pinning |
| `immich-native/Data` | Timeline, library index, people and search stores |
| `immich-native/Derive` | Pure logic: wall-clock dates, trips, ages, spells, the bottom bar's rules |
| `immich-native/Media` | Image cache and pipeline, ThumbHash decoder, video playback |
| `immich-native/DesignSystem` | Glass, tokens, motion, the ambient background, the time slider |
| `immich-native/Features` | One folder per screen |
| `immich-nativeTests` | Unit tests (Swift Testing) |
| `Tools/MockServer` | The fake server for development |

There are no third-party dependencies.

## Contributing

Issues and pull requests are welcome. Please:

- open an issue before a large change;
- test against `Tools/MockServer`, never a personal server;
- add tests for new logic;
- write in American English;
- never commit secrets, server URLs, device IDs or personal data.

## Credits

- [Immich](https://github.com/immich-app/immich), the server this app talks to (AGPL-3.0). SpellBook uses its public
  API and none of its code, logos or assets.
- The ThumbHash decoder in `immich-native/Media/Thumbhash.swift` is a port of
  [Evan Wallace's reference implementation](https://github.com/evanw/thumbhash) (MIT).

## License

[MIT](LICENSE)
