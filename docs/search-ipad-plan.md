# Plan: Search on iPad

Builds [search-ipad.md](search-ipad.md), which is the source of truth; [search.md](search.md) for all it doesn't mention. **One task per session**, in order. Each
ends with swift-format, a commit on `ipad` and a report that says what wasn't tried.

The iPhone must look and behave exactly as it does now. No new kind of server call, so no new permission.

**Tests:** write them with each task, next to the ones that are there, but **run none until all three tasks are built**. The full unit tests then run once.

## Where things are

- **The page:** `Features/Search/SearchView.swift` (`isPad`, `hasStartPage`: regular width still has the first version's page). `SearchSheetPage.swift` is the
  iPhone's page, `SearchSheetParts.swift` its snapping, glass and first photos, `Derive/SearchSheet.swift` its heights.
- **Bubbles:** `Derive/SearchBubbles.swift` (which ones), `SearchBubbleLayout.swift` (where), `SearchBubbleBoard.swift` (fixed spots), `SearchFollowUps.swift` (what goes
  with a selection), `Features/Search/SearchStartView.swift` (the view), `Data/SearchLooksStore.swift` (the day's looks).
- **Above the photos:** `SearchShapeViews.swift`. **Photos:** `SearchResults.swift`. **More like this:** `SimilarPhotosView.swift`, `Derive/SimilarLayout.swift`.
- **Kept while a page is over Search:** `SearchPage` in `App/Router.swift`.

## Task 1: More bubbles, and the sheet at iPad size

After this task every iPad window has the new Search, landscape with the sheet too.

- **Which bubbles:** `SearchBubbles.make` takes how many are wanted. With the iPhone's amount its answer doesn't change. With the iPad's, the first 11 are the
  same and the others follow, in the spec's order. `SearchFollowUps` and `SearchBubbleBoard` get their amounts the same way; the board must not use the fixed `limit`.
- **Looks:** `SearchLooksStore` takes looks and searches per day when it is made: 4 and 12 on an iPad, 2 and 8 on an iPhone. A day that already has its two looks
  from before the update is fine as it is.
- **Where they go:** `SearchBubbleLayout` can grow the sizes to fill the space. The bubbles in a row must follow from the grown sizes, not from `width / 130`.
  Without growing its answer doesn't change.
- **The page:** regular width uses the bubbles and the sheet. Close at the left, the field's width, kept searches, columns, the large first photo with its
  neighbors, strip and map heights as in the spec. `keepPlace` counts 3 columns today.
- `listens` is on in every window now; if nothing turns it off any more, it can go. The edge swipe closes Search on iPad too.
- **Remove** what only the old iPad page used from `SearchView` and `SearchBar`.
- **Tests:** the first 11 are the iPhone's; 18 in a rich library, no doubles, fewer in a small one; growing never overlaps or leaves the space, from 744 × 1133 to 1376 × 1032;
  the iPhone's layout and bubbles are unchanged; columns and the number of tiles beside the large one for a width; the looks per day.

## Task 2: Photos beside the bubbles

- **A pure rule** in `Derive` says which layout a window has and gives the frames of the bubbles, field and panel. Test it from 1000 × 700 to 1376 × 1032, and
  for 1032 × 1376 and 744 × 1133 (sheet): nothing overlaps or leaves the margins.
- **The panel** is a view of its own. It shares `SearchShapeHeader`, the first photos, the grid, faces, errors and "No matches" with the sheet: take the common part out of
  `SearchSheetPage` instead of copying it. The sheet's folding and snapping stay with the sheet.
- **The bubbles** are one view that moves from the whole page to the left column, so each travels to its new spot. The board makes its spots for the column.
- **The model's answer:** touching the panel must count as touching the photos (`model.touched()`), as in the sheet. So must new results being read from their top, photos that load
  later in Newest, and the announcement for VoiceOver.
- **Chips** only for selections without a bubble on the page: a pure rule, tested.
- **Turning and resizing** between the two layouts, also with a page or the Viewer over Search: search, selection and about the same photo stay. `SearchPage` keeps what is needed.
- The Viewer's zoom opens from and returns to the photo in the panel.

## Task 3: More like this, pointer and keys

- `SimilarLayout` gets a wide arrangement and 18 places further out for iPad. Tests: nothing overlaps or leaves the space, with 1 to 24 photos, in both
  orientations and in a small window; the iPhone's places are unchanged.
- "All" uses the columns rule of Task 1.
- Hover on bubbles and photos. ⌘F in Search focuses the field: `RootView` has a ⌘F that opens Search, and only one may answer.
- **Docs:** `search.md` (its line about iPad), 5.3 in `v1-spec.md`, and the status below.

## Status

- Task 1: built.
- Task 2: built.
- Task 3: built.
- Full unit tests: run once after Task 3; the suites that failed were fixed or run again, and pass.
