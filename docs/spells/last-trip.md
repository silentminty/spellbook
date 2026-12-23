# Spell: Last trip

Defined 2026-12-22. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## What it means

Your last time away, as a **pop-up map**: the land cut out of paper, the route drawn on it, and a photo standing where
each day was.

## As built before this spec

For reference; the rules below replace it.

- Card: the newest detected trip's route over a dark map shape, with three photos along it.
- Tap: Places, on that trip. No page of its own.
- The newest trip always won, even a single photo taken on a drive, or a place visited every week.

## Which trip *(2026-12-22)*

Trips come from the app's own detection (`TripDetector`: photos taken more than 50 km from home). Home shows, in order:

1. The newest trip with **a night away** that ended in the last 12 months.
2. Otherwise the newest **day out** in the last 12 months with at least 10 photos.
3. Otherwise the newest **older trip**, with its age ("Porto · 3 years ago").
4. Otherwise the spell is hidden, and Arrange shows "Needs photos with locations away from home".

Never a trip:

- Anything longer than 60 days: that's a move.
- A place (within 25 km) visited more than 6 times within a year: that's a second home, or work.

These rules are for this spell only. Places keeps listing every trip it detects.

## What belongs to it

- Everything taken from the first to the last photo away from home, **with or without a location**. Photos located near
  home and trashed photos don't count.
- **Name:** the city when at least 60% of the located photos are from there, otherwise the country.
- **Day:** by the photo's local wall-clock date. Days without photos leave a gap in the numbers.
- **A day's photo:** its newest favorite; otherwise the middle photo of its busiest hour. A video only when the day has
  nothing else.
- **On-device:** everything comes from the library index the app already loads. No new Immich endpoints or API-key
  permissions. The land comes from Apple Maps, like the map in Places.

## The pop-up map

- The land is cut out of an Apple Maps picture: water is removed, lines and names on the water are cleaned away, and the
  edge is a rounded sheet. The paper has a visible thickness.
- Within a city (a map under 60 km wide) the streets are printed faintly on the paper, and the route goes from day to
  day. Wider maps are plain paper with the route through the photos.
- Photos stand upright however the map is turned. Days in the same spot are moved apart.
- Until the map arrives, or without a connection, the paper is a plain rounded sheet. Finished maps are kept on the
  device; "Clear image cache" in Settings removes them.

## Tap: the trip page

A tap opens its own page. Direction **C · Pop-up map** picked over A · Route line and B · Road; **D · Postcards** is the
backup if this one doesn't hold up. *(2026-12-22)*

- **Title:** the trip's name in the thin display style, then "Sep 12–17, 2026 · 6 days · 214 photos".
- **Trip arrows** (top right): left to the next older trip, right to the next newer one. For browsing only; Home keeps
  showing the trip picked above.
- **Map:** drag sideways to turn it. Tap a photo to choose that day: it rises and the others step back. On a trip with
  more than 12 days, 12 spread-out days stand on the map, plus the chosen one.
- **Day:** its place, date and count, and a strip of all its photos. A photo opens the Viewer over the whole trip.
- **Day numbers** below the strip choose a day too.
- **Bottom bar:** the back orb; **Play the trip**, which steps through the days and can be paused; and the Timeline orb,
  which opens All photos on the chosen day as a page on top, like Years ago today's. *(2026-12-22)*

## Home card

- **Bento** *(T2 · Pop-up map, 2026-12-22)*: the same map, swinging slowly while it is on screen. The standard card
  surface; the emblem (`map.fill`) leads the line "Italy · 6 days" above the title. While still away the line reads
  "Italy · day 4".
- **Sizes:** large: up to 4 days standing, with the photo count under the title; wide: up to 3; small: up to 2. The days
  with the most photos stand, as long as they have room.
- Book, Sky, Reading and Arrange keep their look for now.

## Accessibility

- Each standing photo and day number is a button: "Day 3, Taormina, Mon, Sep 14, 46 photos". Everything a drag shows can
  also be reached by the day numbers.
- Reduce Motion: the card doesn't swing, and choosing a day crossfades.
- At accessibility text sizes the page scrolls.
- Photos, arrows and day numbers keep 44 pt touch targets.

## iPad

- Same page, wider: the map up to 760 pt, the day's details up to 640 pt.
