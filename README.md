# SpellBook

> [!NOTE]
> **Built with AI.** I come up with the ideas, pick the designs and try the builds on my phone. AI writes the code: mostly
> Claude Code, with some OpenAI Codex. Curious how that works? The [specs and plans](docs) and the
> [mockups](docs/mockups/README.md) are all here, even the ones I didn't pick.

You have thousands of photos on your server. All backed up, all safe. When was the last time you actually looked at them?

Most photo apps give you one long grid. Great when you know what you are looking for. But what about the photos you forgot
you took?

That is why I am building SpellBook, an iPhone and iPad app for [Immich](https://immich.app), the self-hosted photo and
video server. It has the grid too, but it starts with **spells**: small things that each bring your photos back in their own
way. It is unofficial, not affiliated with Immich or FUTO.

**[See the spells in motion](https://abitofeverything.tech/spellbook/)** on the website, or
**[try the beta on TestFlight](https://testflight.apple.com/join/JGGHyXR8)** (iPhone and iPad). No Immich server? Tap
**Try with sample photos** on the first screen and look around.

| Home, Bento | Home, Charms | Years ago today | Atlas |
|:---:|:---:|:---:|:---:|
| <img src="docs/images/home-bento.jpg" alt="Home as Bento: a grid of tiles with your photos" width="200"> | <img src="docs/images/home-charms.jpg" alt="Home as Charms: a locket under a warm lamp, a globe and a paint fan on a dark table" width="200"> | <img src="docs/images/years-ago-today.jpg" alt="Years ago today: photos of December 27, one year behind the other" width="200"> | <img src="docs/images/atlas.jpg" alt="Atlas: the dark earth with a light for each place" width="200"> |

## The spells

What was I doing on this day five years ago? Where have I been? What color was my year? Each spell takes one question like
that and runs with it.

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

Home can show them in two ways:

- **Bento:** a grid of tiles with your own photos in them. Move them around, resize them, make it yours.
- **Charms** (iPhone): a dark table, one warm lamp, and an object for every spell: a globe, a locket, a slide projector.
  Scroll, and the one under the lamp wakes up. [How it works](docs/spells/home-table.md).

**Have an idea for a spell?** [Invent one](https://github.com/silentminty/spellbook/issues/new?template=invent-a-spell.yml).
What does it bring back, and what does it look like?

## And when you do know what you are looking for

- **[Search](docs/search.md)** gives you things to tap first: people, places, and what you may be looking for today. Or just
  type or say it: "Maya, Lisbon, last summer".
- **All photos** has everything, day by day. View, favorite, share and delete.

## What you need

Just looking? The [sample photos](docs/sample-photos.md) need no server at all. For your own photos:

- iOS or iPadOS **26** or later.
- An Immich server, version **3.4.2**. Other versions may work, I just haven't tested them.
- An Immich **API key** with the permissions below. SpellBook checks each one before you sign in. Do you need the "All"
  permission? No.

<details>
<summary><b>The permissions, and what each is for</b></summary>

Same order as Immich's own list (Account Settings › API Keys), so you can go down both together.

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

It is still early and things change often. SpellBook isn't on the App Store yet, so join the
[TestFlight beta](https://testflight.apple.com/join/JGGHyXR8) or [build it yourself](#build-and-run).

## Privacy

You host your own photos for a reason, right? So:

- **No analytics, and no server of mine.** The app talks to your Immich server. Apple's maps load their own tiles.
- **It doesn't upload photos right now.** If you give it access to Apple Photos, it also shows recent photos that aren't on your server
  yet ([how it works](docs/phone-photos.md)).
- **iCloud sync is only for settings,** like your trips and how Home is arranged. Never your photos or your API key. And you
  can turn it off ([what syncs](docs/architecture/saving-and-sync.md#what-syncs)).

## Build and run

1. Clone the repo and open `SpellBook.xcodeproj` in Xcode **27.2** or later.
2. Under **Signing & Capabilities**, pick your own team and change the bundle identifier. iCloud sync needs a paid Apple
   Developer team. On a free team? Clear `CODE_SIGN_ENTITLEMENTS` in the app target's Build Settings, and everything else
   runs without it.
3. Run the `SpellBook` scheme on a device or simulator, enter your server URL and API key, and connect.

### Without a server

Don't want to point it at your real photos while you play with the code? Neither do I. `Tools/MockServer` is a small fake
Immich 3.4.2 server with made-up photos, people, trips, videos and Live Photos. See
[its README](Tools/MockServer/README.md):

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

Found a bug, or want to add something? Issues and pull requests are welcome. Start with the
[architecture](docs/architecture/README.md), which has a [checklist for adding a spell](docs/architecture/spells.md), and
the [coding practices](docs/coding-practices/README.md). Versions and tags are explained in
[releasing](docs/releasing.md). There are no third-party dependencies. A few things I ask:

- open an issue before a large change, so we can talk first;
- test against `Tools/MockServer`, never a personal server;
- add tests for new logic;
- write in American English;
- never commit secrets, server URLs, device IDs or personal data.

## Unofficial

SpellBook is an independent, community-made client. It is not affiliated with Immich or FUTO, and the Immich project and its
maintainers do not develop, endorse, or support it. So if something breaks in SpellBook, please tell
[me](https://github.com/silentminty/spellbook/issues), not them.

“Immich” is a trademark of FUTO Holdings Inc. SpellBook uses the name solely to describe compatibility.

## Credits

- Coastlines and borders in `Tools/AtlasLand` are simplified from [Natural Earth](https://www.naturalearthdata.com)
  (public domain).
- [Immich](https://github.com/immich-app/immich), the server this app talks to (AGPL-3.0). SpellBook uses its public
  API and none of its code, logos or assets.
- The ThumbHash decoder in `SpellBook/Media/Thumbhash.swift` is a port of
  [Evan Wallace's reference implementation](https://github.com/evanw/thumbhash) (MIT).

## License

[MIT](LICENSE), except the photos in `SpellBook/Samples/Media`. Those are my own, and are here only as the app's sample
library.
