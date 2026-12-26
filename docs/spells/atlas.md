# Spell: Atlas

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-23. Replaces the stand-in **Passport** and the **Places** section. Owner decisions are dated. Anything not
listed here follows `docs/v1-spec.md`.

## What it means

The whole earth, with every photo that has a location. From space you see where you've been as lights. Zoom in anywhere
and the lights become the photos you took there.

Trips are stories you put together; Atlas is everything, everywhere, at once.

Mockups: the [design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e): B2 (the page) and T1 (the tile).
*(2026-12-23)* Not picked: a stamp book, which Trips already covers; photos standing on a daylight globe (A); tiles in the
photos' colors (C); a tile the photo fills (T2); a tile with lights only (T3).

## As built before this spec

- **Passport:** a stand-in with two drawn ink stamps, always on Home. A tap opened Places.
- **Places:** a map with a year slider. It showed one trip, or the 30 days up to the slider's knob, never the whole library.

## Rules

- **Name:** Atlas. *(2026-12-23)* The saved spell id stays `passport`, so saved and synced arrangements keep their place.
- **Shows when** the library has at least 1 photo with a location. *(2026-12-23)* Until then, the tray of spells to add gives the
  reason "Needs a photo with a location".
- **What counts:** every photo and video with a location that isn't trashed, photos from the plane included.
- **Data:** the timeline the app already loads. No new endpoints and no new API-key permissions. Apple's map loads its own
  tiles, as it did in Places; without a connection the lights stay on the plain drawn land.
- Never asks for the device's location.
- Stays smooth with 100,000 photos with a location. Grouping runs off the main thread, once per change.
- Dates are wall-clock dates (`LocalClock`).

## Groups and lights

- Photos within about 25 m of each other are one **spot**, the smallest light.
- **Lights keep splitting as you zoom in:** different spots in one city become separate lights. *(2026-12-23)* At any zoom,
  spots closer than 14 pt on screen share a light. Groups are nested: a light only ever splits into its own parts, and
  zooming back out gathers the same ones.
- **Brightness:** a warm glow, larger with more photos: `5 + 4 × log10(photos + 1)` pt across, growing up to 2.4× as you zoom
  in, and up to 1.7× more at street level.
- **From space there are only lights.** *(2026-12-23)* Round photos fade in between 1.3× and 1.8× zoom, and out again on the
  way back.
- **Round photos** mark the biggest groups in view: four at first, more as you get closer, at most 22, never overlapping. 36
  to 66 pt across, with a thin warm ring and glow. For these, spots closer than 62 pt belong together. The photo is the
  newest favorite of the group's biggest spot, otherwise its newest photo.
- A round photo sits where its own photo was taken, over that place's light. *(2026-12-23)*
- A small amber number on the rim says how many photos a round photo stands for; a single photo has none. *(2026-12-23)*
- From about 2× zoom, the city's name is under its biggest round photo only. Once the title names a city, round photos have no
  names. *(2026-12-23)*
- When a group splits, its parts start where it stood and move to their places (0.4 s).

## The page

Pushed from Home. Measurements are for a 390 × 844 pt screen, from mockup B2.

- **The earth:** dark blue, with fine coastlines, a soft blue rim and faint stars. 348 pt across, centered 408 pt from the top.
- **From globe to map:** one continuous zoom from the whole earth to the street. The drawn globe unrolls into a flat map, then
  Apple's dark, muted map fades in under the lights, darkened so they still stand out. Nothing jumps along the way.
- **Gestures:** drag to turn, with a little glide; pinch to zoom around the fingers; double-tap to jump closer. The map always
  keeps north up.
- **Opening:** the earth turns into place in under a second and stands still. It settles with your home in the
  center. From the Home tile it's the same earth, only larger: it opens in the position the tile shows, without turning first.
  *(2026-12-23)* The whole-earth button also flies back to home.
  *(2026-12-25)* From the photo page the earth stands above the photo's place and then flies down to its town in about a second,
  to a view 40 km wide, or 300 km when the photo has no town. The place stays in view all the way. A white ring marks the
  photo's light or round photo until the map is moved. No people filter. With Reduce Motion the page opens there at once.
- **Home** is the one picked in Settings *(2026-12-23)*, otherwise it comes from the photos: where most photos between 8 pm and 8 am were taken in the last two years. Without
  such photos, the earth shows the side with the most photos.
- **Title,** top left: "atlas" in the thin title style, and under it "22,505 photos · 34 countries". Zoomed in, it names the
  country or the city in view, with "239 photos here". With several countries in view and none above 55% of the photos, it
  stays "atlas". On a view about 60 km wide or less, the city with more than 55% of the photos in view is the title, so a few
  photos from a neighboring town don't turn "Hyderabad" into "India". *(2026-12-23)*
- **Buttons:** back at the bottom left; people in the middle; All photos at the bottom right, on the day of the newest photo in
  view, or of the opened light. Top right, only once zoomed in: a globe button that flies back out to the whole earth.
- Round photos fade out as they slide under the title or the bottom bar.
- Apple's Maps label and Legal link stay visible and tappable whenever Apple's map shows.
- While the library loads: the earth, with "Reading your library · 45%".

### Tapping a light

- **Any light or round photo opens the photos taken there.** *(2026-12-23)* The nearest light within 22 pt of the finger counts.
- A white ring marks it right away. A single tap waits just long enough to rule out a double tap, which only zooms.
- **On iPhone, and on an iPad page under 800 pt wide, the photos open as a page of their own.** *(2026-12-23, replaces a
  sheet over the map.)* It is the page Years ago today and By heart use, and it grows out of the tapped light; going back
  shrinks into it. The map is then exactly where it was.
- **Title:** the place's name in the thin title style, then "Italy · 41 photos · 2018 to 2023" (without the country when only one
  city is in view). Names of groups: one city, else one country ("3 places"), else "14 countries". Photos without a city use the
  country; with neither, "somewhere". With people picked, a second line says "With Ana & Joe", or "Only Ana & Joe".
- One section per year, newest first, with the year, "21 photos", and a 2 × 2 cover. Buttons as on the other pages: back at the
  left, Jump in the middle (the years), All photos at the right, on the newest day of the year at the top.
- A photo opens in the Viewer, over all photos of that light. Select, share and delete work as in the other grids. When nothing
  is left on the page, it closes.
- **On a wide iPad page** the photos open beside the map, see iPad. There another light switches to its photos, and empty map or
  the close button closes them.

### People *(2026-12-23)*

- The middle button is a white capsule: three faces and "Everyone". A tap opens a glass panel above it with a row of named
  people, most photographed first, that scrolls sideways.
- Pick one or more: only lights with photos of all of them stay, and all counts follow. The panel reads "WITH ANA & JOE" and
  "Others can be in them too", with the glass **With · Only** switch from People over time; Only keeps photos of exactly them.
- The button then shows their faces and "With Ana & Joe", or "With 3 people" from three on. Tapping a picked face takes it
  out; with nobody picked it's everyone again.
- If nothing matches: "No photos of Ana & Joe together", on an earth without lights. While a person's photos load, the lights
  stay and the face shows a small spinner. If loading fails, the pick is undone and the usual error message appears.
- The iPad's open side panel follows the filter, and closes when nothing is left in it.
- The filter lasts while the page is open. Without named people, the button isn't there.

## Home tile (Bento)

Tile T1. *(2026-12-23)* Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look, with the new name.

- **The dark earth with your lights,** large and cut off by the tile's edge, on a black sky with faint stars. The usual dark fade
  at the bottom.
- **Every time the app is opened,** as soon as the tile is on screen, the earth starts with your home in view and
  turns to another place you took photos (0.95 s). Then it stands still. No haptics.
- **Only lights, no round photo.** *(2026-12-23)* The photos are for the page.
- **Which place:** a random one, at least 100 km from the one before, and not one of the last 5 when there are enough. Each area
  has the same chance within those rules. When home is known, favor eligible places at least 1,000 km from it.
  With only one area, the earth stands still on it.
- **Title block,** the standard one: a globe emblem (`globe.americas.fill`) with "34 countries" ("12 places" when it's all one
  country), then "Atlas".
- **A tap opens Atlas with the earth in the same position.** *(2026-12-23)* A tap during the turn opens it where the turn ends.
- The tile keeps its place while the library loads: the earth without lights.

## Places goes away *(2026-12-23)*

- The section leaves the iPhone's bottom bar, with its year slider, visits chart, people sheet and the 3D view (Tip the map).
- **iPad:** Atlas takes Places' spot in the sidebar and opens there as a section. The trips listed in the sidebar open their
  own trip page, newest first, at most 5.
- One impossible day stays, opened from its own spell. It keeps naming a photo's trip.

## Accessibility

- **Reduce Motion:** no turning, gliding, sliding or splitting; views crossfade. The tile simply shows its next place.
- **VoiceOver:** the earth is one element: "Earth, 22,505 photos in 34 countries", adjustable to zoom in and out. After it come the
  groups in view as buttons, biggest first, at most 22, from space too: "Florence, 260 photos". "Whole earth" is a button. Opening a group moves
  the focus to the title of its photos; the escape gesture goes back to the map.
- Tile: "Atlas: 34 countries".
- Touch targets are at least 44 pt. **Reduce Transparency:** solid panels.

## iPad

The earth is centered and grows with the page, at most 620 pt across. On a page at least 800 pt wide the photos open in a panel on the
right, 400 pt wide and full height, instead of a page, and the map slides the light clear of it at the same zoom. Pointer: scroll to zoom, drag to turn. Keyboard: Escape closes the panel.
