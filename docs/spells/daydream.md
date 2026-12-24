# Spell: Daydream (was One impossible day)

**Draft.** The meaning is agreed *(2026-12-24)*; mockups are on the
[design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e), rows "Daydream". Lines marked
"suggested" are open.

## What it means

**A day you never lived, but every minute of it is yours.** About 12 photos, from first light to midnight. The clock only
runs forward and the light follows it, but each photo comes from another year and place. *(2026-12-24)*

- **It follows the clock.** The Home tile shows a photo from around the time it is now, and a tap opens the day at that
  moment. *(2026-12-24)*
- **A new day every morning,** and a button to make another. *(2026-12-24)*
- **People:** everyone (the default), one named person, or several together, with the **With · Only** switch from Atlas. The
  pick is remembered and the Home tile follows it. A short wait the first time someone is picked is fine; the finished day
  is kept on the device. *(2026-12-24)*
- **Hours without a fitting photo are skipped,** never filled with one that doesn't match. *(2026-12-24)*
- **Page: B · One long day,** where every photo melts into the next. Picked over A (a window under the moving sun) and C (a
  24-hour dial). **Home tile: T1 · The photo and the sun,** picked over T2 (the time as a window) and T3 (the whole day in a
  strip). *(2026-12-24)*
- **Home opens the day itself,** not a list like Trips. *(2026-12-24)*
- **Saving a day:** a day you like can be saved, and keeps exactly its photos. Saved days are a full page of their own, like
  the Trips shelf. *(2026-12-24)* Suggested: one tap on the bookmark saves, a second takes it out; the button next to it opens
  Saved days and only shows once there is one; days are listed by year, one strip from morning to night each; a saved day's
  people can't be changed; saved days sync over iCloud like trips (only photo ids).
- **Renaming:** a saved day can get its own name; until then it is called by its date. *(2026-12-24)*
- **Choosing photos:** you can add and take out photos of a saved day by hand, like Choose photos on a trip. *(2026-12-24)*
  Suggested: a chosen photo takes its place in the day by its own clock time, and photos without camera details can be chosen
  too, since you picked them yourself. Rename, Choose photos and Remove sit in a … menu at the top right of a saved day.
- **Which photos can be trusted** (suggested): photos that still carry their camera's details (make or model), with or
  without a location. Chat apps strip those details along with the capture time, so their photos are left out. A photo
  without a location simply shows no place name.
- **Go easy on the server.** *(2026-12-24)* Suggested: one request at a time, never several at once; the list of usable photos
  is fetched once, kept on the device and only topped up with new photos; a person's list is fetched only when they are
  picked; a day loads its own dozen photos and nothing more.
- **Photos of paper** are skipped with Spin's on-device check (suggested).
- **Name: Daydream.** *(2026-12-24)*

## As built

- **Home tile:** a stand-in, always shown: two drawn map pins joined by a dashed line with a clock halfway, "Two places,
  one day". It shows no photos.
- **Page:** pick one of your ten most photographed cities. Its photos play in order of the clock, one per 15 minutes, each
  from the year used least so far. The background sky follows the time. Below are a 24-hour bar chart colored by year,
  a play button and counts.

## What's weak

- The tile and the page disagree: the tile promises two places, the page shows one city.
- It opens on the most photographed city, which is usually home: the most ordinary photos in the library.
- It feels like a slideshow with a chart. Chips, chart, counts and play button compete with the photo.
- A full day can be up to 96 photos at 2 seconds each, more than three minutes, and it is the same day every time.
- Nothing keeps out receipts, screenshots and other photos of paper.
- It doesn't follow the button rule in `docs/v1-spec.md` §4.

## What it has that no other spell does

The **time of day**. Years ago today uses the calendar, Spin a random day, Atlas and Trips places, People faces.

## Directions

1. **A day made from your whole life. Picked** *(2026-12-24)*. About 12 photos, from first light to midnight. The clock only runs
   forward, but every photo is from another year and another place: breakfast in 2016, noon at a beach in 2021, dinner in
   2013. The sky moves with it. There is a new day every morning, and it opens at the time it is now.
2. **A life in one day.** The same, but the years run forward too: the oldest photos at dawn, the newest at midnight.
   A stronger story, but fewer photos fit each hour, so days would repeat sooner.
3. **24 hours of one city.** Today's page, cleaned up. Close to Atlas, and best only for cities with many photos.
4. **Two places at once.** What the tile promises. Thin as a page.
5. **Cut it.**

## Open questions

- Is the Saved days page right as drawn?
- How fast is the server's search for photos with camera details? Immich 3.4.2 can filter for them (`make` is not null), so
  the app may not need every photo's details. Settings → Developer → Daydream test measures both ways on a real library.
- How many hours of the day must be covered before it shows on Home?
