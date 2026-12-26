# SpellBook

> **Built by AI.** SpellBook is written by AI coding agents, mainly Claude Code with some work by OpenAI Codex. They follow
> spec-driven development and test-driven development, using the [Superpowers](https://github.com/obra/superpowers)
> skills. A human owner sets the direction, reviews the work and tests every build on a real device.

**SpellBook is an unofficial, native iPhone and iPad client for [Immich](https://immich.app), the self-hosted photo and
video server.**

> **Unofficial app.** SpellBook is an independent, community-made client. It is not affiliated with Immich or FUTO, and
> the Immich project and its maintainers do not develop, endorse, or support it. Please report SpellBook problems in the
> [SpellBook issue tracker](https://github.com/silentminty/spellbook/issues).
>
> “Immich” is a trademark of FUTO Holdings Inc. SpellBook uses the name solely to describe compatibility.

SpellBook isn't a copy of a stock gallery app. Its look, "Ambient glass", is dark glass tinted by the photo in front of
you, with gentle motion everywhere. The idea is to spend time with your library, not just scroll through it.

## Status

Early and in active development. Nothing has been released on the App Store yet. Expect rough edges and breaking changes.

## Requirements

- iOS or iPadOS **27.2** or later; Xcode **27.2** to build.
- An Immich server, version **3.4.2**. Other versions may work but aren't tested.
- An Immich **API key** with these permissions: `user.read`, `asset.read`, `asset.view`, `asset.delete`,
  `asset.download`, `asset.update`, `person.read`, `person.statistics`, `face.read`, `map.search`, `stack.read`.
  The Connect screen checks each permission before you sign in. You don't need the "All" permission.

SpellBook signs in to your Immich server with an API key, keeps it in the Keychain and has no analytics.

iCloud sync is on by default and can be turned off in Settings. It syncs saved trips (including Immich photo IDs)
and hidden trip suggestions, your chosen home location, Home's spell order, hidden spells, layout and where things lie in the Charms layout. Trips,
suggestions and home location follow the same Immich user across devices. Existing key names from older versions
continue to sync. Photos, videos, caches, API keys, trusted certificates, recent searches and people, and other device
settings stay out of iCloud.

SpellBook doesn't upload. With access to Apple Photos, it also shows the last 30 days of photos and videos on your phone
that aren't on the server yet, marked with a small icon ([how it works](docs/phone-photos.md)).

[Echoes](docs/spells/echoes.md), a radio of short sounds from your videos and Live Photos, is turned off for now. The app
doesn't download recordings to listen to.

## Build and run

1. Clone the repo and open `immich-native.xcodeproj`.
2. Under **Signing & Capabilities**, choose your own team and change the bundle identifier. iCloud sync needs a paid
   Apple Developer team. With a free team, clear `CODE_SIGN_ENTITLEMENTS` in the app target's Build Settings to run
   SpellBook without iCloud sync.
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

## Specs and mockups

The specs are in [`docs`](docs), starting with the [v1 spec](docs/v1-spec.md); each spell has its own in
[`docs/spells`](docs/spells). The designs, picked and not, are on public [mockup canvases](docs/mockups/README.md).

## Contributing

Issues and pull requests are welcome. Please:

- open an issue before a large change;
- test against `Tools/MockServer`, never a personal server;
- add tests for new logic;
- write in American English;
- never commit secrets, server URLs, device IDs or personal data.

## Credits

- Coastlines and borders in `Tools/AtlasLand` are simplified from [Natural Earth](https://www.naturalearthdata.com)
  (public domain).
- [Immich](https://github.com/immich-app/immich), the server this app talks to (AGPL-3.0). SpellBook uses its public
  API and none of its code, logos or assets.
- The ThumbHash decoder in `immich-native/Media/Thumbhash.swift` is a port of
  [Evan Wallace's reference implementation](https://github.com/evanw/thumbhash) (MIT).

## License

[MIT](LICENSE)
