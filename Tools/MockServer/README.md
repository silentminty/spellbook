# Mock Immich 3.4.2 server (development only)

A small fake server for running the app in the simulator without a real Immich.
It serves ~2,900 generated assets (2020 → today) with trips (Tokyo, Paris, New York,
Porto, Madrid, Barcelona, Sicily, and Alaska), people (Maya, Sam, Leo, Ana), faces, videos, Live Photos,
stacks, OCR words and trash.

For Wide world there are four drawn panoramas (4:1, with camera details; Barcelona 2021, New York 2023, Paris 2024
and Nicolosi 2026), three more from one visit to Alaska in 2024, two of them without a town, one 2:1 360° photo (Tokyo 2025) and one wide picture without camera details, which the spell
leaves out. If `./media` was made before they were added, run `./gen_media.sh` again.

The November 2–7, 2026 trip starts with window photos and a few hours at the Denver airport,
then visits Anchorage, Seward, Talkeetna, Denali and Fairbanks. Asset details include the
state for these cities. Unlocated photos appear during the trip and in the following week.

```sh
./gen_media.sh            # once: makes test images/videos with ffmpeg into ./media
python3 server.py         # serves http://0.0.0.0:2283, API key: testkey (all permissions)
```

`MOCK_MAX_ASSETS=12 python3 server.py` keeps only the newest 12 assets, for testing small libraries (`PORT=2284` runs a second server beside the first).
`MOCK_ASSETS=30000 python3 server.py` pads the library to that many assets (spread over 2005 → today, reusing the same media files; the extras have no places), to test scrolling and zoom at real library sizes. Try 30000 and 100000 on a spare `PORT`.
`MOCK_STRIP=faces,gps,live` removes people, locations and/or Live Photos, to check that the Home spells that need them disappear.
`MOCK_STRIP=embeddings` is a server whose machine learning hasn't handled any photo: "More like this" gets the 400 answer
Immich gives then. Without it, a smart search with `queryAssetId` answers with that photo first and then a fixed, random
order of the others, narrowed by `filter`.

Run the app against it (Debug builds only):

```sh
xcrun simctl launch booted abitofeverything.tech.spellbook -debugURL http://127.0.0.1:2283 -debugKey testkey
# optional: -debugSection home|allPhotos|people|atlas|play|search|trash (atlas requires an iPad sidebar; play, search and trash use the regular-width shell)
#           -debugSearch "Maya beach 2025"
#           -debugSearch "" -debugBubbles "maya,summer" (iPhone: opens Search and taps those bubbles, by their words)
#           -debugSearch "" -debugSearchFocus YES (iPhone: opens Search with the field tapped)
#           -debugRoute viewer|allphotos|daydream|saveddays|savedday|choosephotos|renameday|landing|spin|play|trip|trips|people|yearsago|palette|liveportraits|byheart|allfavorites|atlas|trash|settings|daydreamtest|wideworld|wideworldplace|photospell
#           -debugFlight YES (with viewer, people, liveportraits, spin, byheart, daydream or play: taps All photos by itself after 6 seconds)
#           -spells.layout table (Home as the Table, iPhone only); -debugTableScroll 700 scrolls the table that far, -debugHomeScroll 700 the Bento
#           -debugTrip 20260810-20260812 (with -debugRoute trip: open a saved trip by its dates or UUID; omit to open the latest or Add a trip)
#           -debugSpell silver (with -debugRoute photospell: opens that spell, by its SpellID raw value, at the newest photo it fits)
```

These launch arguments are compiled only in DEBUG and write the session to the Keychain.

## API key permissions

The server enforces Immich 3.4.2's API-key permissions per route (`ROUTE_PERMISSIONS`
in `server.py`): a missing permission returns 403 like the real server.

| Key | Permissions |
|---|---|
| `testkey` | all |
| `testkey-limited` | `user.read`, `asset.read`, `asset.view`, `asset.delete` |
| `testkey-noview` | `user.read`, `asset.read` |

To exercise the Connect screen's permission check, open Connect prefilled and tap
Connect once (DEBUG only):

```sh
xcrun simctl launch booted abitofeverything.tech.spellbook -debugURL http://127.0.0.1:2283 -debugConnectKey testkey-limited
```
