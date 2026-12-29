# Home on iPad: Bento

Bento is the second layout on iPad, picked in Edit. Like [Charms](home-table-ipad.md) it fits the window and doesn't scroll: today's photos
and every spell are tiles in one grid without holes. All photos opens from the header, on its own page.

This page says what is different on iPad. The tiles themselves are [the iPhone's](home-bento-arrange.md): their pictures, words and motion.

Mockups: the iPad canvas ([all canvases](../mockups/README.md)), page Home, row "New Home, no sidebar", `PadBento` and `PadBentoPort`.
Where a mockup and this page differ, this page is right.

## What goes away

- The photo grid under the spells, with its Select button and zoom levels. The All photos page has all of that.
- The large fan and the list of recent days above the spells. Today is a tile now; earlier days are in All photos.
- The four-column deck and its three tile sizes, on iPad only. The iPhone's order and sizes, and what it syncs, don't change.

A narrow iPad window (compact width) still shows the iPhone's Bento. An iPhone wide enough for regular width keeps the page it has now.

## The page

- **Header:** the day line and the large thin title at the top left, on one line, as on Charms. At the top right: a quiet "Edit", an **All photos**
  glass pill, the round Search button and the account button, all 52 pt high. Search is here instead of at the bottom right, where it would
  cover a tile. ⌘F still works.
- **Grid:** 28 pt from the window's safe sides and bottom, 14 pt between tiles, starting 130 pt below the top of the mockup's window (just
  under the header, whatever its height). 6 columns × 4 rows in a window at least as wide as it is high, 4 × 6 in a taller one. The cells
  share the space evenly.
- If a cell would be lower than 110 pt, it stays 110 pt and the page scrolls. That happens only in a very short window.
- Tiles have a corner radius of 26 pt. The background is the app's ambient one.

## The spots

The spots have the sizes, and tiles fill them in order. Column, row, columns wide, rows high:

| # | At first | Wide, 6 × 4 | Tall, 4 × 6 |
|---|---|---|---|
| 1 | Years ago today | 0, 0, 2, 2 | 0, 0, 2, 2 |
| 2 | Today | 2, 0, 2, 2 | 2, 0, 2, 2 |
| 3 | Atlas | 4, 0, 2, 2 | 0, 2, 2, 2 |
| 4 | People over time | 0, 2, 2, 1 | 0, 4, 2, 1 |
| 5 | Daydream | 2, 2, 1, 2 | 2, 2, 1, 2 |
| 6 | Live portraits | 3, 2, 1, 1 | 3, 2, 1, 1 |
| 7 | Trips | 4, 2, 2, 1 | 2, 4, 2, 1 |
| 8 | By heart | 0, 3, 1, 1 | 0, 5, 1, 1 |
| 9 | Palette | 1, 3, 1, 1 | 1, 5, 1, 1 |
| 10 | Spin | 3, 3, 1, 1 | 3, 3, 1, 1 |
| 11 | Wide world | 4, 3, 2, 1 | 2, 5, 2, 1 |

**With fewer tiles** (a spell is hidden or not available) spots join, so the grid is always full. Each step adds to the ones before it, and a joined
spot keeps the lower number:

| Tiles | Joins |
|---|---|
| 10 | 8 and 9 |
| 9 | 6 and 10 |
| 8 | 4 and 8 |
| 7 | 7 and 11 |
| 6 | 5 and 6. All six are 2 × 2 now |
| 5 | 1 and 2 |
| 4 | Wide: 5 and 7. Tall: 3 and 5 |
| 3 | Wide: 4 and 5. Tall: 4 and 7 |
| 2 | 1 and 3 |
| 1 | Everything |

The tiles then fill the remaining spots, lowest number first. Echoes is put away and has no spot yet.

## The tiles

- A tile draws in the style closest to its spot: 1 × 1 and 1 × 2 as the iPhone's small tile, 2 × 1 as wide, 2 × 2 and larger as large. The picture fills
  the whole spot; the kicker, title and line keep their own size and place at the bottom.
- **Years ago today** has the iPhone's nested years here too, instead of the small fan.
- **Today** is a fan of up to four of the day's prints, with "4 photos" as its line and the day as its name ("Today", or the newest day's).
  A sideways swipe turns to the next or previous print. A tap opens the Viewer on the front one. It can be moved, not hidden.
- Pointer over a tile, or keyboard focus on it: it grows to 1.025 with a thin warm edge and a deeper shadow. One tile at a time. Under Reduce Motion only
  the edge shows.
- No welcome round here. That belongs to Charms' lamp.

## Editing

- Starts by holding a tile (0.5 s, it lifts at once) or with "Edit". The bar is at the top, over the header, with **+**, **Bento · Charms**, **Tidy up**
  and **Done**. Ends as on iPhone.
- **Move:** the tile in the hand trades places with the tile under the finger. What you see while dragging is what you get. Every trade
  starts from the order at the moment of lifting, so tiles passed on the way go back to where they were. Over a gap, or outside
  the grid, the last trade stays. VoiceOver's Move earlier and Move later trade with the tile in the spot before or after.
- **Size:** a tile gets the size of its spot, so moving it to a larger spot makes it larger. There is no resize handle.
- **Hide:** the minus on each spell. The others fill the grid. **+** brings a spell back, to the place it had in the
  iPad's order. That only unhides it: the order an iPhone syncs stays as it is.
- **Tidy up** goes back to the first order. It doesn't bring back hidden spells.
- The order is saved on the iPad, one for both orientations. It isn't synced. Hiding works as it does everywhere, and does sync.

## Opening a page

As on Charms: a page opens **out of its tile** through a growing rounded rectangle, and going back closes the hole onto the tile, wherever it is now.
Years ago today is the exception: the photo on its tile flies into the page and back, as on iPhone *(2026-12-29)*.
All photos opens out of its button. The hole has the tile's corners and its size at rest, also when the pointer had grown it, and over All photos it
has the button's shape. If the tile is gone, hidden meanwhile for one, the page fades out. The times, Reduce Motion, the Settings switch and what drops the picture are in
[Charms on iPad](home-table-ipad.md), "Opening a page". The Viewer and Search open as usual.

## Accessibility

- VoiceOver reads the header, its buttons, then the tiles in the order of their spots. Each spell has Move earlier, Move later and Hide; Today has only the
  moves. There are no size actions.
- Larger text must not cut a tile's name in a 1 × 1 spot: it shrinks or wraps, as on iPhone.
- Touch areas are at least 44 × 44 pt.

## Smoothness

- Nothing in the grid is worked out again while a page is open or a tile only shows its own motion. Tile motion follows the same rules as on iPhone
  and rests while Home is covered, edited or the app isn't active.

## Decisions

- 2026-12-27: Bento on iPad matches the iPhone in not having the photo grid at the bottom. All photos is a page of its own.
- 2026-12-27: spots have the sizes. Free sizes could not keep the grid both full and on one screen.
