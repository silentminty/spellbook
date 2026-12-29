# Spell: Years ago today

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-21, redesigned 2026-12-25. Owner decisions are dated. Points marked *(default)* were settled without the
owner; change them freely. Anything not listed here follows `docs/v1-spec.md` §5.2.

**Status:** the redesign (the corridor, the tile with the years inside each other, and the flight between them) is built for
iPhone; see [the plan](years-ago-today-redesign-plan.md). iPad has all of it too since 2026-12-29, with a layout of its own in
wide windows, described under "iPad". It replaced iPad's grid page.

## What it means

Photos and videos taken on **today's month and day in an earlier year**, grouped by year. It's a look back at
one calendar day across your whole library.

You stand in a corridor of years: last year's photo hangs in front of you, the older ones behind it, farther away the longer
ago they were. *(2026-12-25)*

Mockups: the [spells canvas](https://claude.ai/artifact/JLBpzExCmugHyLyHByvcxh), page "Years ago today". Picked: the page
**C · Looking down the years** and the tile **T2 · Down the years**. *(2026-12-25)* Not picked: a tear-off
calendar (A), all years on one clock (B), a sun that sets the time of day for every year (the bar in D; a year bar is clearer and
useful every day), and a tile with a folded corner (T1): its paper would peel against the finger, since back in time is finger right.

## Rules

- **Exact day only.** A photo counts when its month and day match today's. There's no "nearby days"
  fallback: on a day with no matches the spell hides (Spin covers surprises). *(2026-12-21)*
- **Which date:** the photo's local wall-clock date, where it was taken (`LocalClock`), not the phone's time
  zone.
- **Earlier years only:** any year before this one, including last year. *(2026-12-25)* Opened from the photo page, the page
  is about that photo's date, and then this year's photos are on it too ("This year").
- **Feb 29:** in a non-leap year, Feb 28 also shows Feb 29 photos. *(2026-12-21)*
- **What counts:** photos, videos and Live Photos. Trashed assets never count.
- **No cap:** a day with hundreds of photos shows them all. Only the card summarizes with counts.
  *(2026-12-21)*
- **On-device:** computed from the whole-library index the app already loads. Immich's own memories ("On this
  day") are not used. *(2026-12-21)*

## Wording

- One year back: **"Last year"**. Further back: **"N years ago"**. *(2026-12-21)*
- Card subtitle: "4 years · 38 photos".

## Icon

- SF Symbol **`clock.arrow.circlepath`** (`SpellLore.emblem(.yearsAgoToday)`). *(2026-12-21)* It is the spell's
  icon everywhere: the Home card (before the date line), the Book page and Arrange, and the back orb of a page
  opened from the spell (e.g. All photos from the Timeline orb), which leads back to the Years ago today page.

## A year's cover photo

- **One photo stands for each year,** on the tile and in the corridor, in this order *(2026-12-21)*:
  1. a favorite from that day (newest favorite first);
  2. a photo with a person in it, named people before unnamed;
  3. the newest photo of that day.
- **Finding people:** Immich's `POST /search/metadata`, with a taken-date filter around that day and
  `withPeople: true`, returns each asset's people (Immich 3.4.2; needs `asset.read`, which the app already
  requires, so no new permission). The search window is widened by a day on each side, and the results are
  filtered on the device by local date, because the server compares UTC instants. Only the years on screen
  are asked, and the answers are cached per day. With no network the rule falls back to 1 then 3.
- In the corridor, people are asked for the front year and the two behind it, and the answer never swaps the photo in front of
  you: a better cover that arrives late waits until you have moved on. *(default)*

## Home tile: down the years

Board T2; Bento on iPhone. The other layouts keep their look.

- **The photo fills the tile:** the cover of one year, the newest at first. Inside it, toward the right, a smaller window shows the
  next older year, and inside that one the year before it, up to three windows deep. The same idea as the corridor: farther away is
  longer ago. *(2026-12-25)*
- **The windows** have the tile's shape, rounded corners and a thin white edge, each a little under half the size of the one around
  it. They sit in the upper right (in the middle of the height on the wide tile) and never cover the words. *(default)*
- **Words,** as on every tile: the emblem and "Dec 25 · 7 years ago" ("Dec 25 · Last year"), then "Years ago today". The number
  of years and photos is no longer on the tile; VoiceOver still says it.
- **Swipe** sideways to move through the years. Finger right goes back: you fall into the window, which grows until it fills the
  tile. Finger left comes back out. It follows the finger, one swipe is one year, and it stops at both ends with a small give.
- At the oldest year there is no window left, and a day with only one year has none.
- It is still at rest. *(default)*
- **Tap** opens the page at the year that fills the tile.
- The swipe starts only when the finger moves more sideways than up or down, so scrolling and holding to arrange keep working.

## The page: looking down the years

Board C. Dark blue, no photo in the background, so the hanging photos carry the color.

- **Title:** the date in the thin lowercase style ("december 25"), above it "6 YEARS · 15 PHOTOS".
- **One photo per year,** upright, with rounded corners. The front one is in the middle, about three quarters of the screen
  wide. Older ones hang behind it, smaller and darker, and all recede toward one point, up and to the left, so each one peeks out on
  the same side. Walking is one steady motion, without swaying from side to side. *(2026-12-25)*
- **Distance is time.** A year without photos leaves its gap: 2019 to 2016 is a longer way than 2023 to 2022. A gap of more than
  five years counts as five. *(default)* There are no lines or numbers on the floor: each photo already shows its year.
  *(2026-12-25)*
- **On each photo** its year; on the front one also "7 years ago" and "Wednesday, 6:52 PM · Grand Canyon". Without a location, no
  place. A video shows its still with a small play badge.

### Moving

- **Drag right or down** to go back in time, left or up to come forward. It follows the finger, and goes on
  at the finger's speed when you let go. One swipe is one year, about 0.9 s for the longest way. Photos you walk past grow and fade
  out. It stops at both ends with a small give.
- **Tap a photo in the distance** to go straight to it.
- **Year bar** at the bottom, oldest on the left, as in Trips, Wide world and Saved days: a tap goes to that year. With only one
  year there is no bar. *(2026-12-25)*
- The system's swipe from the left edge still goes back.

### The day's photos

- **Tap the front photo** to open it in the Viewer. Swiping goes on through all of the day's photos, every year, the oldest first, so
  older years are to the left as in the corridor. *(2026-12-25)*
- Closing the Viewer returns to the corridor, at the year you swiped to. *(2026-12-25)*
- There is no grid of the day. *(2026-12-25, on iPad 2026-12-29)* Photos deleted anywhere leave the corridor; a year without photos goes
  too, and with none left the page says "No photos from this day in earlier years".

### Buttons

- **Bottom left** back, **bottom middle** the year bar, **bottom right** All photos: the front photo flies to its place, on that
  day. **Top right** Share: the front photo.

### Opening and closing

- From the tile, the photo that fills it grows out of its place on Home and becomes the front photo, about 0.3 s. Its windows fade
  and the corridor appears behind it. It opens at the year on the tile.
- Back returns the front photo into the tile, which then shows the year you ended at. If the tile isn't on screen, or the page was
  opened from somewhere else (Charms, another layout, the photo page), it is an ordinary push and pop.
- The system's swipe from the left edge is an ordinary pop; the tile already shows the year you ended at. The tile keeps the
  photo you came back with for that year. Touches wait until a flight has landed. *(default)*
- **From the photo page:** the page is about that photo's date, with "This year" too, and opens at the photo's year. There the
  photo itself hangs instead of the year's cover. *(default)*

### Limits

- Smooth with 30 years and with hundreds of photos on one day: one photo per year is loaded, small ones for the distance and the
  preview for the front one and its neighbors.
- No new endpoints and no new API-key permissions.

## iPad

Mockups: the iPad canvas, page "Years ago today". Picked: **A · Front photo on the right**, and Jump to as a sheet. *(2026-12-29)*
Not picked: B, the iPhone page as it is, which leaves the right side of a wide window empty.

### Home (iPad)

- The tile is the iPhone's, in [Bento](home-bento-ipad.md) and in a narrow window. Its photo flies into the page and back as on
  iPhone, also with the swipe from the edge. *(2026-12-29)*
- From Charms the page opens out of the calendar, as every spell does ([Charms on iPad](home-table-ipad.md)).

### The corridor (iPad)

- **Wide window** (wider than high, from 800 pt): the front photo is on the right and takes nearly the whole height, beside the
  title. The older years go to the left, level with its middle, so each has room. *(2026-12-29)*
- **Upright** (from 700 pt): the front photo is a little to the right and two thirds of the width; the older ones peek out on its left.
- **Narrow window:** the iPhone's page.
- The words on the front photo grow with it, up to 1.4 times the iPhone's. The year bar is as long as its years, in the middle.
- The three years nearest the front one on either side are sharp, since the distance is large here too.
- **Trackpad and mouse:** two fingers or the wheel walk as a finger does, and a photo in the distance lights up under the pointer.
- **Keyboard:** ← older, → newer, Return opens the photo, Escape goes back.

### Jump to

In a window of at least 760 × 600 pt, the jump lists of All photos and of the pages with sections (all favorites, a person's year,
Atlas photos) are a sheet in the middle, with the page dimmed around it. A tap beside it closes it. iPhone and narrow windows keep
the full screen. *(2026-12-29)*

## Accessibility

- **Corridor:** VoiceOver sees one adjustable element, "2019, 7 years ago, Grand Canyon, 2 photos"; swipe up for older, down for
  newer, double-tap to open the photo. The year bar and the buttons follow. Photos in the distance are hidden.
- **Tile:** adjustable in the same way.
- **Reduce Motion:** changing the year is a crossfade, on the tile and on the page; no flight, no walking.
- **Landscape and larger text:** the front photo fits between the title and the bar, never under them.
- Reduce Motion: the page opens with a crossfade, and there's no hero motion.
- Orbs and tiles keep 44 pt touch targets.
