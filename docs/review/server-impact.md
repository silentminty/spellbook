# SpellBook’s impact on a self-hosted Immich server

Static review of revision `1ab76b6`, December 26, 2026. Request counts below come from the Swift client. No live server was contacted. CPU time, database work, disk reads, bandwidth and latency depend on the deployment and remain unmeasured. Source paths start in the app’s `immich-native/` directory.

**Reduce automatic people statistics first.** They recur even when the user only opens Home. The largest predictable one-time cost is loading timeline metadata for every uncached month. Large selections and searches can add bursts while those loads are running. For a remote server, measure video and original file transfers separately because a single transfer can outweigh hundreds of small responses.

## What opening the app costs

| Scenario | Expected requests from that path |
| --- | --- |
| Cold cache, 10 years with photos every month, 500 visible people on one page | 1 timeline list + 120 month requests + 1 people page + 80 statistics = **202** |
| Warm foreground, unchanged library, fresh people cache | Typically **2** timeline requests for the list and newest month |
| Same foreground after the one-hour people cache expires, same 500 people | Typically **83** across timeline and people |
| Open the people directory with 500 named people and 80 counts already available | **420** additional statistics requests if the other counts are unknown |

These are per-device examples for successful requests. They exclude server info, retries, images, phone checks, other Home features and overlapping refreshes. A month is a metadata response including coordinates. A large import concentrated in one month increases response size even if request count stays low.

## Findings in priority order

### 1. High recurring cost from people statistics

Launch and foreground refresh the people list when stale. Each page holds 500 people. The store asks for statistics separately for the first 80 visible people, six at a time. Opening the directory fills every missing named count, including offscreen rows. Those additional results stay in memory and are discarded on the next list refresh. A failed count can be requested again.

Keep the cached directory usable while it refreshes. Persist counts with their own freshness dates, prioritize visible people and defer the rest. Verify that opening Home alone no longer triggers 80 statistics calls.

Evidence in `App/Session.swift:334`, `Data/PeopleStore.swift:66–139` and `API/ImmichClient.swift:295`.

### 2. High burst potential during bulk deletion

With Apple Photos access, checking local copies can enqueue 500 individual asset detail tasks before confirmation. The transport determines how many reach the server concurrently. On iPad Home, the selection bar can already have fetched 200 details for a size estimate after a 400 ms pause. It retains only sizes. For a single 500-item selection, that can mean **700 detail reads before the bulk write**, even if the user subsequently cancels. The estimate is specific to screens using SelectionBar.

Share the detail results between the estimate and local matching, sample fewer items for an approximate size and bound matching to a small worker pool. Preserve the checksum verification before deleting local copies.

Evidence in `Features/Home/PadHome.swift:78`, `Features/Select/DeleteConfirm.swift:122–170` and `Data/AssetActions.swift:55–87`.

### 3. High initial load from overlapping library work

Both layouts start a complete timeline index. The bulk loader uses four workers and reuses saved months with matching counts unless marked stale. The people refresh and image pipeline have independent limits of six each. The session’s eight connections per host do not establish a shared limit on concurrent requests. The individual limits also do not predict exact concurrency on the wire.

Daydream and Wide World share a camera index. When needed, a full pass with 100,000 matching images takes about 100 pages plus two filename exclusion searches, which can themselves paginate. The store spaces pages by 400 ms, saves progress, normally checks changes daily and can repeat the full pass after 30 days on an unmetered connection. Wide World can separately inspect up to 300 candidate thumbnails sequentially, with cached images and saved decisions reducing requests.

Preserve disk reuse and resumable scans. Give visible photos priority over historical months and automatic enrichment. Measure time to first photo and foreground latency while a second device browses before choosing a shared concurrency limit.

Evidence in `App/RootView.swift:229`, `App/PadRootView.swift:233`, `Data/LibraryIndex.swift:125–139`, `Data/TimelineStore.swift:484–526,583–601`, `Data/CameraPhotoStore.swift:178–269`, `Data/WideWorldStore.swift:219–255`, `Media/ImagePipeline.swift:110` and `API/ImmichClient.swift:43–49`.

### 4. Medium recurring cost from search and face lookups

A completed first page starts up to 16 asset detail requests for people suggestions. Typing is debounced by 450 ms, but the suggestion task runs independently. A generation check discards stale results after the requests finish. Scrolling a full smart search to 1,000 results asks for 100, 250, 400, 550, 700, 850 and 1,000 results. That totals **3,850 result records** if all seven responses fill. The client removes duplicates locally.

Cancel obsolete suggestion tasks, cache people by asset and defer enrichment until suggestions are visible. Measure response bytes before changing the growing result window. The current smart search path lacks a cursor. Separately, opening a person can page through every matching asset with EXIF and people data. A person with 50,000 matches can require 50 pages, with the saved list normally reused for an hour.

Evidence in `Features/Search/SearchModel.swift:45–47,104–120,171–232`, `Data/PeopleStore.swift:287–317` and `API/ImmichClient.swift:318–335`.

### 5. Medium duplicate work when phone photos remain unuploaded

Foreground refresh checks displayed phone photos in one checksum lookup. After the timeline refresh, a scan checks unresolved photos from the last 30 days in batches of 100. A successful negative lookup leaves the item eligible for the second pass. With 300 displayed missing photos, one checksum each and no matches, that can mean one large lookup followed by three more for the same photos.

Batch the initial check too. Reuse successful negative answers within the same refresh, while allowing a later refresh to discover new uploads. Keep failed and canceled checks eligible for retry.

Evidence in `App/Session.swift:341–352`, `Data/PhonePhotoStore.swift:83–99,133–165,190–205` and `API/ImmichClient.swift:266–280`.

### 6. Medium risk of amplifying overload

The timeline retries failed refreshes after 2, 5 and 15 seconds. Each retry can request the list and outstanding months again. The HTTP error mapping discards Retry-After. A fast failure can also leave people workers moving straight to the next ID. Devices reconnecting together may repeat the same bursts.

Honor Retry-After on 429 and 503 responses, add jitter to transient read retries and pause optional workers during cooldown. Skip automatic retries for permanent permission errors. Keep mutation retries separate to avoid replaying destructive actions.

Evidence in `API/ImmichClient.swift:159–168`, `Data/TimelineStore.swift:219,390–402,446–459` and `Data/PeopleStore.swift:121–139`.

## Media transfers and server changes

- The image pipeline checks memory and disk, shares matching in-flight work and limits network fetches. Keep these protections. Sharing downloads originals sequentially for up to 100 selected items, skipping server downloads for phone-only items.
- For pinned self-signed hosts, the playback proxy buffers a range until completion. An open-ended range can transfer the entire remainder before playback receives data. Test startup, seeking and cancellation on a large video. Stream chunks if measurements show substantial wasted transfers.
- Echoes automatic playback downloads are disabled in this revision because the Play spell is shelved. Before enabling it, budget for up to 40 recordings initially and eight on later openings. The code downloads playback files for local audio analysis.
- The reviewed phone scan sends checksums. It does not upload photos. Favorites, trash, permanent deletion, restore and empty-trash actions do change server data. Bulk deletion sends IDs together. The hundreds of reads described above occur during preparation. Preferences sync uses iCloud.

Evidence in `Media/ImagePipeline.swift:193–250`, `Media/ShareHelper.swift:6–22`, `Media/VideoPlayerFactory.swift:43–88`, `Derive/Spells.swift:40`, `App/RootView.swift:21–25`, `App/Session.swift:122–132`, `Derive/EchoesRules.swift:4–5`, `API/ImmichClient.swift:236–257` and `Data/SyncStore.swift:15–27`.

## How to verify the impact

1. Use a disposable test library. Count requests by method and normalized route on the mock server for cold launch, warm resume, stale people refresh, directory open, search replacement and selection followed by cancellation.
2. Simulate 429 and 503 responses with Retry-After. Check whether optional requests continue during the cooldown. Record peak outstanding requests and duplicate asset reads.
3. On a representative isolated Immich instance, repeat with one and two clients. Compare response bytes, p95 latency for a second viewer, server and database CPU, disk reads and error rates against idle and warm baselines. Keep API keys, query text, checksums and asset IDs out of reports.
4. Compare the same scenarios after each change. Count improvements separately from changes in transferred bytes and interactive latency.
