# SpellBook performance review

How fast the app is with small and very large libraries, what makes it slow, and what to do about it. For anyone who
wants to understand or improve it. The code is described as it is at commit `bcef2a0`; nothing was changed for this
review.

SpellBook is an unofficial Immich client and is not affiliated with Immich or FUTO.

- **[Findings](findings.md)**: what to improve, most important first, and what to keep.
- [Self-hosted server impact](server-impact.md) covers request counts, recurring work and ways to reduce load.
- [Architecture](../architecture/README.md): how the app is built. Read that first if you are new here.

## In one minute

- **Loading is good.** First photos after about a second. A library of 100,000 photos is complete in about 3 seconds on
  a local connection, and heavy work runs in the background.
- **The All photos grid is good**: 60 frames per second with 100,000 photos.
- **The Viewer doesn't cope with a large library.** With 100,000 photos every page turn blocks the app for one to two
  seconds, because the whole library is compared. With only the nearest 200 photos it runs at 51 frames per second.
- **Home stutters in the Bento layout, whatever the library's size.** Most of it comes from one thing: the thin lines on
  the Live portraits tile. Without them scrolling goes from about 20 to about 52 frames per second.
- **One Smart search on iPhone sends 19 requests** and builds all 1,000 results at once.
- **Quick swipes get lost** on the photo fan, the Table's pile and Years ago today. The cause is known and a fix was
  tried.
- **Some requests are wasteful**: one per photo for a person's faces, and a list of camera photos that starts over at
  every launch until it once gets to the end.

## Numbers by library size

All from an optimized build in the iOS Simulator. Compare them with each other; **they are not what a phone does**.

### From launch to a complete library

Seconds since the app's process started. Median of three launches (two for the first launch at 30,000), server on the
same machine. The app itself needs about 0.8 seconds before its first screen.

| | 3,078 photos | 30,000 | 100,000 |
|---|---|---|---|
| **First launch, nothing saved** | | | |
| First photos on Home | 0.95 | 0.91 | 1.02 |
| Library complete | 1.49 | 2.12 | 2.91 |
| Home tiles filled | 1.52 | 2.25 | 3.39 |
| Months fetched | 84 | 264 | 264 |
| Data for the months | 0.9 MB | 7.3 MB | 23.9 MB |
| Memory a few seconds later | 158 MB | 214 MB | 293 MB |
| **Later launch, months saved** | | | |
| First photos on Home | 0.85 | 0.86 | 0.88 |
| Library complete | 1.03 | 1.25 | 1.65 |
| Home tiles filled | 1.06 | 1.41 | 2.21 |
| Memory a few seconds later | 169 MB | 204 MB | 274 MB |

With 50 ms added to every answer, as over the internet, a first launch with 100,000 photos was complete after 6.2
seconds (6.14, 6.17 and 7.94), because four months are fetched at a time. First photos came after 1.2 seconds.

The first launch after starting the simulator took up to 5 seconds longer and is included as one of the three. The
longest main-thread block during a launch was 190 to 455 ms in a typical run, at every size: that is the first screen
being built.

### Scrolling and moving around

Frames per second (60 is the most the simulator shows). Steady scrolling at 900 points per second for 8 seconds, one run
for each size unless [findings](findings.md) lists more.

| | 3,078 photos | 30,000 | 100,000 |
|---|---|---|---|
| Home, Bento layout | 19 | 19 | 20 |
| Home, Table layout | 58 | 57 | 57 |
| All photos | 60 | 60 | 60 |
| All photos at 6,000 points per second | 60 | 59 | 60 |
| All photos, open and untouched, Home behind it | 39 | 39 | 38 |
| Viewer, turning pages | 34 and 49 | 17 | 0.8 and 0.8 |

The pages of the spells, one run each with 100,000 photos, most of them with places (Search twice):

| Page | Untouched | Scrolling |
|---|---|---|
| Trips | 60 | 60 |
| Years ago today | 60 | 59 |
| All favorites | 60 | 60 |
| Wide world | 60 | 60 |
| Search results ([finding 3](findings.md#3-one-smart-search-asks-the-server-19-times)) | 41 and 60 | 32 and 43 |
| Daydream, People, Palette, Live portraits, By heart, Spin, Atlas | 60 | not measured: these are turned or dragged, not scrolled |

At rest they use 1 to 4% of one core, Wide world 14%.

### After a change

One new photo on the server. Calculation time, and what of it is on the main thread:

| | 3,078 photos | 30,000 | 100,000 |
|---|---|---|---|
| In the background | 80 ms | 293 ms | 873 ms |
| On the main thread | 4 ms | 8 ms | 23 ms |

A check that finds nothing new is one request and no calculation.

### Memory and disk at 100,000 photos

| | |
|---|---|
| Saved months | 22 MB, 264 files |
| Memory after half a minute of quick scrolling in All photos | 615 MB, no longer growing |
| Memory after opening the Viewer and turning 12 pages | about 500 MB |

The image cache may use 300 MB of memory and 2 GB on disk.

## When the app asks the server again

| What | When | Cost |
|---|---|---|
| List of months | At launch, when the app becomes active or the network changes, and every 60 seconds while Home is open | One request, up to 16 KB |
| A month | When its count changed. The newest month also at launch and when the app becomes active | One request per month |
| People | When older than an hour | One request, plus one per person for up to 80 people |
| A person's photos | When the person opens and the list is older than an hour | One request per 1,000 photos, then [finding 5](findings.md#5-one-request-per-photo-for-a-persons-faces) |
| Camera photos | At most once a day, once complete | [Finding 6](findings.md#6-the-camera-list-starts-over-at-every-launch-until-it-finishes) |

A launch asked for the list of months once or twice.

## How it was measured

- **Machine:** an Apple silicon Mac (M1, 8 cores, 16 GB), Xcode 27.2, iPhone 17 Pro simulator with iOS 27.2. An iPad Pro
  11-inch simulator for the swipes. Other programs were open; most runs started at a load average of about 3 to 6.
- **Build:** `Release` (optimized), with the `DEBUG` condition switched on only to allow the launch arguments that sign
  in.
- **Server:** the [mock server](../../Tools/MockServer/README.md) with its usual library and with `MOCK_ASSETS=30000`
  and `100000`. The mock searches all photos for each month, which would have measured the mock and not the app. So a
  wrapper outside the repo prepared the months in advance and wrote down each request.
- **Probes:** temporary code, not in the repo. It timed functions, watched how long each turn of the main run loop took,
  counted frames with a `CADisplayLink`, and read the memory footprint. "Busy" includes time the main thread was
  waiting. Stacks came from `sample`.
- **Scrolling:** a script moved the scroll view at a fixed speed. For Home it was checked with real touches from a
  temporary UI test, once for each variant, and that gave the same picture.
- **Causes:** the suspect was switched off and the run repeated. That is how the tile in finding 2 was found, and how
  the likelier suspects (blur, glass, shadows) were cleared.

### What these numbers can't tell

- **How it feels on a phone.** A simulator uses the Mac's processor and draws differently. The waiting in finding 2,
  heat, battery, 120 Hz screens and the motion sensor can only be judged on a device.
- **Real networks and servers.** A local server answers at once. A real one also searches a database.
- **The padded photos have no places and no people.** That hides cost in Trips, Atlas and People. A second library with
  places on 80% of the photos, and one person in half of them, was used for findings 5, 8 and 9.
- **Every photo is one of a few small test images**, so downloads and decoding are cheaper than with real ones.
- **Not measured:** pinching and dragging the scrubber in All photos, video playback, a full 2 GB image cache, the time
  to read a large person's list from disk, restoring from the Trash, and energy as such (only processor time).
