# Home on iPad: Bento

Bento is the only layout on iPad since 2026-12-30: [Charms](home-table-ipad.md) is put away there for now. It opens on the photos: a big fan of the day's prints with the recent days beside it, and every spell
in a grid below. The page scrolls. All photos opens from the header, on its own page.

This page says what is different on iPad. The tiles themselves are [the iPhone's](home-bento-arrange.md): their pictures, words and motion.

Mockups: the iPad canvas ([all canvases](../mockups/README.md)), page Home, row "Home again: photos first", idea **C · Big fan**, landscape and portrait.
Where a mockup and this page differ, this page is right. In the mockup a tap turns the fan to the next photo; in the app it opens the Viewer.

This replaces the Bento of 2026-12-27, one grid that filled the window with today's photos as a tile. Build order: [the plan](home-bento-ipad-photos-plan.md).

## What goes away

- The Today tile. The fan is not a tile: it can't be moved or hidden, and always comes first.
- Everything on one screen. The spells start near the bottom of the first screen and are scrolled to.
- Still gone since 2026-12-27: the photo grid under the spells, and the iPhone's deck with its three tile sizes. What an iPhone syncs doesn't change.

A narrow iPad window (compact width) still shows the iPhone's Bento. An iPhone wide enough for regular width keeps the page it has now.

## The page

From the top, all in one scroll view, 28 pt from the window's safe sides:

- **Header:** as before. The day line and the large thin title on one line at the top left; at the top right an **All photos** glass pill, the round Search button and
  the account button, all 52 pt high. ⌘F still works. The title follows the day the fan shows. On another day than the newest, a glass pill
  ("Today" or "Latest", as on iPhone) stands before All photos and goes back. The header scrolls away with the page. Edit is no longer here.
- **The fan and the recent days,** next to each other in a wide window and under each other in a tall one. See below.
- **"Spells"** as a section title, then the grid, then a quiet "Edit" centered under it, as on iPhone. 28 pt below that the page ends.

**Wide** is a window at least as wide as it is high *and* at least 1000 pt wide. Everything else is **tall**. Sizes come from the window
(W × H, with its safe areas), so they fit every iPad and window size:

| | Wide | Tall |
|---|---|---|
| Front card | 0.61 × H high, at least 340 | 0.56 × H high, at least 340, and no wider than 0.64 × W |
| Card's shape | width = 0.786 × height, as on iPhone | the same |
| The fan's area | from the left margin to 40 pt before the recent days, card centered in it | the full width, card centered |
| Recent days | a column at the right margin, W ÷ 4 wide, between 280 and 360 | one row under the fan |
| Day tiles | 2 columns, up to 3 rows, 14 pt apart, sharing the fan's height under the title | up to 6 in one row, sharing the width, 146 pt high |

At 1180 × 820 that is a card of about 393 × 500; at 820 × 1180 about 519 × 661.

- The side cards reach past the fan's area behind the margin or toward the days. They never cover a day tile or take its taps.
- **With one day or none** there are no recent days (the same rule as on iPhone), and the fan has the full width in a wide window too.

### The fan

- The iPhone's `FanStackHero` with all its rules: four cards, a swipe goes through all photos of the day, the caption with the time and "1 of 6", and the cards dealt in
  from below when the day changes. It is the same view with other sizes, not a copy.
- **A tap on the front photo opens the Viewer on it,** as on iPhone. A tap on a side card brings that to the front.
- The photo flies into the Viewer and back into the fan, and the fan has turned to the photo you ended on, if it is of that day.
- A two-finger swipe on a trackpad turns it too. With keyboard focus, ← and → turn it and Return opens the photo. The pointer lifts nothing: the card already moves.
- An empty library says "No photos yet" in the fan's place.

### The recent days

- Title and days from `HomeData`: "This week", a range or "Recent photos", and the newest days with photos. iPad shows up to 6 of them, the iPhone 7.
- A tile is the day's newest photo with the day's name and "12 photos" at the bottom left, corner radius 22. The day on show has a 3 pt white ring and full
  color; the others are slightly dimmed. No sideways scrolling.
- A tap deals that day into the fan. Tapping the day on show does nothing. The pick goes back to the newest day when the app goes to the background.

### While the library loads

The header, the fan and the days need only the newest photos, so they show as soon as those are there and never wait for the spells. "Spells", the grid
and Edit come in together once the deck's data is ready, as on iPhone, and nothing above them moves. No spinner and no placeholder tiles.

## The spots

The spots have the sizes, and tiles fill them in order. Column, row, columns wide, rows high:

| # | At first | Wide, 6 × 4 | Tall, 4 × 5 |
|---|---|---|---|
| 1 | Years ago today | 0, 0, 2, 2 | 0, 0, 2, 2 |
| 2 | Atlas | 2, 0, 2, 2 | 2, 0, 2, 2 |
| 3 | Daydream | 4, 0, 2, 2 | 0, 2, 1, 2 |
| 4 | Live portraits | 4, 2, 2, 1 | 1, 2, 1, 1 |
| 5 | People over time | 0, 2, 2, 1 | 2, 2, 2, 1 |
| 6 | Trips | 2, 2, 2, 1 | 2, 3, 2, 1 |
| 7 | Spin | 4, 3, 2, 1 | 1, 3, 1, 1 |
| 8 | Wide world | 0, 3, 2, 1 | 2, 4, 2, 1 |
| 9 | By heart | 2, 3, 1, 1 | 0, 4, 1, 1 |
| 10 | Palette | 3, 3, 1, 1 | 1, 4, 1, 1 |

The columns share the width, with 14 pt between tiles and a corner radius of 26 pt. A cell is 0.94 × its width high, at least 140 pt.

**With fewer tiles** (a spell is hidden or not available) spots join, so the grid never has a hole. Each step adds to the ones before it, and a joined spot
keeps the lower number:

| Tiles | Wide joins | Tall joins |
|---|---|---|
| 9 | 9 and 10 | 9 and 10 |
| 8 | 5 and 8 | 5 and 6 |
| 7 | 6 and 9 | 4 and 7 |
| 6 | 4 and 7. All six are 2 × 2 now | 3 and 4 |
| 5 | 1 and 2 | 8 and 9 |
| 4 | 5 and 6 | 1 and 2 |
| 3 | 3 and 4 | 3 and 5 |
| 2 | 1 and 5 | 3 and 8 |
| 1 | Everything | Everything |

The tiles then fill the remaining spots, lowest number first. With no tiles at all the title and Edit stay, so spells can be put back. Echoes is put away and
has no spot yet.

## The tiles

- A tile draws in the style closest to its spot: 1 × 1 and 1 × 2 as the iPhone's small tile, 2 × 1 as wide, 2 × 2 and larger as large. The picture fills
  the whole spot; the kicker, title and line keep their own size and place at the bottom.
- **Years ago today** has the iPhone's nested years here too, instead of the small fan.
- Pointer over a tile, or keyboard focus on it: it grows to 1.025 with a thin warm edge and a deeper shadow. One tile at a time. Under Reduce Motion only
  the edge shows.
- No welcome round here. That belongs to Charms' lamp.

## Editing

- Starts by holding a tile (0.5 s, it lifts at once) or with "Edit" under the grid. The page stays where it is scrolled to. The bar is at the top of the window, with **+**, **Tidy up**
  and **Done**. There is no layout switch. Ends as on iPhone; the fan and the days don't take
  taps meanwhile, and a tap there ends it.
- **Move:** the tile in the hand trades places with the tile under the finger. What you see while dragging is what you get. Every trade
  starts from the order at the moment of lifting, so tiles passed on the way go back to where they were. Over a gap, or outside
  the grid, the last trade stays. Near the top or bottom of the window the page scrolls along. VoiceOver's Move earlier and Move later trade with the tile in the spot before or after.
- **Size:** a tile gets the size of its spot, so moving it to a larger spot makes it larger. There is no resize handle.
- **Hide:** the minus on each spell. The others fill the grid. **+** brings a spell back, to the place it had in the
  iPad's order. That only unhides it: the order an iPhone syncs stays as it is.
- **Tidy up** goes back to the first order. It doesn't bring back hidden spells.
- The order is saved on the iPad, one for both orientations. It isn't synced. An order saved
  with the Today tile in it stays valid: Today is skipped. Hiding works as it does everywhere, and does sync.

## Opening a page

As on Charms: a page opens **out of its tile** through a growing rounded rectangle, and going back closes the hole onto the tile, wherever it is now.
Years ago today is the exception: the photo on its tile flies into the page and back, as on iPhone *(2026-12-29)*.
All photos opens out of its button. The hole has the tile's corners and its size at rest, also when the pointer had grown it, and over All photos it
has the button's shape. If the tile is gone or scrolled out of the window, the page fades out. The times, Reduce Motion, the Settings switch and what drops the picture are in
[Charms on iPad](home-table-ipad.md), "Opening a page". Search opens as usual, and
the Viewer out of the fan.

## Accessibility

- VoiceOver reads the header, its buttons, the fan, the days, then the tiles in the order of their spots and Edit. The fan is one button with Next photo and
  Previous photo. Each spell has Move earlier, Move later and Hide. There are no size actions.
- Larger text must not cut a tile's name in a 1 × 1 spot: it shrinks or wraps, as on iPhone.
- Touch areas are at least 44 × 44 pt.

## Smoothness

- The fan and the tiles on screen rest while the page scrolls, as on iPhone. Tiles below the first screen don't hold up the fan.
- Nothing in the grid is worked out again while a page is open or a tile only shows its own motion. Tile motion follows the same rules as on iPhone
  and rests while Home is covered, edited or the app isn't active.

## Decisions

- 2026-12-27: Bento on iPad matches the iPhone in not having the photo grid at the bottom. All photos is a page of its own.
- 2026-12-27: spots have the sizes. Free sizes could not keep the grid both full and on one screen.
- 2026-12-30: photos first. The one-screen grid showed a single tile until the library was ready, and today's photos were just one tile of eleven. Of three
  ideas (big fan, full-width photo, photo wall) the big fan was picked. The front photo opens the Viewer, as on iPhone.
