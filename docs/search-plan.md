# Plan: Search

Builds [search.md](search.md). One task at a time, each with its own commit and unit tests. The spec decides; where it says
nothing, follow the closest existing page. iPad's Search (regular width, and `embedded`) must look and work as before.

| Task | What | What must be true afterwards |
|---|---|---|
| 1. The words **(done)** | "Every summer", "two years ago", "last winter" in `QueryParser`; `or` in `SearchFilterDTO`; the mock server's `or` | Typing works as today, and the new time words make the right filter. Tests for each |
| 2. The start **(done)** | `Derive/SearchBubbles.swift` (which bubbles, and where they go) and the start page | Tapping bubbles changes the text and searches. The keyboard waits for a tap |
| 3. The sheet **(done)** | Photos rise, pull up, chips, back down | It follows the finger and scrolls smoothly. Opening a photo and coming back keeps the place |
| 4. What goes with it **(done)** | Bubbles that follow the selection, kept searches | Bubbles offer only what has photos. One request at most for a selected person |
| 5. A person, a place **(done)** | The year strip, the map card, Best / Newest | No extra request. Not shown when there is too little |
| 6. More like this **(done)** | `queryAssetId`, the page, both ways in; the mock server's `queryAssetId` | One request per middle photo. Back works step by step |
| 7. The way you talk **(done)** | The on-device model behind a small protocol, colored words | Search never waits for it, and works the same without it |

## Notes for each task

**1.** A season, month or Christmas without a year becomes a chip that covers every year from the library's first to this
one, as `filter.or` with one `takenAt` for each year. In Immich 3.4.2 `or` is combined with the rest of the filter by "and"
(`searchAssetBuilder`), and each branch needs at least one condition. Give `QueryParser` the first year; without a library use 20 years.
Winter runs from December into February. Tests fix `now`.

**2.** `SearchModel.text` stays the only record of what is selected. A bubble has its words, its kind and its photo or
person. Placement is a pure function of the width, the height and the sizes: no overlap, everything inside, the same for the
same input. Test it at 375, 393, 402, 430 and 440 pt. Split `SearchView.swift`: the iPhone start page is a file of its own.

**3.** Do the riskiest part first: one scroll view that hands the drag to the sheet at its top. Look at how `LibraryGridController`
and the Trips page do it before choosing. Keep what Search does today: thumbnails load before their row comes up, motion rests
while scrolling, `Router.searchPage` restores the page after a spell, the edge swipe closes Search only from its own page.

**4.** Work the counts out off the main actor from plain values, and drop an answer that is late. Lay
`AssetActions.removedIDs` over the library. Kept searches are a small store in `Data` with its key named next to it.

**5.** The map card is drawn, not a live map: look at the Trips and Atlas tiles for what can be used. Where the photos of a person
come from: the list task 4 has already loaded.

**6.** The page is a `Route`, so it works in the search stack and in each section's. The photo page's menu uses the same way back as the
spells do (`PhotoReturn`).

**7.** The model is behind a protocol, so tests answer in its place. Check `SystemLanguageModel.default.availability` each
time. Make a new session for each query. Never log the query.

## For every task

- Read `docs/coding-practices/README.md` first. New code follows it.
- Never test with a real server; use `Tools/MockServer` when you need one. Add a `-debug…` launch argument when a state is hard to
  reach, and list it in the mock server's README.
- Run `xcrun swift-format format -i -p -r immich-native immich-nativeTests` before the commit.
- `SavedTripRulesTests/largeLibrary` measures time and can fail when all tests run at once. Run it alone before you call it a failure.
- Mark the task **(done)** in the table, in the same commit.
