# Sample photos

"Try with sample photos" on the Connect screen opens SpellBook with a small library that comes with the app. No server, no
API key and no account are needed. It lets anyone look around first, and lets Apple review the app.

## Rules

- 106 photos and videos. Every request the app would send to an Immich server is answered on the device, so all pages run
  their normal code.
- Favorite, delete, restore and emptying the Trash work, but only in memory. Everything is back at the next launch, and
  when a new day starts.
- The dates move along with the calendar: the newest photos are always from the last twelve months, and some are always
  from today's date in earlier years, so Years ago today has something to show (except on February 29).
- Nobody's face is in it. Five animals stand in for people: Harold the heron, Pearl the dolphin, Moti the horse, Rocky the
  sea lion and Shelly the turtle.
- Locations are the middle of a town or park, not where a photo was taken. The files have no metadata.
- The videos and the moving part of the Live Photos are made from still photos.
- Search goes by words that come with each photo. A real server compares pictures.
- iCloud sync is off, and photos on the phone don't show, so nothing of the person's own mixes with the samples.
- Settings and the account menu say "Leave sample photos" instead of "Sign out". Connect then offers the last real server
  again, if there was one.

## How it works

`ImmichClient` has a `SampleServer` when its address is `SampleLibrary.server`, and hands it every request instead of
`URLSession`. A new endpoint in `ImmichClient` needs an answer in `SampleServer` too. Clips play straight from the app's
files (`VideoPlayerFactory`).

## Changing the photos

Edit the list in `Tools/SampleLibrary/make.py`, then run it with the folder of originals (needs macOS, ffmpeg and exiftool):

```sh
python3 Tools/SampleLibrary/make.py <folder>
```

It replaces everything in `SpellBook/Samples/Media`. The photos are the project owner's own and aren't covered by the
MIT license.
