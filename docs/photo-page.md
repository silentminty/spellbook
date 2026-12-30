# The photo page

All mockups, picked and not: [mockup canvases](mockups/README.md).

Defined 2026-12-25. This is the Viewer: the page that shows one photo or video. Anything not listed here stays as it is
(`docs/v1-spec.md`). The same page on iPhone and iPad (iPad since 2026-12-30; before, it had its own bars and an inspector).

Mockup: the [design canvas](https://claude.ai/artifact/JLBpzExCmugHyLyHByvcxh), page Photo, board P5. Its source, with exact
sizes, is `docs/mockups/photo-page/PhotoBoth.dc.html` (its pictures are stand-ins that aren't in the repo).

## What it means

One photo, in the same frame as the rest of the app, and a way into every spell it belongs to.

## Layout

- **Top left:** a small capitals line with weekday, time and place, and under it the date as a large thin title, like on Home. The
  year joins the small line when it isn't this year. A tap turns the photo over. After crossing a gap in time the small line
  shows the gap for a moment, as the date capsule did.
- **Top right:** Download, More like this ([Search](search.md)), then Share, which opens the share sheet with the original.
  Download saves the original to Apple Photos, a Live Photo with its motion, and says so. More like this is there when the
  server has Smart search. Both keep their room, unseen, on a photo that is only on the phone.
- **Bottom left:** back, with the icon of the page underneath. It replaces the arrow at the top.
- **Bottom middle:** the glass bar with the heart, the filmstrip and the trash, in the thumb's reach.
- **Bottom right:** All photos. The photo flies to its tile in the grid (`PhotoFlight`), as on the spell pages. Opened from All
  photos, back already leads there: the button is left out and the bar takes its room. Back from All photos returns to the photo
  (see Opening and returning).
- The photo keeps its frame, its glow behind it, and its badges (Live, RAW, Panorama, 360°, stack). Videos leave room for their
  controls.
- **The back on iPad:** on a wide photo the map is at the start and the words are beside it. An upright photo's back is the
  iPhone's, with the map above.
- Unchanged: tap for the whole photo without controls, zoom, swiping, swipe down to close, swipe up to turn over, touch and
  hold for Live Photos and faces, the silver when a heart is given, opening with sound.

## The star

**Hidden since 2026-12-27, for the time being** (`PhotoPageSpells.isOffered`). When it is on, it stands left of Download.

- The star shows only when at least one spell fits the photo.
- A tap lights it. The photo gets smaller and moves up, and the spells come out of it into an arc below: a round button with the
  spell's emblem and color, its name, and one short line about this photo. Fast: about half a second, each a moment after the one
  before.
- **One tap on a spell opens it at this photo.** Its page grows out of the button. Back returns to the photo.
- Swiping while the spells are out goes to the next photo, with its own spells. If none fit, they close.
- A tap on the photo or the star, or a swipe down, puts the spells away. Zooming and turning over wait until then.
- A playing video pauses while the spells are out.
- With one to four spells the arc stays centered, and the distance between two spells is always the same.
- The badges on the photo and a video's controls make way while the spells are out. A video goes on afterwards.
- After a swipe the next photo's spells wait up to a quarter of a second for the names of its people, so that all of them
  change together. A name that comes later joins at its place. For half a second after that, a tap still means the spell that
  was there before the others moved.
- Tapping the date or Info puts the spells away first, and then turns the photo over.

## Which spells, and where they open

At most five, in this order, so that the rarer ones win:

| Spell | Fits when | Line | Opens |
|---|---|---|---|
| Wide world | it is one of the spell's places | "Look around" | inside this photo |
| Live portraits | it is one of the spell's portraits | "See Maya move", or "See it move" without a name | this portrait |
| Trips | it was taken during a saved trip | "5 days in Iceland" | that trip |
| People over time | someone with a name is in it | up to two names, then "Maya and 3 others" | the first person, at this photo's year |
| Years ago today | the same date has photos in another year | "3 other years" | that date, at this photo's year |
| Atlas | it has a location | the town, or else the country | the globe, which flies down to that town, with a ring at the photo's spot |
| By heart | it is a favorite | "312 favorites" | this photo |
| Palette | it is a photo or video with a date | "Your 2026" | that year |

- Each spell's own rule decides; nothing here defines a second one. Hidden spells still count: hiding is about Home. Spells
  that are put away never show.
- The spell the photo was opened from is left out.
- Everything comes from what is already on the device, and nothing searches the whole library while the page draws. Names of people
  may arrive a moment later, with the faces the page loads anyway. No new endpoints and no new API-key permissions.
- **Trips:** a trip that is called after its places reads "5 days in Iceland". Any other name is the person's own and stands
  alone. When two trips hold the photo, the shorter one opens.
- **People over time:** the first person is the one with the largest face. Their year opens at the photo's month.
- **Years ago today:** the page is about the photo's date, so it also shows this year's photos from that date. A photo from
  February 29 opens February 28 when this year has no 29th.
- **Atlas:** opening it at a photo clears a people filter that is still on, which could hide the photo. A place without a name
  is "Somewhere".
- **By heart:** one favorite is enough, although Home shows the spell from five on.
- **Wide world:** the photo opens with All places underneath, as always, but back skips it and leads to the photo in one step.
  While the spell is hidden from Home, a panorama
  without a 360° mark may be missing until the spell has been opened once: the photo page doesn't load the list of camera photos.

## Opening and returning

The photo page covers the app. When a spell opens, the cover closes and the spell's page is on top of the page underneath, without
its slide. Its back button opens the photo page again at the same photo, with the spells still out, and takes the spell's page away
underneath.

- A picture of the page that is left covers the app while the pages change (`SpellPassage`). Then a round opening grows out of the
  spell's button until the spell's page is there, and on the way back the page shrinks into the button.
- The back button shows a photo, and VoiceOver says "Back to the photo". The swipe from the edge pulls the spell's page away from
  a picture of the photo page (`PhotoSwipeBack`). When that picture is out of date (the phone was turned, the app was in the
  background, the photo is gone), the swipe does what the button does.
- **From search:** search closes and the spell opens on the section's own pages, where its page works as usual. Back brings search
  with its text, results and scroll position, and the photo on top of it.
- **All photos** opened from the photo works like a spell: back and the swipe return to the photo, also from search. Without the
  flight (Reduce Motion, or a photo that can't fly) the page fades in.
- **Forgetting the photo:** Home, another section and search forget it; back is then an ordinary back button. Another page of the
  same spell doesn't, such as All favorites from By heart, and neither does All photos opened from the spell: each back is one step.
- A photo opened from the spell's page and closed again returns to the spell, whose back still leads to the first photo. This also
  holds when that second photo led to another spell.
- **Deleted photos** are left out on the way back. If the photo itself is gone, its neighbor opens; without any photo left, the
  page underneath.

## Accessibility

- Every button is at least 44 pt. VoiceOver reads a spell as one button: "Trips, 5 days in Iceland". When the spells come out, focus
  moves to the first one; the two-finger scrub puts them away.
- Reduce Motion: the spells and the spell's page fade in, and nothing flies.
- Larger text: names and lines grow until two spells would touch. Beyond that (from the text size xxxLarge) the arc becomes a
  list that scrolls.
- On a phone on its side the spells stand in a column beside the photo.

## Decisions

- 2026-12-25: P5, which joins two of the five first mockups: the app's usual buttons (P1) and the spells of a photo (P4). Not
  picked: the print on the lamp-lit table (P2) and the full-screen photo with its moment as a fan (P3).
- 2026-12-25: one tap opens a spell; no "Open" button. The star is at the top right and Share is in the menu, so that the filmstrip
  keeps its place in the bar.
- 2026-12-25: a Share button replaces the "…" menu on iPhone. Only Share had no other place on the page.
- 2026-12-25: back from All photos returns to the photo. Before, it led to the page under the photo.
