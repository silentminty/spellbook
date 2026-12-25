# Performance findings

A performance review of the whole app at commit `0cd3b75`, most important first. The findings describe the app as it was
then. What has been fixed since is marked **Fixed**; the order for the rest is in the [plan](plan.md).

How the numbers were made, and tables for each library size, are in the [README](README.md). All numbers are from an
optimized build in the iOS Simulator, so compare them with each other, not with a phone. A finding marked **not
measured** was only read in the code. "100,000" means a library of 100,000 photos on the mock server.

Paths are relative to `immich-native/`, line numbers are from `0cd3b75`. Sizes: **small** is up to a day, **medium** a
few days, **large** more than that.

| # | Finding | Grows with the library | Size | Risk |
|---|---|---|---|---|
| 1 | [The Viewer compares the whole library on every page](#1-the-viewer-compares-the-whole-library-on-every-page) | Yes | Medium | Medium |
| 2 | [One small `Canvas` makes Home stutter](#2-one-small-canvas-makes-home-stutter) | No | Small | Low |
| 3 | [One Smart search asks the server 19 times](#3-one-smart-search-asks-the-server-19-times) | No | Small to medium | Low to medium |
| 4 | [Quick swipes lose their distance, and the fan blocks scrolling](#4-quick-swipes-lose-their-distance-and-the-fan-blocks-scrolling) | No | Small | Low |
| 5 | [One request per photo for a person's faces](#5-one-request-per-photo-for-a-persons-faces) | Yes | Medium | Medium |
| 6 | [The camera list starts over at every launch until it finishes](#6-the-camera-list-starts-over-at-every-launch-until-it-finishes) | Yes | Small | Low |
| 7 | [Home keeps animating behind other sections](#7-home-keeps-animating-behind-other-sections) | No | Small | Low |
| 8 | [Any change recalculates everything](#8-any-change-recalculates-everything) | Yes | Medium | Medium |
| 9 | [Files are encoded and written on the main thread](#9-files-are-encoded-and-written-on-the-main-thread) | Yes | Small | Low |
| 10 | [A tile searches every Live Photo while it draws](#10-a-tile-searches-every-live-photo-while-it-draws) | Yes | Small | Low |
| 11 | [Months are read from disk twice](#11-months-are-read-from-disk-twice) | Yes | Small | Low |
| 12 | [Restoring from the Trash drops the whole library](#12-restoring-from-the-trash-drops-the-whole-library) | Yes | Small | Medium |
| 13 | [Smaller things](#13-smaller-things) | Some | Small | Low |

If only a few get done: 1 to 4. They are what people notice, and 2 and 4 are small.

---

## 1. The Viewer compares the whole library on every page

**Fixed.** The pager gets a window of about 100 photos on each side that moves along (`Derive/ViewerPages.swift`). Each page sits
at its position times the width, with empty space for the photos outside the window, so nothing moves on screen when the window
does. The whole list stays in the timeline's months, and SwiftUI compares its edition instead of its photos
(`Derive/ViewerPhotos.swift`). Twelve pages from the middle, one every half second, before and after with the same probe:

| Photos in the Viewer | | Frames per second | Longest main-thread block | Opening the Viewer, on the tap |
|---|---|---|---|---|
| 3,000 | before | 42 and 45 | 838 and 104 ms | 0.8 and 0.5 ms |
| | after | 49 | 101 ms | 1.8 ms |
| 30,000 | before | 24 and 28 | 1,095 and 313 ms | 3.8 and 3.4 ms |
| | after | 52 | 114 ms | 0.6 ms |
| 100,000 | before | 0.8 and 0.8 | 1,735 and 2,839 ms | 15.7 and 13.5 ms |
| | after | 47 | 422 ms | 0.3 ms |

Two numbers are two runs; after the change there was one run for each size. "On the tap" is only the time to find the photo and
hand over the list.

SwiftUI leaves the empty space out of its sums when the list gets longer or shorter or the pages get wider, and then shows another
page. So the Viewer places the pager again after each of those (`ViewerModel.placePager`).

**What.** The Viewer gets every photo in the library as one array, and SwiftUI walks through it again and again.

- The pager is a `ForEach` over the whole array (`Features/Viewer/ViewerView.swift:191`), and other views get the array
  too (`:86`, `:342`). When it changes, SwiftUI compares old and new photo by photo, on the main thread. Stack samples
  during a page turn show the main thread in `Array<Asset>.==`, called from `ForEachChild.updateValue`.
- It changes on almost every page: when a photo's details arrive, its file name is written back into the array
  (`Features/Viewer/ViewerModel.swift:46-48`), which also copies the array.
- `index` and `current` search the array from the start each time they are read (`ViewerModel.swift:23-24`).

**Measured.** Twelve pages, started from the middle of the library, one every half second:

| Photos in the Viewer | Frames per second | Longest main-thread block | Searches for the current photo |
|---|---|---|---|
| 3,078 | 34 and 49 | 732 ms | 448, 148 ms in total |
| 30,000 | 17 | 1,413 ms | 472, 1,398 ms |
| 100,000 | 0.8 and 0.8 | 2,731 ms | 424, 4,082 ms |
| 200 from the same 100,000 | 51 | 243 ms | 435, 12 ms |

Two numbers are two runs. The last row is the test of the fix: the same library, with only the 100 photos on each side
of the current one given to the Viewer.

**What people notice.** With a large library, every swipe in the Viewer freezes for one to two seconds.

**Suggestion.** Keep the list as ids or as a reference the views don't compare, and give the pager a window of about 100
photos on each side that moves along. Keep the position as a number that changes with the page, instead of searching for
it. Keep file name and type with the details (`details[id]`), not in the array. `Router.openViewer` can then take an id
and stop building the whole list on the tap (15 to 22 ms at 100,000).

**Size:** medium. **Risk:** medium. Paging, deleting, stacks and the weekend strip all use the array. Moving the window
must not move the page under the finger.

## 2. One small `Canvas` makes Home stutter

**Fixed.** The lines are one small picture now, repeated. In a Debug build with real touches, scrolling past the tile went from
13 to 28 frames per second to 36 to 56, mostly 54 or more (one run each). The plate still turns while Home scrolls; that is part
of finding 7.

**What.** The Live portraits tile draws thin vertical lines over its photo with a `Canvas`
(`Features/Home/Spells/LenticularPlate.swift:150`). The lines never change, but they sit in a view that is updated about
30 times a second as the plate turns (`:56-67`), next to a light band with a blend mode (`:144`). The system then runs
out of drawing surfaces, and the main thread sleeps until one is free. Samples taken while Home scrolls show it in
`RBLayer display` → `RB::SurfacePool::wait_image_queue` → `usleep`. Many of the waits last 103 to 105 ms.

**Measured.** Home in the Bento layout, scrolling at a steady 900 points per second for 8 seconds:

| Variant | Frames per second (each run) | Main thread busy or blocked |
|---|---|---|
| As it is | 15.9, 19.8, 20.1 | 87 to 91% |
| Plate doesn't turn | 24.3, 23.9 | 87% |
| Without the blend mode | 20.5, 14.8, 18.6 | 88 to 92% |
| Background blur, glass, bobbing, sheen and shadows all off | 22.1 | 80% |
| **Without the lines** | **52.4, 50.5, 52.1** | 31 to 34% |
| Without the lines, and all the effects off | 60.1 | 10% |
| Without any tiles | 60.1, 60.0 | 12% |

The app itself used only about 20% of one core meanwhile: it was waiting, not working. The result is the same at 3,000,
30,000 and 100,000 photos. Real touches give the same picture: 28.5 frames per second as it is, 57.2 without the lines,
and 58.9 with the Table layout, which has no such tile.

**What people notice.** Home stutters in the Bento layout when it has the Live portraits tile. Whether a phone waits as
long as the simulator can only be judged on a device. The quickest check there is to hide that tile and scroll again.

**Suggestion.** Draw the lines once into an image for the tile's size and show that, so nothing is redrawn as the plate
turns. Also stop the plate while Home scrolls: `homeScrolling` exists, but only the Daydream tile listens to it
(`Features/Home/Spells/DaydreamCard.swift:13`). After that, the remaining 8 frames per second are in the effects of
finding 7.

**Size:** small. **Risk:** low. The tile should look the same.

## 3. One Smart search asks the server 19 times

**Fixed.** The page's own scroll view scrolls the grid now, so only the tiles on screen are built. The last tile asks for more when
it comes up, and `SearchModel` allows one request at a time: it notes the request before the task starts, and a late answer
changes nothing. One search for "beach" with 100,000 photos, Debug build, one run each, without touching the screen:

| | Before | After |
|---|---|---|
| Smart search requests | 7 | 1 |
| Data for them | 3.7 MB | 0.1 MB |
| Memory with the results open | 508 MB | 344 MB |

The Mac was busy during the run before, and there the six tiles asked only once: 7 requests instead of the 19 below. Scrolled to
the end of the first 100 results, the app sent one more request. Scrolling speed was not measured again.

The header, the best match and the faces are in a plain stack and only the grid is lazy. In a lazy stack they would be built, and
animate in, again after scrolling back up.

**What.** On iPhone the results grid is a `LazyVGrid` in a scroll view that doesn't scroll and is as tall as all results
together (`Features/Search/SearchView.swift:212`, `:225`). So nothing is lazy: every tile is built at once and
"appears". Each of the last six tiles then asks for more (`:218`), and that repeats until there are 1,000 results.

- `loadMore` checks `isSearching`, but that is only set once the task starts
  (`Features/Search/SearchModel.swift:95-97`), so six tiles make six requests.
- Smart search has no pages, so each request asks for a larger number and gets all earlier results again (`:135`).

**Measured.** One search for "beach", without touching the screen:

| | 3,078 photos | 100,000 |
|---|---|---|
| Smart search requests | 19 | 19 |
| Data for them | 15.6 MB | 15.1 MB |
| Requests for the full 1,000 results | 13 | 13 |
| Memory with the results open | 553 MB | 633 and 801 MB |
| Frames per second, scrolling the results | 57 | 32 and 43 |
| Main thread busy meanwhile | 96% | 83 and 90% |

Two numbers are two runs; the slower one had places on most photos.

**What people notice.** Results scroll unevenly, and right after a search the app can stop for up to a second. The
server does the same search 19 times. What that costs a real server was not measured.

**Suggestion.** Put the whole Search page in one `ScrollView` with the grid directly in its lazy stack, as on iPad,
where the grid scrolls by itself. Set `isSearching` before the task starts. Ask for more once, from the last tile. The
first change alone should stop the chain (not tried). iPad was not measured.

**Size:** small to medium. **Risk:** low to medium: the best match and the faces above the grid must scroll along.

## 4. Quick swipes lose their distance, and the fan blocks scrolling

**Fixed.** `HorizontalPan` measures the finger's own way now, from where it went down to where it was lifted, and the fan uses
it too. Synthesized touches in a Debug build, swipes of 130 and 145 points. The numbers after are from one run; a second run
of the fan and the pile before the change differed by one swipe at most:

| Where | | Quick (2,500 points per second) | 800 | 250 | Upward swipes that scrolled |
|---|---|---|---|---|---|
| Fan, iPhone | before | 8 of 8 | 4 of 4 | 4 of 4 | 0 of 4 |
| | after | 8 of 8 | 4 of 4 | 4 of 4 | 4 of 4 |
| Fan, iPad | before | 7 of 8 | 4 of 4 | 4 of 4 | 0 of 4 |
| | after | 8 of 8 | 4 of 4 | 4 of 4 | 4 of 4 |
| Table pile, iPhone | before | 0 of 8 | 4 of 4 | 2 of 4 | 2 of 4 |
| | after | 8 of 8 | 4 of 4 | 4 of 4 | 3 of 4 |
| Years ago today, iPhone | before | 6 of 8 | 4 of 4 | opened the page | not measured |
| | after | 8 of 8 | 4 of 4 | 4 of 4 | 4 of 4 |
| Years ago today, iPad | before | 0 of 8 | 3 of 4 | opened the page | not measured |
| | after | 8 of 8 | 4 of 4 | 4 of 4 | 4 of 4 |

The missing upward swipe on the pile came right after another scroll. With the table at rest first, it was 8 of 8. The slow
swipes failed for a second reason: `translation` leaves out the first 10 points or so, so it could still be zero when the
recognizer asked whether the drag was sideways. It then gave up, and the tile's button opened the page instead.

**What.** Two problems with sideways swipes. Solving the second makes it possible to solve the first.

- The photo fan uses a plain `DragGesture` (`Features/Home/HomeView.swift:356`). It takes any quick swipe that starts on
  it, also an upward one, so Home doesn't scroll.
- `HorizontalPan` (`DesignSystem/HorizontalPan.swift`) leaves upward swipes to the scroll view, but reports too little
  distance for a quick sideways one. `UIPanGestureRecognizer.translation` stops at the last *move* the recognizer
  handled. What the finger does up to the lift is missing. A swipe of 120 points arrived as 32, or as 0, and the photo
  only changes after 60. When the main thread was busy, a whole swipe began and ended in one step and the action was
  never called.

So `HorizontalPan` doesn't lose to another gesture on iPad. It wins, and then reports a number that is too small.

**Measured.** Quick synthesized swipes (120 to 150 points, 2,500 points per second). "Finger travel" is `HorizontalPan`
with the distance taken from where the finger went down to where it was lifted:

| Where | Gesture | Sideways swipes that changed the photo | Upward swipes that scrolled |
|---|---|---|---|
| Fan, iPhone | `DragGesture` (today) | 8 of 8 | 0 of 4 |
| | `HorizontalPan` | 2 of 8 | 4 of 4 |
| | `HorizontalPan`, finger travel | 8 of 8 | 4 of 4 |
| Fan, iPad | `DragGesture` (today) | 8 of 8 | 0 of 3 |
| | `HorizontalPan` | 0 of 8 | 2 of 3 |
| | `HorizontalPan`, finger travel | 8 of 8 | 3 of 3 |
| Table pile, iPhone | `HorizontalPan` (today) | 0 of 8 | 2 of 2 |
| | `HorizontalPan`, finger travel | 8 of 8 | 2 of 2 |
| Years ago today, iPad | `HorizontalPan` (today) | 2 of 8 | 2 of 2 |
| | `HorizontalPan`, finger travel | 8 of 8 | 2 of 2 |

These are flicks at the fast end of what people do; slower swipes lose less. A synthesized swipe also sends fewer moves
than a finger, so expect smaller losses on a device.

**What people notice.** Home doesn't scroll when the swipe starts on the big photo. In the Table's pile and Years ago
today, a quick flick springs back.

**Suggestion.** In `HorizontalPan`, use a small `UIPanGestureRecognizer` subclass that remembers where the touch went
down and measures the distance again in `touchesEnded`. Report that at the end, also when the recognizer ended without
calling its action. Then use `HorizontalPan` for the fan as well. The Table is for iPhone only, so there is no pile to
fix on iPad.

**Size:** small. **Risk:** low, but try it with a real finger on both devices.

## 5. One request per photo for a person's faces

**Fixed.** People asks only for the months on screen and the ones next to them, nearest first, four photos at a time, and stops when
the person moves on (`Derive/FaceWindow.swift`). The answers are in a small file of their own (`Data/FacePositions.swift`), written
off the main thread every 200 answers and whenever the asking stops. With 100,000 photos, a person in half of them, Debug build,
one run each while other programs were compiling:

| | Before | After |
|---|---|---|
| `/faces` requests in the 30 seconds after opening the person | 43,414 | 245 |
| Requests until it stopped by itself | 49,996 | 245 |

Immich 3.4.2 never sends face positions with search results: `people` in an asset answer is built without faces, also with
`withPeople` (`server/src/dtos/asset-response.dto.ts`). So `/faces` for each photo is the only way to get them.

What uses the positions is more than the alignment. A month's portrait and its cover on the year page are the favorite or the
**largest face** of that month, so a whole month is asked for at once. Months nobody came near show their favorite, or else their newest
photo, until then. Nothing on screen changes when a position arrives: the month on screen keeps its photo until the person has moved
on, and the iPad's wall uses new positions the next time it is hung. When a person opens for the first time, the page waits for the
newest month's positions, for a second at most, so that the first portrait is the right one.

**What.** When the server's search results don't include face positions, People asks `/faces` for each photo, six at a
time (`Data/PeopleStore.swift:162`, `:331`). The answers are saved only after the last one (`:179`), so if the app is
closed before that, all of it is asked again.

**Measured.** For a person with 49,995 photos, 46,942 `/faces` requests went out in under a minute, and it was not
finished when the run ended. The mock server doesn't send face positions in searches. Whether a given Immich version
does decides if this happens, so check that first. The page itself appears earlier: the list took 11 seconds (50 pages
of 1,000).

**What people notice.** Hardly anything on screen. The server has a minute or more of work, and the phone uses energy
and, away from Wi-Fi, data.

**Suggestion.** Ask only for the photos about to be shown, plus a few ahead. Save every few hundred answers. If all of
them are wanted for the alignment, spread them out over time.

**Size:** medium. **Risk:** medium: the page lines up faces, so photos without a position need a good fallback.

## 6. The camera list starts over at every launch until it finishes

**Fixed.** The first run saves its progress every five pages and when it is interrupted, in a file next to the list, per account. A
new launch goes on from there for up to seven days, and at the end checks for photos uploaded meanwhile. 100,000 photos, first launch
cut off after 30 seconds, Debug build, one run each while other programs were compiling (more of them in the run after):

| | Before | After |
|---|---|---|
| Camera-list requests in the first launch | 54 | 33 |
| The second launch started at photo | 0 | 30,000 |

The list is loaded only when Daydream or Wide world is on Home or open. The first run waits while the connection is expensive or in
Low Data Mode, and goes on by itself afterwards. While one of the two pages is open it runs on any connection. The daily check for
new photos does too. When the monthly full run is due on such a connection, the short check is made instead and the full run waits.

**What.** Daydream and Wide world need to know which photos came from a camera. `CameraPhotoStore` pages through
`/search/metadata`, 1,000 photos at a time with a pause of 0.4 seconds, and starts right after launch. An unfinished run
is kept in memory only (`Data/CameraPhotoStore.swift:22-31`, `:166`). Once complete, the list is saved, and later checks
only ask for new photos, at most once a day. That part is good.

**Measured.** One page is about 950 KB. In one launch with 100,000 photos, 71 search requests (58 MB) went out in 45
seconds and the list was still not finished: more than twice the data of the timeline itself (24 MB). The next launch
began at the first page again. A whole run is about 100 pages and 95 MB, which is calculated from the page size, not
measured.

**What people notice.** Two spells that are ready late, and data use, also on a cellular connection.

**Suggestion.** Save the progress (ids so far and the cursor) every few pages and continue there. Start only when one of
the two spells is on Home or opened, and wait for Wi-Fi for the first full run (`NWPath.isExpensive`).

**Size:** small. **Risk:** low. The code already handles a cursor the server no longer accepts.

## 7. Home keeps animating behind other sections

**Fixed.** `motionRests` now also says that a page is covered (`SectionRoot`: another section, a pushed page, the Viewer or
search) or that Home scrolls (`HomeScrollActivity`). The background, `bob`, the sheen and the tiles rest on it. Their time stands
still meanwhile (`Derive/RestingMotion.swift`), so they go on from where they were. Between two sweeps the sheen has no timeline
at all. All photos, open and untouched for 6 seconds over Home (Bento) with 3,000 photos, in a Debug build, one run each while
other programs were compiling:

| | Frames per second | App, of one core | Main-thread turns over 50 ms |
|---|---|---|---|
| Before (finding 2 was already fixed) | 58 | 42% | 1, of 137 ms |
| After | 60 | 2% | 0 |

Two things still move for a moment. Spin and By heart play the one arrival after the app is opened to its end when Home starts to
scroll or a page comes over it, because stopping it halfway would show as a jump; none starts meanwhile, and another section ends
it at once. On the Table, the object with the light moves until the light leaves it.

**What.** On iPhone, a visited section stays alive under the others at opacity 0 (`App/RootView.swift:180`). That keeps
scroll positions, but Home's animations don't know that they are covered: the plate of finding 2, the background
(`DesignSystem/AmbientBackground.swift:189`, a blur of 80 points redrawn 20 times a second), the bobbing cards
(`DesignSystem/Motion.swift:69`) and the sheen (`:90`), which runs all the time for a sweep of 1.1 seconds in every 6.
They don't rest while Home scrolls either: `motionRests` is only set while the tiles are edited
(`Features/Home/Spells/SpellBentoDeck.swift:82`).

**Measured.** All photos, open and untouched, with Home (Bento) behind it: 38 to 40 frames per second at every library
size, with about 20 main-thread waits of 100 ms in 6 seconds. Without the lines of finding 2 it is a steady 60. While
All photos scrolls it is 60 either way. Home itself, untouched: the app uses 12 to 15% of one core in the Bento layout
and 1 to 5% in the Table layout.

**What people notice.** Battery use and warmth, and stutter in screens that do nothing themselves.

**Suggestion.** Set one environment value, "this section is covered or scrolling", in `PhoneRootView` and
`HomeScrollActivity`, and have the background, `bob`, `sheen` and the tiles pause on it. `motionRests` is made for this.
Give the sheen a pause between sweeps.

**Size:** small. **Risk:** low.

## 8. Any change recalculates everything

**Fixed**, except that some stores still go through all photos after a heart (below). `LibraryIndex` follows the timeline by itself
now ([architecture finding 5](../architecture/findings.md#5-views-keep-the-library-index-up-to-date)): one rebuild when the first
load is complete, then one when the timeline has been quiet for 2 seconds, at the latest 10 seconds after the first change
(`Derive/RebuildTiming.swift`). `revision` stays the same when the photos are the same. Hearts and removals made in the app start no
rebuild: pages and stores lay them over the photos, and the index takes them in with the next rebuild or when the app goes to the
background.

The library is sorted once, by the clock on the wall (`Derive/LibraryOrder.swift`). Sorting was not the largest cost, though: most
rules asked the calendar for the day of each photo. In a sorted library a day is one stretch, so they ask once per day. With 100,000
photos (the extra ones without places), optimized build, one run each, All photos on screen:

| | | Rebuilds | Background | Main thread |
|---|---|---|---|---|
| One heart | before | 1 | 904 ms | 46 ms |
| | after | 0 | 281 ms | 12 ms |
| One new photo | before | 1 | 770 ms | 27 ms |
| | after | 1 | 589 ms | 12 ms |
| Ten new photos, one second apart | before | 1 | 857 ms | 36 ms |
| | after | 2 | 1,128 ms | 19 ms |

"Main thread" is only the calculation there, not drawing. The ten photos took a little over ten seconds to arrive, so the limit of
10 seconds made a second rebuild; before, a batch without a pause was never taken in until it ended. A last small change came after
the measurement: Wide world is no longer sorted again with every change while a rebuild waits (12 times in the last row).

- **After a heart, Home's tiles wait.** The photo on the Years ago today tile, the last trip's cover and the Palette tile can depend
  on hearts. They follow with the next rebuild or when the app goes to the background, not after 2 seconds as before. By heart,
  today's portrait and the open pages follow at once.
- **Left as it is:** after a heart or a removal, Spin, Daydream and Atlas still go through all their photos once, without sorting.
  Changing only the day or the place of that photo needs a larger rewrite, most of all in Atlas, whose groups are built from each
  other.
- **Not measured:** a library with places, where trips and Atlas cost more.

**What.** One new photo, one favorite or one deleted photo makes `LibraryIndex`, the Home tiles and five spell stores
sort or group the whole library again (`App/Session.swift:149-197`, `Features/Home/Spells/SpellDeckHost.swift:96-99`). A
favorite does it twice: once for the change in the app, and again when the timeline has it.

**Measured.** Calculation time after one change. Several of these run at the same time:

| Photos | New photo, background | New photo, main thread | Favorite, background | Favorite, main thread |
|---|---|---|---|---|
| 3,078 | 80 ms | 4 ms | 88 ms | 3 ms |
| 30,000 | 293 ms | 8 ms | 371 ms | 11 ms |
| 100,000 | 873 ms | 23 ms | 1,063 ms | 35 ms |

The largest parts at 100,000 are preparing trips (267 ms), the Home tiles (194 ms) and Spin (150 ms). The padded photos
have no places, which hides cost. With places on 80% of them, preparing trips takes 969 ms instead of about 270, and
building the Atlas 471 ms instead of 16. All of that is in the background. A check that finds nothing new costs one
small request (16 KB or less) and recalculates nothing.

**What people notice.** Little: it is off the main thread, and the 23 to 35 ms on it are one or two lost frames. It
costs energy, more so on a phone.

**How often should the index be rebuilt?** This answers the question in [architecture finding
5](../architecture/findings.md#5-views-keep-the-library-index-up-to-date). If the index follows the timeline by itself:

- During the first load, rebuild once, when all months are there. Today's code does that. Don't rebuild per month: 264
  rebuilds of a growing library would add up to about two minutes of calculation (calculated from the table, not
  measured).
- After that, wait until the timeline has been quiet for 2 seconds, and no longer than 10 seconds in total. One rebuild
  then covers a batch of uploads.
- Favorites and deleted photos are already laid over the results, so they can wait for the next rebuild, or until the
  app goes to the background.
- Don't raise `library.revision` when the photos are the same as before (`Data/LibraryIndex.swift:94` always does).

**Suggestion.** Besides that: sort the library once in `LibraryIndex` and hand the result to the stores, which now each
sort it. Pass removed photos and favorites as small overlays that don't start a new sort.

**Size:** medium. **Risk:** medium. The stores rely on being told, so change them one at a time.

## 9. Files are encoded and written on the main thread

**Fixed.** `Data/SavedFiles.swift` owns a folder: it encodes and writes in the background, in the order things were handed over. A
read waits for the last write of its file, and a clear can't be overtaken by an earlier write. Months, the month list, the list of
people and each person's photos go through it. A person's photos are also fetched, mapped and read back off the main thread. When the
app goes to the background it stays awake until everything handed over is on disk. With 100,000 photos, optimized build, one run
each:

| | Before | After |
|---|---|---|
| Main thread, for writing 264 months on a first launch | 561 ms | 1.3 ms |
| A person with 49,995 photos opens for the first time: mapping and writing, on the main thread | 407 ms | 0 |
| Longest main-thread block then | 422 ms | 159 ms |
| The same person again: reading the saved list, on the main thread | 290 ms | 0 |
| Longest main-thread block of that launch | 583 ms | 127 ms |

**What.** Reading months is done in the background, writing them isn't: JSON encoding and the file write run on the main
actor for each month that comes from the server (`Data/TimelineStore.swift:342`), and for each edit (`:440`, `:454`,
`:471`). A person's photo list is also mapped, encoded, written and read there (`Data/PeopleStore.swift:232`, `:252`,
`:275`).

**Measured.** On a first launch: 84 months in 69 ms (3,078 photos), 264 in 258 ms (30,000), 264 in 538 to 634 ms
(100,000), at most 7 ms at a time. For a person with 49,995 photos: one block of 453 ms, of which 392 ms was the write
(a 25 MB file).

**What people notice.** Lost frames during the first load, and a short freeze when a person with very many photos opens.
Reading such a list back is likely slower than writing it (not measured).

**Suggestion.** Move both into `@concurrent` functions, like `readCached` (`TimelineStore.swift:377`). Writes for the
same month must stay in order: a small actor that owns the folder does that.

**Size:** small. **Risk:** low.

## 10. A tile searches every Live Photo while it draws

**Fixed.** Today's portrait is picked once in `SpellDeckData`, off the main thread, for the tile and the Table. It is picked again
when the library or the day changes, and after a heart in the app. During 8 seconds of scrolling Home (Bento, 3,000 photos, one
run each) the portrait was searched 7 times on the main thread before, and never after. The scrolling was slower than in the
measurement below.

**What.** The Live portraits tile picks today's portrait in its `body`
(`Features/Home/Spells/LivePortraitsCard.swift:24`, `:145`). That copies, filters and sorts every Live Photo each time
the tile is updated.

**Measured.** 63 times in 8 seconds of quick scrolling, on the main thread:

| Photos | One search | In 8 seconds |
|---|---|---|
| 3,078 | 0.4 ms | 26 ms |
| 30,000 | 3.5 ms | 223 ms |
| 100,000 | 9.8 ms, at most 17.5 | 618 ms |

**What people notice.** With a large library, a lost frame now and then while Home scrolls.

**Suggestion.** Pick the portrait where the other tiles get their data, in `SpellDeckData`. The Table already remembers
it (`Features/Home/Table/TableHomeView.swift:65`).

**Size:** small. **Risk:** low.

## 11. Months are read from disk twice

**Fixed.** The store remembers which months it has started to read, so whoever comes second waits for the first
(`TimelineStore.readSaved`). A month is read again only when the server says that its count is another one. Up to four months are
read at a time. With 100,000 photos in 264 months, optimized build:

| Second launch | Before | After |
|---|---|---|
| Months read, three launches | 373, 434 and 456 | 264 each time |
| Requests for a month | 7 to 11 | 1, the newest |
| First photos, after the first screen starts | 0.03 to 0.15 s | 0.08 to 0.12 s |

The extra requests were a second effect of the same cause: a month that arrived from disk just before its own load began was fetched
from the server although nothing was missing.

**What.** At launch, `warmFromDisk` reads saved months in groups of 12 (`Data/TimelineStore.swift:356`), while `loadAll`
reads the same months one by one, four at a time (`:402`). Neither knows what the other has started.

**Measured.** 432 reads for 264 months at 100,000 photos (411 and 432 in two runs), and 318 at 30,000. All reads
together took 1,012 ms at 100,000, spread over several background threads, so over a third of that is wasted.

**What people notice.** The library is complete a little later than it could be: 1.65 seconds after a launch with
100,000 photos.

**Suggestion.** Let `loadAssets` wait for a month that is already being read, or let `loadAll` wait for `warmTask`.

**Size:** small. **Risk:** low.

## 12. Restoring from the Trash drops the whole library

**Fixed.** `TimelineStore.reload` marks the months of the restored photos and fetches only those, also when their count is the same.
Everything stays on screen and on disk until the new photos arrive. The marks are saved, so a month that couldn't be fetched
(offline, or the app was closed) is fetched at the next launch. "Restore all" does the same for each month in the Trash. If the app
doesn't know the months, it fetches all of them, also without dropping any. With 100,000 photos, optimized build, one run each:

| | Before | After |
|---|---|---|
| Fewest photos in the library while one is restored | 0 | all of them |
| Months fetched after restoring one photo | 264 | 1 |
| Months fetched after "Restore all", three photos in three months | 264 | 3 |

**What.** After restoring photos, `timeline.invalidate()` clears every month from memory and disk and loads the library
again (`Data/AssetActions.swift:141`, `:156`; `Data/TimelineStore.swift:478`). **Not measured** as such. It is the same
work as a first launch: 264 requests and 24 MB at 100,000 photos.

**What people notice.** Home and All photos are empty for a moment after one photo is restored, longer on a slow
connection. Offline, the saved library is gone.

**Suggestion.** Call `refresh(reloadNewest:)` instead: a restored photo changes its month's count, so that month is
fetched again. Keep the full reload for "Restore all", or mark all months as out of date without dropping them.

**Size:** small. **Risk:** medium. If one photo is restored and another deleted in the same month, the count doesn't
change. Mark the months of the restored photos to be sure.

## 13. Smaller things

**Fixed**: the second and third point. **Left as they are**: the first and the last.

- Grid: a change of one month costs about 1.3 ms with 100,000 photos, and that includes redrawing its photos on screen. The photos of
  a month are only looked at again when that month changed; what runs for every month is a comparison of numbers. There is nothing to
  gain. Since finding 11 was fixed, the grid also hears of loaded months in fewer, larger steps (29 updates in the same run, before 74).
- `trimDisk` runs outside the actor, so images don't wait for it.
- Each month comes with a table of where its photos are, made in the background. Looking for a photo that isn't there took 11 to
  18 ms and takes less than 1 ms; finding 200 photos took 355 to 476 ms and takes 4 to 6 ms. A month that was edited since it
  loaded is searched photo by photo, so the answer is always right.

- **The All photos grid checks every month on each change** (`Features/AllPhotos/LibraryGridController.swift`,
  `applySnapshot`). Opening the grid takes 2 ms at 3,078 photos, 17 at 30,000 and 52 at 100,000, on the main thread. It
  also runs for each month that arrives while the grid is open during a first load; that was not measured.
- **`trimDisk` runs inside the image pipeline's actor** (`Media/ImagePipeline.swift:261`), so images wait while it lists
  the folder. It took 0 to 6 ms here with a small cache. With 2 GB of thumbnails there are far more files (not
  measured). Make it a separate background function.
- **Finding one photo searches month by month** (`Data/TimelineStore.swift:418-425`). A dictionary from photo to month
  would make it instant. Not measured on its own.
- **All JSON is decoded inside the `ImmichClient` actor** (`API/ImmichClient.swift:138`), so only one response at a
  time. All months together take 392 ms at 100,000 photos, so this matters little today.

---

## What is good and should stay

- **Launch.** First photos after about a second, with or without saved data, at every library size. A library of 100,000
  is complete in about 3 seconds from a server on the same machine.
- **The All photos grid.** 60 frames per second at every size, also at 6,000 points per second. Its memory stops growing
  at about 615 MB in a long scroll through 100,000 photos.
- **Heavy work is off the main thread.** Sorting, grouping, trips and the Atlas all run in the background.
- **One rebuild for the whole first load**, not one per month.
- **Checking for new photos is cheap**: one request of at most 16 KB a minute while Home is open.
- **Saved months are used whenever the count still matches.** A second launch fetches the list and the newest month.
- **The pages of the spells rest.** Every page measured stays at 60 frames per second untouched, mostly at 1 to 4% of
  one core.
- **The Table layout.** 1 to 5% of one core at rest, and about 57 frames per second at a steady scroll.
- **`ImagePipeline`.** Newest request first, shared downloads, canceled when nobody waits, and decoded off the main
  thread.
