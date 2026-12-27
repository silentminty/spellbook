# Spell: Trips

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-22. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## What it means

Your trips, each as a **pop-up map**: the land cut out of paper, the route drawn on it, and a photo standing where
each day was.

## As built before this spec

For reference; the rules below replace it.

- Card: the newest detected trip's route over a dark map shape. Tap: Places, on that trip.
- First version of the pop-up map (2026-12-22): trips were detected (over 50 km from home) and the spell picked one. The
  owner liked the design, but the detected trips were wrong too often: a photo from a plane over the US made a trip
  called "United States". Since then **you add the trips and the app only suggests them**. *(2026-12-22)*

## Your trips *(2026-12-22)*

- The spell is called **Trips** (it was "Last trip"; the internal id stays `lastTrip`). *(2026-12-22)*
- It shows only trips you added. Home shows the one that ended last; a tap opens all of them. *(2026-12-23)*
- A trip is a name, a first day, a last day, two switches (photos without a place, photos from the plane) and the photos
  you added or took out by hand. It never changes or moves photos in Immich.
- Saved **on the device**, for the server and user (not the API key, so a new key keeps them). Signing out and "Clear
  image cache" keep them. A damaged file is set aside, never overwritten silently.
- **Later, not now:** saving a trip as an Immich album, and using existing albums: one that matches a suggestion's dates
  and photos would lend it its name, so nothing shows twice. Both need new API-key permissions.

### What belongs to a trip

- Every photo and video whose local day falls within the dates. Trashed ones never.
- On the first and last day, photos taken at a usual place (below) are left out, as long as the trip has located photos
  elsewhere.
- **Without a place** (friends' photos from chat apps have no location): in by default, by their date.
- **From the plane** (below): in by default, but never used for the name, a day's place, the cover, the route or the map.
- **Taken out by hand** *(2026-12-22)*: long-press a photo on the trip page or in Check the trip, "Remove from trip"; or
  Choose photos (in the … menu and Check the trip), a grid of the trip's days where you untick what doesn't belong and
  tick it again to put it back. They stay in Immich, and no longer count for the days, the route or the map.
- **Photos from friends saved later:** only the ones you pick (see From friends).

## Suggestions *(2026-12-22)*

A suggestion is a stretch of days away from your usual places. There is no home location in these rules.

- **Usual place:** an area of about 25 km with photos in more than 6 different weeks within a year. It counts as usual
  for the days inside such a year, so an old home is usual for the years you lived there.
- **Start and end:** it starts on the first day when most located photos are away from usual places and lasts until a day
  when most are at one. Days without located photos don't split it; more than 5 of them in a row do.
- **Kept when** it has at least 2 days, or 1 day with at least 10 photos; and at most 60 days.
- **Left out when** its dates overlap a trip you already have. Newest first, grouped by year.
- **From the plane:** photos within 10 minutes of each other form a moment. A photo is from the plane when its moment
  moved faster than 250 km/h (over at least 3 km), or the way to the moment before or after was faster than that (over at
  least 20 km), **and** no other photo was taken within 5 km of it 10 minutes to 12 hours earlier or later. When that
  would leave a trip without any located photo, none of its photos count as from the plane.
- **Parts:** places within 1,000 km of each other, directly or through places in between, are one part. A part is **on the
  way** when its photos span less than 24 hours and another part's span more.
- **Name of a part:** the city when at least 60% of its photos are from there; otherwise the state, by the same rule;
  otherwise the country; with several countries, the top two ("Italy & France").
- **Name of a trip:** its parts' names, without those on the way: "Alaska", "Colorado & Alaska", at most three; more than
  three use their countries. Repeated names appear once.
- **State names** aren't in the timeline, so they come from the details of one photo per city (`GET /assets/{id}`, covered
  by `asset.read`) and are remembered on the device. Until then, or offline, the country is used.

**Test case:** fly to Alaska with photos from the window, a few hours in Denver, then Anchorage, Seward, Talkeetna, Denali
and Fairbanks. One suggestion, named "Alaska"; Denver is on the way. With three days in Colorado: "Colorado & Alaska".

## Add a trip

Canvas mockups "Add a trip", "Check the trip" and "Photos from friends". *(2026-12-22)*

- **Add a trip** (the + on all trips; that page itself while there are no trips): a search field for a place or a
  year; **Choose dates myself**; and the suggestions by year, each with its cover, name, dates, number of cities when
  more than one, and photo count. Your trips are listed with a checkmark; a tap opens them.
- **Check the trip:** a small pop-up map, a strip of the photos that would be in the trip (a tap shows one full screen;
  swipe through the rest) *(2026-12-22)*, the name, first and last day, "31 photos without a place" and "6 photos from the
  plane" with switches, and "23 saved after you got home" with **Pick**. Rows with nothing to show are left out. The count
  and map follow the changes. **Add trip** saves and opens it. Days can't be later than today.
- **From friends:** photos without a place dated in the 7 days after the last day and not in another trip, grouped by the
  day they were saved. **Nothing is selected at first** *(2026-12-22)*, because screenshots can be among them.
- **Editing:** the … menu on the trip page: Edit trip (the same screen, with **Done**), Choose photos, Photos from friends, Remove trip
  (asks first and says the photos stay).

## The pop-up map

- **Land on a sea sheet** *(2026-12-23)*: the land is cut out of an Apple Maps picture and lies, a little raised, on a rounded
  sheet in the sea's own colors. Both have a visible thickness, and a photo always stands on one of them. Before this the
  water was cut away, which left islands and beaches in scraps with photos standing on nothing.
- The map is printed on every sheet in soft colors: mountains, rivers, roads and names. Rivers are printed, never cut out.
  Names that cross the coast stay whole, level with the land. Without a coast the land is the whole sheet; out at sea
  there is only the sea.
- On a map under 60 km wide the route goes from day to day; on wider maps, through the photos.
- **The route line** *(2026-12-23)* joins the places with photos in the order they were taken; it doesn't follow roads. It
  goes through every stop and reaches each standing photo. Walking around in one place is one stop, and a short way out
  and back is left out. On the whole map a chosen day's part stays bright and the rest fades; the way to a stop belongs
  to that stop's day.
- Photos stand upright however the map is turned. Days in the same spot are moved apart.
- **Several parts:** the main part (most days, then most photos) is the big map. Each other part is a small sheet beside
  it, in its real direction, joined by a dotted flight line; its photo stands on it. With more than two other parts, one
  map shows everything. A small sheet shows at least 150 km (about 95 miles) across and has its place's name under it, so a
  few hours at an airport still look like somewhere. *(2026-12-23)*
- **Only a photo with a location stands on the map** *(2026-12-23)*. A day's cover is picked from its photos with a place
  when there are any: a friend's photo without one used to stand where another photo was taken.
- **Wide maps** *(2026-12-23)*: Apple Maps draws at most half the world in one picture and shifts anything wider. Those maps
  are put together from nine pictures. A map is never wider than the world.
- Until the map arrives, or without a connection, the paper is a plain rounded sheet. While it is on screen the app keeps
  asking: a request is given up after 12 seconds, the next one waits longer each time (up to a minute), and coming back
  online or to the app asks at once. *(2026-12-23)*
- The map's edges are rounded, so a photo more or less usually keeps the same map. When the map does move a little, the old
  one stays in its right place until the new one is there. *(2026-12-23)*
- Finished maps are kept on the device; "Clear image cache" in Settings removes them. A map with missing pieces is asked
  for once more, and never kept.

## Tap: all trips *(A1 · Shelf of maps, 2026-12-23)*

The spell opens on every trip at once; before, the only way to look at them all was the trip strip.

- **Title** "trips", then "10 trips · 70 days away" (a day in two trips counts once), and **+** (Add a trip) top right.
- **By year,** newest first, by the day a trip started. Each trip is its own small pop-up map with one photo standing on
  it, its name, and "Sep 12–17 · 6 days". Two to a row on iPhone, more on iPad, one at accessibility text sizes.
- A tap opens the trip. An orange mark stands beside the trip that was open last.
- **Bottom bar:** the back orb, the year bar *(2026-12-24, oldest on the left; the same as in
  Wide world and Saved days)*: a button for each year (hidden with only one) that jumps to it. All photos is on the trip's own page.
- **New suggestion:** when there is one newer than your last trip, a small line under the title: "Been somewhere? Porto,
  Aug 10–12". A tap checks it; × hides that one for good. Never on Home.
- Without trips the page is Add a trip.

## The trip page

A trip opens its own page. Direction **C · Pop-up map** picked over A · Route line and B · Road; **D · Postcards** is the
backup if this one doesn't hold up. *(2026-12-22)*

- **Title:** the trip's name in the thin display style, then "Sep 12–17, 2026 · 6 days · 214 photos".
- **…** (top right): the menu above. The back orb, with a grid symbol, goes back to all trips. *(2026-12-23)*
- **Trip strip** in the bottom bar, in place of arrows *(S1, 2026-12-22, picked over S2 · Standing timeline to match the
  other spells)*: the Live portraits month strip, shared in code. Same height, fixed center marker, ticks and year labels,
  oldest on the left; drag, flick or tap. Months with a trip have an orange mark. The label is "Sicily · Sep 2026".
  A flick goes to the next trip that way, however far or close it is; a longer drag settles on the nearest one; a tap beside
  the marker goes at least one trip that way *(2026-12-23)*. At most 6 empty months are drawn between two trips. Hidden with one trip.
- **Map:** drag sideways to turn it. A drag from the edge of the screen goes back instead. The page opens on the whole trip (the map symbol before the dates). With
  more than 6 photos to stand, at most 8 do: the days with the most photos, with room between them, and at least one on
  every sheet *(2026-12-23)*. The chosen day always stands.
- **A day up close** *(2026-12-22)*: a date, or a tap on its photo, zooms in to a map of just that day, at least 5 km
  wide, with a photo at each of its main stops (at most 5). A tap on one opens it in the Viewer. A day without a place,
  or one that covers most of the trip's map, stays on the whole map with its photo raised.
- **Day:** its place, date and count, and a strip of all its photos. A photo opens the Viewer over the whole trip.
- **Dates** below the strip ("Sep" over "12") choose a day too; they replaced the day numbers 1, 2, 3. *(2026-12-22)*
- **From friends:** photos added by hand and dated after the trip have their own tab (a people symbol) after the
  dates. They don't stand on the map.
- **Play** is a small glass circle before the dates, like the one on the People ruler. It draws the
  whole trip's route stop by stop, then steps through the days, zooming in on each and drawing its route *(2026-12-23)*. Trips of one day have
  neither Play nor the whole-trip tab.
- **Bottom bar:** the back orb, the trip strip, and the Timeline orb, which opens All photos on the chosen day as a page on
  top, like Years ago today's. *(2026-12-22)*

## Home card

- **Bento** *(T2 · Pop-up map, 2026-12-22)*: the same map, swinging slowly while it is on screen. The standard card
  surface; the emblem (`map.fill`) leads the line "Italy · 6 days" above the title. While still away the line reads
  "Italy · day 4".
- **Sizes:** large: up to 4 days standing, with the photo count under the title; wide: up to 3. The days
  with the most photos stand, as long as they have room.
- **Small** *(2026-12-23)*, its usual size, like Palette's: one big photo fills the tile, the cover of the day with the most
  photos, with the line and title on it.
- An older trip reads "Porto · 3 years ago".
- **Before the first trip:** a blank sheet with a dashed photo frame, "No trips yet" and "Add your first trip"; the large
  tile adds "7 places to choose from". A tap opens Add a trip. Home never shows a guess. *(2026-12-22)*
- **Shows when** the library has any photo.
- Book, Sky, Reading and Arrange keep their look for now. Without a trip their line is "Add your first trip".

## Accessibility

- Each standing photo and date is a button: "Day 3, Taormina, Mon, Sep 14, 46 photos". Everything a drag shows can
  also be reached by the dates.
- Reduce Motion: the card doesn't swing, the route is there at once, and choosing a day crossfades instead of zooming.
- At accessibility text sizes the page scrolls.
- The trip strip is one adjustable element ("Trips", "Sicily, September 2026"); each step is a trip.
- Photos, buttons and dates keep 44 pt touch targets.

## Elsewhere in the app

- Places, the iPad sidebar and One impossible day use your trips instead of detected ones. *(2026-12-22)*

## iPad

- Same page, wider: the map up to 760 pt, the day's details up to 640 pt.
