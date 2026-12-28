# SpellBook

> [!NOTE]
> **Built by AI.** SpellBook is written by AI coding agents, mainly Claude Code with some work by OpenAI Codex. A human owner
> decides what it should be, picks the designs and tries every build on a real phone. The [specs, plans](docs) and
> [mockups](docs/mockups/README.md), also the ones not picked, are all here to read.

**Your photo library, with a little magic.** SpellBook is an unofficial iPhone and iPad app for
[Immich](https://immich.app), the self-hosted photo and video server. Instead of one endless grid it has spells: small
things that each bring your photos back in their own way.

**[Try the beta on TestFlight](https://testflight.apple.com/join/JGGHyXR8)** (iPhone and iPad)

| Home, Bento | Home, Charms | Years ago today | Atlas |
|:---:|:---:|:---:|:---:|
| <img src="docs/images/home-bento.jpg" alt="Home as Bento: a grid of tiles with your photos" width="200"> | <img src="docs/images/home-charms.jpg" alt="Home as Charms: a locket under a warm lamp, a globe and a paint fan on a dark table" width="200"> | <img src="docs/images/years-ago-today.jpg" alt="Years ago today: photos of December 27, one year behind the other" width="200"> | <img src="docs/images/atlas.jpg" alt="Atlas: the dark earth with a light for each place" width="200"> |

## The spells

| Spell | What it does |
|---|---|
| [**Years ago today**](docs/spells/years-ago-today.md) | Look down a corridor of years, all on today's date |
| [**Palette**](docs/spells/palette.md) | This year as a paint fan, one chip a month, in the colors of your photos |
| [**Live portraits**](docs/spells/live-portraits.md) | Your Live Photos on a gallery wall; the one in front of you wakes |
| [**People over time**](docs/spells/people.md) | One person, almost full screen, through the years |
| [**Trips**](docs/spells/last-trip.md) | Each trip as a pop-up paper map, with a photo standing where each day was |
| [**Spin**](docs/spells/spin.md) | A slide projector that lands on a day you'd never have gone looking for |
| [**By heart**](docs/spells/by-heart.md) | Your favorites, one at a time: a heart beats, and the color floods back |
| [**Atlas**](docs/spells/atlas.md) | The dark earth, lit up where you've been |
| [**Daydream**](docs/spells/daydream.md) | One day from first light to midnight, made of many years |
| [**Wide world**](docs/spells/wide-world.md) | Stand inside your panoramas and 360° photos again |

Home shows them in one of two ways:

- **Bento:** a grid of tiles, each with your own photos in it. Move and resize them as you like.
- **Charms** (iPhone): a dark table under one warm lamp, with an object for every spell: a globe, a locket, a slide projector.
  Scroll, and the one under the lamp wakes up. [How it works](docs/spells/home-table.md).

**Have an idea for a spell?** [Invent one](https://github.com/silentminty/spellbook/issues/new?template=invent-a-spell.yml):
what does it bring back, and what does it look like?

## And the rest of the library

- **[Search](docs/search.md)** starts with things to tap: people, places and what you may be looking for today. Or type or
  say "Maya, Lisbon, last summer".
- **All photos** has everything, day by day. View, favorite, share and delete.

## What you need

Just looking? Tap **Try with sample photos** on the first screen: no server needed ([how it works](docs/sample-photos.md)).
For your own photos:

- iOS or iPadOS **27.2** or later.
- An Immich server, version **3.4.2**. Other versions may work but aren't tested.
- An Immich **API key** with the permissions below. SpellBook checks each one before you sign in. You don't need the "All"
  permission.

<details>
<summary><b>The permissions, and what each is for</b></summary>

They are in the order of Immich's own list (Account Settings › API Keys).

| Permission | What for |
|---|---|
| `asset.read` (required) | Load your library and search it |
| `asset.update` | Mark favorites |
| `asset.delete` | Delete photos, and restore or empty the Trash |
| `asset.view` (required) | Show photos and play videos |
| `asset.download` | Share originals, and show 360° photos in full quality |
| `face.read` | Show who is in a photo, and line up faces in People over time |
| `map.search` | Name the places offered as your home location |
| `person.read` | Show the people in your library, and search by name |
| `person.statistics` | Count each person's photos, to show the most photographed first |
| `stack.read` | Open stacked photos |
| `user.read` (required) | Sign in and show your name |

</details>

SpellBook is early and in active development. It isn't on the App Store yet: join the
[TestFlight beta](https://testflight.apple.com/join/JGGHyXR8), or [build it yourself](#build-and-run).

## Privacy

- **No analytics, and no server of its own.** The app talks to your Immich server. Apple's maps load their own tiles.
- **It never uploads photos.** With access to Apple Photos it also shows recent photos that aren't on your server yet
  ([how it works](docs/phone-photos.md)).
- **iCloud sync is for settings,** such as your trips and how Home is arranged, never for photos or your API key. You can turn
  it off ([what syncs](docs/architecture/saving-and-sync.md#what-syncs)).

## Build and run

1. Clone the repo and open `SpellBook.xcodeproj` in Xcode **27.2** or later.
2. Under **Signing & Capabilities**, choose your own team and change the bundle identifier. iCloud sync needs a paid
   Apple Developer team. With a free team, clear `CODE_SIGN_ENTITLEMENTS` in the app target's Build Settings to run
   SpellBook without iCloud sync.
3. Run the `SpellBook` scheme on a device or simulator, enter your server URL and API key, and connect.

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
xcodebuild test -project SpellBook.xcodeproj -scheme SpellBook \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## Contributing

Issues and pull requests are welcome. Start with the [architecture](docs/architecture/README.md), which has a
[checklist for adding a spell](docs/architecture/spells.md), and the [coding practices](docs/coding-practices/README.md).
There are no third-party dependencies. Please:

- open an issue before a large change;
- test against `Tools/MockServer`, never a personal server;
- add tests for new logic;
- write in American English;
- never commit secrets, server URLs, device IDs or personal data.

## Unofficial

SpellBook is an independent, community-made client. It is not affiliated with Immich or FUTO, and the Immich project and its
maintainers do not develop, endorse, or support it. Please report SpellBook problems in the
[SpellBook issue tracker](https://github.com/silentminty/spellbook/issues), not theirs.

“Immich” is a trademark of FUTO Holdings Inc. SpellBook uses the name solely to describe compatibility.

## Credits

- Coastlines and borders in `Tools/AtlasLand` are simplified from [Natural Earth](https://www.naturalearthdata.com)
  (public domain).
- [Immich](https://github.com/immich-app/immich), the server this app talks to (AGPL-3.0). SpellBook uses its public
  API and none of its code, logos or assets.
- The ThumbHash decoder in `SpellBook/Media/Thumbhash.swift` is a port of
  [Evan Wallace's reference implementation](https://github.com/evanw/thumbhash) (MIT).

## License

[MIT](LICENSE), except the photos in `SpellBook/Samples/Media`: they are the project owner's own and are here only as the
app's sample library.
