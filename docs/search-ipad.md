# Search on iPad

Defined 2026-12-31. What isn't listed here is as on iPhone: [Search](search.md). It replaces the page iPad has had since the first version.

Mockups: [iPad canvas](mockups/README.md), page Search, bottom row. Picked: **A**, the photos beside the bubbles.

## Which layout

| Window | Search |
| --- | --- |
| Compact width | The iPhone's page, unchanged |
| At least 1000 pt wide, and wider than tall | **Beside:** bubbles at the left, photos at the right |
| Any other regular width (portrait, for one) | **Sheet:** the iPhone's sheet, at iPad size |

Turning the iPad or resizing the window keeps the search, its photos and what is selected. If the photos were scrolled, they
come back at about the same photo, in the sheet at full height.

## Start

- **Close** is at the top left, before the title, in both layouts and in every state, so it never moves when photos open. Escape closes too, and so
  does a swipe from the left edge.
- **More bubbles: up to 18** (iPhone: 11). The first 11 are the ones an iPhone would have. After them, as far as the library has them: two more looks, three more
  people, two more cities, and the other kind of surprise (a place on a person's day, a person on a place's day). What is missing is made up for
  with more people, then more cities.
- **Four looks a day** instead of two, so up to 12 small searches a day instead of 8. This goes by the device, not by the window.
- **Larger bubbles:** the iPhone's sizes grow together until they fill the space, to at most 1.7 times and at most 230 pt across. Nothing overlaps, all
  are inside, and the last row isn't one lone bubble if it can be helped. When space is short they shrink back to the iPhone's sizes before
  any is left out.
- Kept searches are in the middle under the bubbles when they fit, else they scroll. Their cards are 156 × 92 pt.
- The field is at the bottom in the middle, at most 560 pt wide.

## Beside (landscape)

- **The first tap** moves the bubbles into the left 42% of the page, at least 400 pt, and a glass panel comes in from the right. Both move together, in about
  0.45 s. The field moves to the bottom of the left column and gets its width. Under Reduce Motion both fade.
- With nothing selected and no text the panel leaves the same way, and the bubbles fill the page again.
- **The bubbles stay usable.** They change to what goes with the selection, as on iPhone, each in its fixed spot. As many as fit: at least 13 at
  1180 × 820, and more on a larger iPad.
- **More to go on with:** up to 6 people, 5 cities and 5 years (iPhone: fewer). Also in the sheet.
- **The panel** stands 16 pt from the top, right and bottom, with 36 pt corners. Its title and Keep stay at its top; below them it scrolls: the sentence, the year strip or the map card
  with their buttons, Best / Newest, then the photos. All of it is there at once: nothing has to be pulled up.
- **Chips:** a selected bubble shows by itself what is selected. Only what is searched for without a bubble on the page (typed words, a month) has a chip,
  above the field, with its ×.
- Recent searches stand above the field in the left column, as on iPhone when the field has the focus and is empty.
- **The keyboard** lifts the field and its chips. The bubbles and the panel stay; the panel gets room at its end so that the last photos can be reached.

## Sheet (portrait)

- As on iPhone: it covers the lower 40%, can be pulled up to the full page, and brings the bubbles back when pulled down.
- At full height the chips and Keep stand in the middle above the field.

## Photos, in both

- As many columns as fit with tiles of 150 pt or more, and at least 3: 4 in the panel on an 11-inch iPad, 5 in portrait.
- The first photo is large, two by two. The tiles beside it fill both rows.
- The year strip and the map card are 226 pt high in the panel and 300 pt in the sheet.

## More like this

- The photos around the middle use the whole window. Landscape spreads them to the sides, portrait is the iPhone's arrangement, larger. The middle photo is
  about 220 pt, the six closest about 130 pt.
- **18 further out** instead of 12.
- "All" has the same columns as the results.

## Pointer and keyboard

- Bubbles and photos lift a little under the pointer.
- ⌘F puts the cursor in the field, Return searches.

## Unchanged

The iPhone, in every orientation. What is asked of the server, apart from the two more looks. VoiceOver, larger text and Reduce Motion work as described for iPhone;
in Beside there is no "Show all photos" action, because nothing is hidden.
