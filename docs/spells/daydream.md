# Spell: Daydream (was One impossible day)

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined and approved 2026-12-24. Owner decisions are dated. Anything not listed here
follows `docs/v1-spec.md` §5.2.

## What it means

**A day you never lived, but every minute of it is yours.** About 12 photos, from first light to midnight. The clock only
runs forward and the light follows it, but each photo comes from another year and place. *(2026-12-24)*

Mockups: the [design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e), rows "Daydream". Page **B · One long day**
and tile **T1 · The photo and the sun** are picked, over A (a window under the moving sun), C (a 24-hour dial), T2 (the time
as a window) and T3 (the whole day in a strip). *(2026-12-24)*

## As built before this spec

- Tile: a stand-in with two drawn map pins, "Two places, one day". No photos.
- Page (`ImpossibleDay`): one city's photos in clock order, one per 15 minutes, with a 24-hour bar chart.
- Weak: tile and page disagree, it opens on the most photographed city (usually home), it is the same day every time, and
  receipts get in. The city page goes. `SpellID.impossibleDay` keeps its raw value; only the name changes.

## Which photos

- **Only photos that still carry their camera's details** (`make`), with or without a location. *(2026-12-24)* Chat apps
  strip them along with the capture time, so those photos would land at the wrong hour.
- **Left out too:** WhatsApp file names even with camera details, videos, trashed and archived photos.
- A photo without a location shows no place name.
- Tried on a real library of about 27,000 photos: 76% qualify, every hour of the day has photos, and all but one hour have
  photos from at least 8 different years.

## Making a day

- **From 5 AM to midnight,** split into 12 equal parts, one photo from each. A part without a fitting photo is skipped, never
  filled with one that doesn't match. *(skipping: 2026-12-24)*
- **No year twice** while there are enough years; neighbors are never from the same year, and never from the same calendar
  day. Neighbors are from different places when both have one.
- **Which photo:** favorites first, then at random. Photos of paper are skipped with Spin's on-device check
  (`docs/spells/spin.md`), at most 3 tries per part; then the part is skipped.
- **Neighbors are at least 40 minutes apart.**
- Photos used in the last 30 days come last, so days don't repeat.
- **A new day each morning** at 5 AM. **Make another day** makes a new one at once, with the same people. *(2026-12-24)*
- The finished day is kept on the device, so opening it again asks the server for nothing but its pictures.
- **Shows on Home** when a day of at least 6 photos from 3 years can be made for everyone.

## People

- Everyone (the default), one named person, or several together, with the **With · Only** switch from Atlas. *(2026-12-24)*
- The pick is remembered on the device, and the Home tile follows it. *(2026-12-24)*
- Someone who would leave fewer than 3 photos is dimmed and can't be added.
- A short wait the first time someone is picked is fine (about 2 seconds for 6,000 photos). *(2026-12-24)* The old day stays
  on screen until the new one is ready.

## Framing *(2026-12-24)*

The photo fills the screen. What gets cut off, on the page and on the Home tile:

- **With people picked,** their faces are centered, even if others are bigger. The server knows who is who: one `/faces`
  request per photo shown, with the optional `face.read` permission, kept on the device. A saved day does this for its people.
- **With nobody picked,** or without an answer, all faces in the foreground are centered, found on the device. Much smaller
  faces in the background don't count.
- **Picked people who don't all fit,** on the page: the photo gets smaller until they do. A blurred copy of it fills the rest
  of the screen, and the photo's edges melt into it. *(2026-12-24)*
- **Anyone else too wide to fit:** as many whole faces as possible, always with the largest, and not cutting through a face if it can
  be avoided.
- **No faces:** the middle of the photo.

## Going easy on the server *(2026-12-24)*

- **One request at a time,** with a short rest between pages.
- **One shared list for the whole app** *(2026-12-24)*: which photos kept their camera's details lives in one place that any
  spell can ask, not inside Daydream. No other spell changes for now.
- It comes from `POST /search/metadata` with `make` not null and no details, 1,000 at a time: 21 requests and under 4 seconds
  for about 20,000 photos. It is fetched once and kept on the device.
- After that only photos added since the last time are asked for, at most once a day. Photos that are gone from the
  library are dropped on the device. The full list is fetched again at most once a month.
- The first full run saves its progress and goes on after a new launch. It waits for a connection that isn't expensive or in
  Low Data Mode, unless Daydream or Wide world is open. *(2026-12-25)*
- **A person's photos** come from the cache that People, Atlas and Live portraits already share (`PeopleStore`), fetched only
  when they are picked. A list up to a day old is good enough here.
- **Pictures:** a day loads its own photos, plus small thumbnails for the paper check. The next photo is loaded ahead,
  never the whole day at once.
- Nothing runs in the background, and nothing is fetched before the spell is on screen.
- No new API-key permissions: `asset.read`, `person.read` and the optional `face.read` are already used.

## The page

Pushed from Home; **Home opens the day itself,** not a list. *(2026-12-24)* Measurements for 390 × 844 pt, from the mockup.

- **The photo** fills the screen down to about 610 pt and fades into the sky's color below. Faces stay in view.
- **Moving through the day:** photos lie side by side, and where two meet they melt into each other over 130 pt. At rest
  one photo is clean. A swipe goes to the next; the clock runs along with the finger.
- **The sky line** at the bottom: a curve from 5 AM to midnight over a horizon, a dot for each photo, and the sun at the
  current time. Below the horizon it becomes the moon. Drag it to move through the day. It follows the clock, not the real
  sunset of each photo.
- **The time** in large thin numbers ("4:05 pm"), under it the place, month and year ("Sedona · April 2024").
- **Top left:** "Daydream" and today's date.
- **The sun is the Play button,** and so is the moon at night: it carries the Play or Pause symbol. *(2026-12-30, it was a
  separate button at the right of the time)* A tap starts the day, about 1 second to move and 1.3 to rest, to the end. While
  it plays, a tap anywhere on the path pauses it. It doesn't start by itself.
- **It opens at the photo closest to now.** Between midnight and 5 AM it opens on the last photo.
- **Tapping the photo** opens the Viewer on it, over this day's photos.
- **Buttons** follow `docs/v1-spec.md` §4: back orb, people in the middle, All photos on the shown photo, which flies there. Top right:
  Make another day, the bookmark, and Saved days (only once there is one).

## Saved days

- **One tap on the bookmark saves the day,** a second takes it out. A saved day keeps exactly its photos. *(2026-12-24)*
- **Saved days is a full page,** like the Trips shelf. *(2026-12-24)* By the year they were saved, newest first; each day is
  one strip melting from morning to night, with its name, people and number of photos. Bottom bar: back to today's day,
  the years.
- **A saved day** opens as the same page. Its back orb goes to Saved days, its people are only shown, and a **…** menu takes
  the place of the other top right buttons:
  - **Rename.** *(2026-12-24)* Without a name, a day is called by its date.
  - **Choose photos** *(2026-12-24)*: the library by month, photos of the day checked, and a panel that shows the day
    filling up. Each photo takes its place by its own clock time. Photos without camera details can be chosen too, though
    their time may be wrong. At least one photo stays.
  - **Remove from saved.** Asks first; the photos stay in the library.
- A photo deleted from the library disappears from its saved days. A day without photos disappears too.
- **iCloud:** saved days sync like trips, only names, dates and photo ids.

## Home tile (Bento)

Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look, with the new name.

- **The photo closest to now** fills the tile, with a dark fade at the bottom. It changes as the real day goes on, while
  Home is on screen. *(2026-12-24)*
- **The sun** crosses the tile on a dotted arc, sets, and comes back as the moon.
- **Title block,** the standard one: emblem, then the time and year of the photo ("4:05 PM, 2024"), then "Daydream".
- A tap opens the day at that photo.

## Accessibility

- **Reduce Motion:** photos crossfade instead of moving; the sun jumps to its place.
- **VoiceOver:** the photo reads "4:05 PM, Sedona, April 2024, 8 of 12"; the sky line is adjustable, photo by photo.
- Tile: "Daydream: 4:05 PM, Sedona, 2024".
- Touch targets are at least 44 pt.

## iPad

Same page, with the photo over the full width and the sky line at most 620 pt wide. The time and place start where the sky
line starts. With a keyboard, space plays and pauses, and the arrows change the photo. *(2026-12-30)* Saved days shows two strips in a row.
