# Spell: People over time

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-22. Owner decisions are dated. Points marked *(default)* were settled while the owner was away;
change them freely. Anything not listed here follows `docs/v1-spec.md` §5.4, which this document replaces.

**See also** `gallery-wall.md` (2026-12-23): the gallery wall as a second view, on iPad only for now.

## What it means

One person at a time, **almost full screen**, through the years: their best photos, one after another, with the
people they are most often photographed with one swipe away. Mockups: canvas rows "People — what the tap opens"
(options A–D, then A2, D2, A+D and the year page); the owner picked **A+D** with A's near-full-screen photo
(`PplFull`). *(2026-12-22)*

## As built before this spec

For reference; the rules below replace it.

- Card: up to 5 named faces, bobbing, names under. Tap: switches the dial to the People section.
- Page: a picker row for 1–3 people; a 220 pt round time-lapse portrait; Together / Any circles for several
  people; the shared time slider with a play button and magnifier.
- Owner, 2026-12-22: the tap must push a page like Palette and Years ago today; the circle is far too small; the
  slider with the play button is confusing. Together / Any, the round portrait and the slider go.

## Rules

- **No ages, anywhere.** Immich only knows a birthday when someone typed it in, so the app never shows an age.
  Years read "2024" and "2 years ago". *(2026-12-22)*
- **Named people only**, ranked by photo count (`PeopleStore.ranked` / `named`). The spell shows when at least one
  person is named (unchanged).
- **Built for hundreds of named people:** the page loads one person at a time. Loading costs the same with 5 or 500
  people. *(2026-12-22)*
- **Data, no new permissions:** a person's photos come from the paged metadata search with `personIds` and
  `withPeople: true`, which the app already uses for Years ago today. Each returned asset lists everyone in it, each
  with their face boxes. The app keeps, per asset of the person, the other named people in it and this person's
  face box. Immich 3.4.2 sends no face boxes with search results, so they come from `/faces?id=` (already used, face
  permission already granted), only for the months on screen and next to them. A box that arrives never changes what is
  on screen: the month on screen keeps its photo until the person has moved on. *(2026-12-25)*
- **Trashed assets never count.** Videos count in totals but are not picked for the photo or Play.

## The picks

Play and the photo step through **picks**, not every photo. *(2026-12-22)*

- Per month with photos of the person: **up to 2 picks**, each from a different local day.
- Order of preference: **favorites** first, then the photo where **their face is biggest** (face-box area as a
  share of the image), then the newer photo. Faces smaller than 1% of the image are skipped unless the month has
  nothing else. *(default)*
- If the person has more than 120 picks in all, keep 1 per month. *(default)*
- Picks run oldest to newest. Each pick knows why it was picked ("favorite") for the line under the name.

## Tap: the People page

The card tap pushes this page from Home (back orb wears the house). The People section (compact dial)
shows the same page as its root. Long-pressing a face anywhere (Viewer, Search, iPad inspector) pushes the page on
that person over the current page, without the section bar; a People page already on top just switches person
(`Router.openPeople`). *(2026-12-22)*

- **Opens on** the most photographed named person (or the one asked for), on their **newest pick**. *(default)*
- **The photo:** the current pick fills the top of the screen edge to edge, under the status bar; the photo and the
  ruler fill the whole first screen above the bottom bar *(2026-12-22)*, **positioned so their face sits in the same place every time**: face center at about 50% across
  and 38% down, face width about a third of the screen. The photo is scaled to fill, then shifted, never leaving a
  gap. Refine to eye level with `FaceAligner` when it finds eyes. Moving between picks crossfades. When the server
  has no face box for the photo (yet), find the face on the device with Vision; if there is none, put the photo's
  upper third at the face line instead of centering it. *(2026-12-22)*
- **On iPad the whole photo shows,** never cut, with rounded corners over a soft dark blur of itself that fills the page.
  In wide windows the faces, year, name and switches stand to its left; otherwise the name is under it. Windows
  narrower than 500 points look like the iPhone. Filling a wide screen cut most of a tall photo and stretched it until
  it looked grainy. *(2026-12-30)*
- **Sharpness:** the preview shows first. When the photo rests and the preview would be stretched by more than a
  fifth, the full-size photo replaces it, on iPhone too, but not during Play. *(2026-12-30)*
- Over the photo's lower fade: the **name** (thin display, left) and the **year** (thin, right), and under them
  "July · 2 years ago · favorite" (this year: just "December"; the year is already large). On iPad the Portrait ·
  Wall switch sits at the end of that line. *(2026-12-23)*
- **Tap the photo:** the Viewer, over all of this person's photos (not only picks), on this photo. **Swipe left or
  right** on the photo: previous or next pick.
- **Top row:** the last 5 people opened (most recent first; starts as the top 5 by count), each a 44 pt face. At the
  end an **All 48** glass pill opens a sheet: a search field and a grid of every named face (4 columns, name and
  count under), most photographed first. Picking one closes the sheet. Recents are stored on the device.
- **Year ruler** under the photo: one tick per year with photos of the person, all fitting the width, "'24" above and
  no counts (the pill has the shown year's); the current year is white and taller. *(2026-12-23)* Tap a year: its
  first pick. **Tap the current year again** to open it into its months: Jan–Dec ticks (empty months dimmed) take most
  of the width and the other years squeeze to the sides, following the photo across years; tap the current month to
  close them. *(2026-12-22)*
- **Drag along the ruler** to flip through the picks, a tick felt at each year. **Rest on a year** (about half a
  second) and it opens into its months under the finger; keep dragging through the months, and past December or
  January into the next or previous year's months. Letting go keeps the months open. VoiceOver: the ruler is one
  adjustable element ("2018, 276 photos"), with a Show months / Show years action. *(2026-12-22)*
- **Play** (glass circle at the ruler's leading end): steps through every pick from the oldest (while the ruler shows
  months, only that year's picks: "Play Maya in 2024" *(2026-12-22)*), one every 1.5 s with
  a slow crossfade, the ruler following along. Starting at the last pick starts over. Pause stops it; touching the
  photo, the ruler or another person also stops it. It stops by itself at the newest pick. Nothing plays until
  tapped.
- **Who they are with:** scroll down past the ruler (no button): "PHOTOGRAPHED WITH · 37" and a **constellation**
  of everyone this person is photographed with (not just the top 6), faces sized by photos together, biggest first,
  wrapping into centered rows (canvas mockup W2). Nothing shows when there is nobody. **Tap faces to pick several**;
  a picked face gets a ring, a check and its name, the others dim; tap again to unpick. A
  **With · Only** switch is beside the heading and always on the line under the name (on the iPad Wall, beside With…),
  also with nobody picked: *Only* then shows the photos where this person is the only one named ("only maya"). It is
  left out for someone who is never with anyone. *(2026-12-30)* *With* keeps photos that show all of them (others allowed),
  *Only* keeps photos of exactly them with no other named person. The photo, ruler, Play, counts and year pill
  follow ("maya with leo & nana", "only maya & leo"). Long-press a face: "Open Leo" switches the page to them.
  Switching person clears the picks. *(2026-12-22)*
- **Bottom bar:** back orb (leading); in the middle a glass pill "331 photos ›" that opens the **year page**
  for the year shown (while filtered, only those photos; while the ruler shows months, that month's count, opening the
  year page at that month) *(2026-12-23)*; trailing the **All photos** orb: the photo flies into its
  tile. **Share** is at the top right, under the row of faces. The iPad Wall still has share at the trailing end.
  *(2026-12-24)* What scrolls behind the bar fades out; the first screen ends at the ruler. *(2026-12-23)*
- **Empty states:** a person whose photos are all videos shows the newest video's thumbnail, without Play or
  ruler. Loading shows the person's face thumbnail blurred full size.

## The year page ("maya in 2024")

Pushed from the People page's middle pill (back orb wears the People icon). Laid out like the Years ago today
page. *(2026-12-22)*

- Title: the person's face (52 pt circle) beside "maya in 2024" in the thin lowercase display style, with
  "331 photos · 9 months · 2 years ago" under it. Opened while filtered, it shows only those photos ("maya with
  leo in 2024"), with the picked people's small faces on Maya's. *(2026-12-22)*
- **One section per month with photos, newest first** (December → January, like All photos; newest first inside
  each month too) *(2026-12-22)*: the month name in thin type and "48 photos". Then the
  month's first pick as a 2×2 cover, and the rest of the month's photos of the person as tiles. That's 3 columns on
  iPhone, 6 on iPad, and the layout leaves no gaps.
- Opens **scrolled to the month of the photo the People page was showing**. *(default)*
- Tap a tile: the Viewer over the whole page, in page order. Select, share and delete as on the Years ago today page.
- Bottom bar: back orb; in the middle a **Jump** orb (one row per month, tap to scroll there); trailing the **All photos** orb
  that opens All photos at the month at the top of the screen.

## Viewer: Show in All photos

The Viewer's ··· menu gains **Show in All photos**. It works wherever the Viewer was opened. It closes the Viewer and
opens All photos at the Days level, scrolled so that photo is in view, with a brief highlight on its tile.
Pushed on top of the current page, so swiping back returns there. If the Viewer was opened from All photos itself,
it just closes and scrolls. *(2026-12-22)*

## Home card

- **Bento: portrait strip** (canvas mockup T4). Your most photographed named people side by side (5 on the large
  and wide tiles, 3 on the small), each a recent photo of them with the face on one shared line. Every 3 seconds or
  so the spotlight moves along: one slice widens and shows the first name. **Tap a face: the People page on that
  person.** The photo is picked once a day from their 40 newest: favorites first, then the fewest other named
  people, then the newest; one `/faces` call places the face (else on-device Vision). Large: a "People over time"
  chip with the spell icon; wide: the icon and title in a panel at the leading edge;
  small: a "People" chip. Reduce Motion, off screen or in the background: the spotlight holds still.
  *(2026-12-22)*
- The Book keeps the bobbing faces (its tap still pushes the People page). Sky and Reading are unchanged.
- VoiceOver: each face is a button ("Maya", hint "Opens People over time on Maya").

## Accessibility

- The photo is one element: "Maya, July 2024, favorite", with the hint "Opens the photo"; it is adjustable (swipe
  up or down for the next or previous pick).
- Play: "Play Maya over the years" / "Pause". Ruler ticks: "2024, 331 photos". Faces: "Leo, 612 photos with
  Maya", selected when picked, with an "Open Leo" action; the switch: "With them" / "Only them". The current year's hint: "Shows its months".
- Reduce Motion: picks and Play cut instead of crossfading (Play still runs when tapped); the halo appears without
  popping in.
- Every control keeps a 44 pt touch target.

## iPad

- Same page, wider: the photo and ruler fill the content column's first screen; the constellation is below; the year page has 6 columns.
