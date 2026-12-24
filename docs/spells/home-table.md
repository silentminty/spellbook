# Home layout: the Table

A second way for Home to show the spells, next to Bento. Bento stays as it is and stays the default. The Sky, Book and Reading
layouts are removed. This is a trial: the owner compares the Table with Bento on the phone.

Mockup source, with exact shapes and colors: `docs/mockups/spells/HomeTable.dc.html` (its pictures are stand-ins that aren't in
the repo). The pocket watch and the photo in the projector came later and aren't in it.

## What it is

Home as one dark table seen from above. Nothing is a tile. Today's photos lie in front as a pile of prints, and every spell is an
object on the table. One warm light follows you as you scroll: the object under it wakes, shows its name and moves. All the
others lie still in the half dark.

It takes over the whole Home page on iPhone: today's fan, the day row and the spells deck are replaced by the table. On iPad,
Home stays as it is, and a synced "Table" choice shows as Bento there.

## The objects

| Object | Spell | Shows | Awake |
|---|---|---|---|
| Pile of prints | Today | The photos of the day Home shows (today, or the newest day with photos), white-edged, four at a time | Swipe sideways for the next photo |
| Box of prints | All photos | Photos from up to three years (the newest, the oldest and one between), newest in front, with year tabs | Nothing moves |
| Tear-off calendar | Years ago today | Month and day | The page lifts, showing a photo from this day in an earlier year |
| Radio | Echoes | A lit dial with the library's years | The needle tunes to the current sound's year. Silent |
| Heart locket | By heart | The current favorite | Beats like a heart |
| Globe | Atlas | The dark earth with your lights | Turns slowly |
| Photo-booth strip | People over time | The top four named people, and the first one's name on the line. A tap on a face opens that person | The strip straightens a little |
| Color fan | Palette | This year's twelve months, each in its three colors | Fans open; closed when asleep |
| Slide projector | Spin | The tray, with Spin's photo as a white-framed slide sticking up from it | The lamp comes on, the tray turns, and the beam throws the same photo onto the bare table |
| Gilt frame | Live portraits | Today's portrait | The portrait moves, as on its Bento tile |
| Folded map | Trips | The last trip's route. No trip yet: a blank map | Up to three of its photos stand up |
| Open pocket watch, black steel | Daydream | The day's photo in the lid; below it a 24-hour dial with noon on top and a ring for dawn, day, evening and night | The hand sweeps once from 5 AM to now while the day's earlier photos pass in the lid. A small sun rides on the hand, a moon after dark |
| Glass ring | Wide world | Today's panorama as a ring, a small figure inside | The panorama turns |

- Each object shows real photos from the same place its Bento tile gets them. No new requests or permissions.
- A new day fades to the next photo on the projector while its tray turns.
- The watch's edge is bright enough to find it asleep. Asleep, its hand rests at 5 AM; after the sweep it keeps the time.
- Search stays the round glass button that floats over Home; it isn't an object.
- An object is on the table only when its spell is available and not hidden, the same rule as in Bento.

## Layout

- Designed at 390 pt wide and scaled to the screen's width. Rows from top to bottom: Today; All photos and Years ago today; Echoes
  and By heart; People and Atlas; Palette; Live portraits and Spin; Trips; Daydream and Wide world.
- **Zig-zag:** the two objects of a row don't lie side by side. The left one comes first and the right one starts about halfway down it,
  so the light goes left, right, left, right down the table. They still overlap in height, so the table doesn't become a list.
- When one object of a row is missing, the other moves to the middle. When both are missing, the row closes up. No holes. A lone
  object isn't lowered, and its row is shorter.
- The heart is larger when it is alone in its row (150 × 188) than beside the radio (104 × 130).
- The projector lies low enough that its beam and photo fall on bare table, below the gilt frame.
- The "Edit" button lies about 100 pt below the lowest object and its name, also when something was carried to the very end, and clear of the
  search button.
- **A phone on its side:** the table is centered and at most 520 pt wide. A screen that short gets a narrower table, so that the pile
  and its name are on it when Home opens, and the header's title is smaller.
- Sizes, spots and tilts come from the mockup. The saved spell order isn't used here: on a table, a place is where you put something.

## Light and waking

- One object is awake at a time: the one nearest the reading height, which runs from the pile at the top of the page to the last
  row at the bottom, so every object gets its turn. Today is awake when Home opens.
- Every object stays awake for at least about 130 pt of scrolling, the last one too, so a quick swipe doesn't skip any.
- A moved object wakes where it lies now. The reading height then runs from the highest object to the lowest, and objects lying
  at one height take turns. If something was carried above the pile, it is awake when Home opens.
- **Sticky light:** while a finger scrolls, the light stays on its object until the reading height is two thirds of the way to the next
  one, up or down, so it never flickers between two.
- **Locking on:** let go, and the table comes to rest with one object at the reading height, never between two. A small scroll goes to
  the next object, a hard flick passes several. The top of the page and its end, with the "Edit" button, are resting places too.
- On letting go the light goes straight to the object the table will rest on; the ones passed on the way stay asleep.
- A light selection tick each time scrolling moves the light. A flick ticks once.
- None of this while something is carried or the table is edited: then it scrolls freely, without ticks.
- The light slides to the awake object in about 0.7 s. That object is brighter, slightly bigger (1.05), and shows its name with one
  data line under it (heavy 18 pt, then 13 pt semibold): the same line its Bento tile shows.
- Motion runs only for the awake object, and only while Home is on top, the app is active and nothing covers it.

## Touch

- **Tap** an object: it opens its page, asleep or awake, on the subject it shows (that favorite, that sound, that portrait). The pile
  opens the Viewer on the front print. The box opens All photos.
- **Touch and hold** (0.33 s): the object lifts with a light haptic and follows the finger. Let go and it stays there. Near the top or
  bottom edge the table scrolls along. Objects may overlap; the last one put down is on top. This works with or without editing, and
  a hold on an object neither opens its page nor starts editing.
- While something is carried, motion rests, its name is hidden and the light waits.
- An object can't be put off the table or under the header.
- Places are a distance from the object's own spot in 390 pt units, so a row that closes up takes its objects along. A hidden spell keeps
  its place for when it comes back.
- Places, what lies on top of what, and Tidy up sync with the other Home settings, as one optional field: the last change wins as a whole.
  A document without it, or with objects a version doesn't know, stays readable and loses nothing. A change that arrives while something
  is carried or the table is edited waits until that ends.

### Editing the table

- Touching and holding the bare table, or the quiet "Edit" button at its end, starts editing. All objects wake their edges and rock
  slightly (a system-run animation), and a glass bar at the top shows **+**, the **Bento · Table** switch, **Tidy up** and **Done**.
- Each spell object gets a glass minus that hides it. Today and All photos have none: they always stay. What is put on top of
  an object covers its minus too.
- **+** opens the tray of spells that aren't on Home, the same one as in Bento (`home-bento-arrange.md`). A spell put back goes
  at the end of the saved order.
- Tidy up puts every object back in its own spot. It's dimmed when nothing has been moved.
- Objects can be moved but not resized. A tap opens nothing while editing, and the pile isn't swiped through.
- The header makes way for the bar. A change that syncing brings while editing shows when editing ends.
- Done, a tap on the bare table, leaving Home, or the app going to the background ends editing.
- Reduce Motion: no rocking; the minus shows that the table is being edited.

## Header

The same day line, large thin title and account button as today. No pill to return to today, because no other day can be picked.

## Loading and empty

- The pile and the box show as soon as the timeline has photos. Spell objects fade in below when the library is ready. Nothing already on
  screen moves.
- An empty library shows "No photos yet" where the pile would be.

## Accessibility

- Each object is one button: "Echoes, Laughter, 2021". The order is the rows' order. Actions on the object: Move up, down, left and right (24 pt a step).
- The pile also has Next photo and Previous photo.
- Reduce Motion: no turning, beating, sweeping or sliding light; the watch shows the time now. The awake object is lit and named, and is shown in its open state (fan open, photos standing).
  It doesn't grow, the pile's next photo is simply there, and objects don't slide into new places.
- Larger text: names, lines, the edit bar and the tray grow up to about twice their size. The bar takes two rows when one is too narrow, and the
  tray scrolls. The header grows less, and not at all on a phone on its side.
- VoiceOver goes to + when editing starts and back to the awake object when it ends; a two-finger scrub ends editing.
- Touch areas are at least 44 × 44 pt.

## Smoothness

The table must scroll without dropped frames, on a phone and with 100,000 photos.
- Scrolling changes the view only when another object wakes, never on each frame.
- A sleeping object does no work at all: no timers, display links, video, SceneKit views or live blurs. Shadows are drawn shapes, not live
  blurred ones.
- Pictures are asked for at the size they're shown.

## Decisions

- 2026-12-24: the owner picked the Table (H2) to try, after four mockups. Bento's code stays. The grid with
  iPhone-style move and resize (H1) may be taken up again, depending on how this one feels.
- 2026-12-24: the owner decided to remove Sky, Book and Reading. A saved or synced choice of one of them shows Bento.
- 2026-12-24: resizing objects isn't part of the trial.
- 2026-12-24: the magnifying glass in the mockup is left out, because the search button is always there.
- 2026-12-24: the Hold to arrange sheet goes away. The table is edited in place.
- 2026-12-24: the owner found that the second of two objects side by side went by too fast while scrolling, so the rows zig-zag.
- 2026-12-24: Daydream became an open pocket watch in black steel instead of a day wheel. The heart is larger when it lies alone.
- 2026-12-24: scrolling locks on to one object, the light is stickier, and each move of the light gives a tick. How sticky may still change
  after trying it on a phone.
- 2026-12-24: the projector shows and throws Spin's photo, and lies lower so that the beam misses the gilt frame.
- 2026-12-24: places on the table sync. Before, they were kept on the device only.
- 2026-12-24: the "Edit" button keeps its distance from the lowest object.
