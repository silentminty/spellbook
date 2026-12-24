# Immich Native — v1 Spec (iPhone + iPad)

Status: approved direction, ready to build · Date: 2026-12-10
Mockups (Design canvas, page "Ambient glass (animated)"): https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e
Artboard links use `#artboard-<File>`; for example, `…/7EY3afEwChAPHjXVY5156e#artboard-Home`.

---

## 1. Product

A native SwiftUI client for a self-hosted **Immich 3.4.2** server on iPhone and iPad. The design puts form over function: it is highly animated and does not look like any other gallery app. The two most common actions are **opening recent photos** and **searching**.

### v1 scope
- **Connect:** server URL plus **API key only**. No email/password and no OAuth.
- **View:** all asset types: photos, videos, Live Photos, RAW (shown as server previews), panoramas (shown flat in v1) and stacks.
- **Delete:** move to Trash by default, delete permanently, restore, and empty Trash.
- **Search:** smart search (CLIP), filename, description and text in photos (OCR), plus filters for people, place, date and type.
- **The picked concepts below**, on both iPhone and iPad.

### Out of v1
Upload and backup, editing, sharing links, album editing, utilities (cleanup, storage), offline mode, widgets.

### Picked screens (canvas title → artboard file)
| # | Screen | iPhone artboard | iPad artboard |
|---|---|---|---|
| 1 | Home — recent photos | `Home` | `iPadHome` — build **both** variants: pleated days and fanned stack (§5.2) |
| 2 | Search | `Find` | none (derive) |
| 3 | People over time | `People` | layout from `iPadPeople`, content matches iPhone 3 (§5.4) |
| 4 | Places + time | `Places` | `iPadPlaces` |
| 4A | Tip the map on its side | `PlacesTip` | none (derive) |
| R2 | One impossible day | `ImpossibleDay` | panel in `iPadPlaces` |
| 5A | Viewer: the frame opens + missing weekend | `PhotoFrame` (+ gestures from `Photo`) | none (derive) |
| 6 | All photos (pinch zoom) | `Gallery` | grid section in `iPadHome` |
| R2 | Echoes | `EchoesRadioView` | existing video playback (on-device sound analysis) |
| — | Connect (API key) | `Login` (Baseline page) | none (derive) |
| — | Select & delete | `Select` (Baseline page) | none (derive) |

"Derive" means applying §3 (look) and §4 (layout rules) to that screen. The Connect and Select screens are restyled from the Baseline page into Ambient glass.

Not picked; don't build: Find-clue, Seen/Written, People-age (as its own screen), Twenty Questions, Guest appearances, Just before, HomePleats (as the iPhone home).

---

## 2. Platform and tech

- **Deployment:** iOS/iPadOS 27.0+ (the project is set to 27.2; Xcode 27.2). The target device families are already "1,2,7": iPhone, iPad and Mac Catalyst/visionOS-compatible. Build and test iPhone and iPad only.
- **Language:** Swift 6 language mode with strict concurrency. The project currently says `SWIFT_VERSION 5.0`, so raise it in Task 0.
- **UI:** SwiftUI. Use the `Observation` (`@Observable`) state model and `NavigationStack`. iPad uses `NavigationSplitView` plus `.inspector`. Use system Liquid Glass materials (`.glassEffect`) where they match the mockup; otherwise use `.ultraThinMaterial` plus a 1 px white stroke at 18–25% opacity.
- **Media:** `AVPlayer`/`AVPlayerLayer` for video and Live Photo motion. Use `PhotosUI` `PHLivePhotoView` only if it can be fed server files; otherwise play the motion video over the still.
- **Maps:** MapKit for SwiftUI. Draw the tilted and side-on views (4A) yourself with SwiftUI `Canvas`, plus Metal if needed.
- **Face alignment:** Apple Vision (`VNDetectFaceLandmarksRequest`), run on device on face crops, for eye alignment in People over time.
- **No third-party dependencies in v1.** Write the image cache and thumbhash decoder in-house; thumbhash is small.
- **Project:** `immich-native/immich-native.xcodeproj`. The project file is `project.xcproj` rather than `project.pbxproj`, so check that it opens and builds before anything else (Task 0).

### Suggested module layout (folders/groups in one target for v1)
```
App/            ImmichApp, AppModel (session, server), RootView (iPhone tabs / iPad split)
API/            ImmichClient (URLSession, x-api-key), DTOs (Codable), Endpoints
Data/           TimelineStore, AssetStore, PeopleStore, PlacesStore, SearchStore, TrashStore
Media/          ImagePipeline (memory + disk cache, prefetch), Thumbhash, VideoPlayerFactory
Derive/         HomeLocation, TripSuggestions, TripStory, AgeCalculator, LocalClock, GapBands, FaceAligner, EchoesRules, EchoesTuning
DesignSystem/   Glass, AmbientBackground, Tokens, Motion, TimeSlider (+ magnifier), Chips, Pleats
Features/       Connect, Home, Search, People, Places, PlacesTip, ImpossibleDay, AllPhotos, Viewer, Select, Trash, Echoes
```

---

## 3. Visual language: "Ambient glass"

- **Ground:** near-black backgrounds (`#05070D`–`#0A0608`) with 2–3 large blurred color blobs that drift slowly (14–22 s alternating loops, blur ≈ 60–90 pt, opacity 0.45–0.7).
- **Ambient tint:** blob colors and the accent ("glow") come from the photo currently in focus: the newest photo on Home, and the open photo in the Viewer. Take a 2–3 color palette from the decoded thumbhash or a 16×16 downsample. When nothing is in focus, the fallback accent is `#FF8A4C`.
- **Glass:** fill `white @ 8–14%`, background blur 20–30 pt (saturation 180%), stroke `white @ 18–30%`. Corner radii: controls are fully rounded capsules; cards 26–32 pt; tiles 14–20 pt.
- **Type:** SF Pro (system). Large titles are 34–44 pt heavy with tight tracking (−1 to −1.5). Labels: 12–13 pt semibold, sometimes all caps with +1.5–2 tracking. Times and dates use tabular figures.
- **Contrast:** text sits on photos only over a dark glass chip or with a text shadow. Every text/background pair must meet WCAG 4.5:1.
- **Motion vocabulary** (the house style, used everywhere):
  - *Rise:* entrances lift 24 pt and fade in, with a spring (response 0.5, damping 0.8).
  - *Bloom:* results scale from 0.55 to 1, blur from 12 to 0 and fade in, staggered 40–120 ms per item.
  - *Bob / float:* idle cards drift 6–12 pt on 3–5 s loops, out of phase.
  - *Sheen:* a light sweep across hero cards every 6 s.
  - *Pulse / ripple:* place pins and live elements.
- **Reduce Motion:** turn off drift, bob, sheen and auto-play loops. Replace each transition with a crossfade that keeps the element under the finger (crop, date, selection) in place. Video does not auto-play.
- **No emoji, no fake status bars. Tap targets are at least 44 pt.**

---

## 4. Navigation and layout rules

### iPhone
- **Bottom bar (floating glass):** a **dial** of section names — **Library · Home · People · Places** — and a **search orb** beside it. The bar keeps 26 pt clearance above the home indicator and hides while a sub-screen is pushed.
  - **Dial:** one glass capsule. The current section sits in the middle in bold with a twinkling four-pointed star above it; its neighbors are dimmer and fade out at the capsule's edges. Tap a name or swipe the dial to switch. VoiceOver sees one adjustable element (swipe up/down changes section) plus each name as a button.
  - **Search orb:** a thin white ring, a radial gradient (white → ambient accent → dark), a dark magnifier and a soft accent glow. Tapping it opens Search. VoiceOver: a "Search" button. The empty Search field rotates the example searches (the old pill did that).
  - **Sections with no data leave the dial.** People leaves when the named-people list has loaded and is empty; Places leaves when the library has loaded and no asset has GPS. Library and Home always stay. Until those stores have loaded, both stay, so the dial doesn't jump at launch. If the current section leaves, the app goes Home.
  - **Library always shows the sections.** The dial never switches to zoom levels. Zoom in All photos is by pinch only (Days ↔ Months ↔ Years ↔ jump list, see 5.8); there is no Years · Months · Days picker.
- **Pull down** on Home to open Search, the same as tapping the orb. (Not in All photos: it fired by accident when scrolling back to the top.)
- **Buttons on spell pages** *(2026-12-23)*: every spell page puts its buttons in the same places.
  - **Bottom left:** back (`BackOrb`).
  - **Bottom middle:** the page's own control, such as a month strip, Spin again, a jump list, or Listen.
  - **Bottom right:** All photos (`TimelineOrb`), on the day or month being looked at.
  - **Top right:** everything else, such as share, + and ….
  - New and redesigned pages follow this from the start. The pages built before it (Palette and People have share at the
    bottom right; Live portraits has nothing there; Years ago today has its jump list beside All photos) change together
    in one pass, after the last spell is redesigned.
- Sub-screens push onto a `NavigationStack`: Places → Tip the map, Places → One impossible day, any grid → Viewer, Gallery → Select. Open Echoes from its Home spell (Q3).

### iPad (landscape is the primary design case; portrait must also work)
- **`NavigationSplitView`:**
  - Sidebar (glass, 248 pt) with server name, sections (Home, All photos, People, Places, Echoes, Search), a People row, recent searches, Trash, and connection status. **People and Places leave the sidebar by the same no-data rule as the iPhone dial.** Echoes appears with ten playable sounds.
  - Content column.
  - `.inspector` for asset details when one is selected. It sits on the page with the grid, not around the navigation stack, where it stops pushed pages from appearing.
- **Search:** a field at the top right of the content column, with the **⌘F** shortcut.
- **Keyboard shortcuts:**
  - Space: Quick Look-style preview
  - ← →: next/previous asset
  - ⌫: move to Trash, with confirmation
  - ⌘A: select all in a section
  - ⌘F: search
  - Esc: close viewer
- **Pointer:** hover effects on tiles.
- **Every screen on iPad is a multi-column composition, not a stretched phone:**
  - **Home:** hero photo, a column of pleated days, and the spell deck below as a four-column bento.
  - **People:** the time-lapse or "At your age" panel next to the comparison panel, with a full-width slider.
  - **Places:** the map next to a side panel for One impossible day, a year slider along the bottom, and trips in the sidebar.
  - **Viewer:** the photo, an inspector on the right, and the missing-weekend strip along the bottom.
  - **All photos:** more columns per zoom level: years 24, months 10, days 6.
  - **Echoes:** a full-screen photo and a full-width radio dial that shows more years.
  - **Tip the map:** a larger scene with the year axis on the left and a legend panel on the right.

---

## 5. Screens

Each section lists: purpose, layout, interactions, motion, data, states and acceptance criteria. The API is in §7; derived values (trips, ages and so on) are in §8.

### 5.1 Connect (API key) — `Login` (restyle into glass)
- **Fields:**
  - Server URL. Validate as you type with `GET /api/server/ping`, then show the version from `/api/server/version` as a green "v3.4.2" check.
  - API key: a secure field with a Paste button.
  - Help text: "Create one in Immich web › Account Settings › API Keys. Give it asset read, delete and search permissions."
- **Connect:** calls `GET /api/users/me` with `x-api-key`. On success, store {url, key} in the Keychain and go to Home.
- **Errors:** host unreachable; 401 (bad key); TLS failure. For TLS failures, offer "Trust this certificate" for self-signed servers: pin per host and store the fingerprint.
- **ATS:** allow plain-HTTP LAN servers (`NSAllowsLocalNetworking`) and warn that the connection isn't encrypted.
- **Acceptance:** a valid URL and key reach Home; a bad key shows an inline error; the app relaunches straight to Home.

### 5.2 Home — recent photos — `Home`
- **Header:** "THU · DEC 10 · LISBON" (date of the newest asset plus its city), a large **Today** title, and an account button (server, sign out, trust settings).
- **Hero:**
  - The **3D fanned stack of the 4 newest photos.** They bob, sheen, and tilt with `rotateY`.
  - Caption chip: "▶ 0:42 · 18:42 · 23 new". It shows video duration when there is one, the time of the newest photo, and the number of assets since the start of the local day.
  - Tap opens the Viewer on the newest photo; swiping the fan cycles through it.
  - **No photos today:** the hero shows the newest day that has photos instead (title "Yesterday", "Sunday", "Dec 18"), and that day is highlighted in the day row. Picking another day shows a **Latest** button that returns to it. "No photos yet" only shows for an empty library.
- **"This week" row:** horizontal day tiles (Wed, Tue…) with staggered rise. A tile opens the Viewer at that day. The **"All photos"** link opens 5.8.
- **Spells:** below This week, a "Spells" header with a "Hold to arrange" hint, then the spell deck as a **bento** of glass tiles (below). There is no photo grid on Home.
  - A **spell** is a small animated glass card that does one thing with the library. It appears **only when the library has data for it**: never a grey placeholder, and no spinner cards. Nothing shows until the library index has loaded.
  - All data comes from what the app already loads (timeline, library index, people). No new endpoints or API-key permissions.
  - Default order: Years ago today, Palette, Live portraits, People over time, Trips, Spin, Echoes, By heart, then the five stand-in spells below.

| Spell | Shows when | Card | Tap |
|---|---|---|---|
| [Years ago today](spells/years-ago-today.md) | Library has assets on today's month/day (wall clock) in an earlier year | Title, "Dec 14", "4 years · 38 photos"; a small fan of up to 3 cards, one per year, each with a year chip | Year-by-year mosaic with Jump and Timeline orbs |
| Palette | Current year has at least one photo | A small fan of 12 month chips painted with each month's standout colors, fanning out once each time Home appears (not under Reduce Motion); the current month's chip is lifted. Details in `spells/palette.md` | The Palette page, on the current month |
| [Spin](spells/spin.md) | Library has at least 20 assets | The current day's photo behind a slide projector tray, with a line saying how long ago the day was. The Book keeps its still reels. | Opens the projector on the tile's photo; other layouts open it already spinning. A spin lands on one day, with haptic ticks as slides pass. Under Reduce Motion the day crossfades in. |
| Live portraits | At least 1 Live Photo | Dark warm wall with up to 4 Live Photos in gilt frames, each in its photo's shape; every ~8 s one plays its motion once and settles (no auto-play under Reduce Motion) | Viewer over the Live Photos |
| People over time | At least 1 named person | Row of the top named faces (bobbing), names under | People (5.4) |
| Trips | The library has a photo (see `docs/spells/last-trip.md`) | The trip you added that ended last: one big photo on the usual small tile, a pop-up paper map with its days' photos standing on it on larger ones; name · days, "Trips". Before the first trip: a blank map, "Add your first trip" | All trips as small maps by year; one opens the trip page: turn the map, step through the days, Timeline orb |
| [Echoes](spells/echoes.md) | At least 10 playable sounds | Photo over a radio dial that silently tunes once each app opening | Opens the radio on the tile’s sound (5.10) |
| [By heart](spells/by-heart.md) | At least 5 favorites (photos and videos, not trashed) | On the Bento tile, the favorite on show fills the tile, with the heart emblem and "312 favorites" above "By heart". Each time the app is opened, a new favorite arrives: the old photo fades into it in grey, the little heart turns pink and beats, and the color spreads from it over the tile. The Book keeps its stand-in art (a silver frame). | Opens the By heart page on the tile's photo, standing still; the other layouts open it on the current favorite and play its arrival. The page shows one favorite at a time (swipe for the next or the one before) and "All N favorites", by year. |
| Passport *(stand-in)* | Always | Two rotated ink stamps on deep teal; small | Places (5.5) |
| One impossible day *(stand-in)* | Always | Two map pins joined by a dashed line, a clock halfway; wide | One impossible day (5.7) |
| Wide world *(stand-in)* | Always | Slowly panning panorama under a left fade; wide | None yet (coming soon) |
| Golden hour *(stand-in)* | Always | Dusk gradient with a low sun; small | None yet (coming soon) |
| Where it began *(stand-in)* | Always | Faded sepia print of a first photo; small | None yet (coming soon) |

  - **Stand-in spells** are real spells (they appear in Hold to arrange; a saved order from before gets them appended) with placeholder art at large, wide and small and short descriptive subtitles, no counts. Their real data and actions arrive one at a time (`spells-plan.md`). A tile with no action is not a button; VoiceOver reads "<name>, coming soon" ("Today's spell, …" for the hero). Their motion stops under Reduce Motion.

  - **Hold to arrange:** a long press on the deck (or the "Hold to arrange" button) opens a full-screen carousel of all spells, available or not. Earlier / Later reorder, Hide / Show removes a spell from Home, Done closes. Unavailable spells are dimmed with the reason ("Needs named people"). Order and hidden spells are stored locally (not per server). VoiceOver: each card is one element with Move earlier, Move later and Hide/Show actions. Reduce Motion uses crossfades.
  - A line "More appear as your library grows." shows while Live portraits, People over time, Trips or Echoes is unavailable.
  - **Bento layout:** one spell is **today's spell** (the hero): Years ago today when visible, otherwise a daily rotation through the visible spells (stable within a day). It is a `large` tile with a "Today's spell" chip (VoiceOver label starts "Today's spell,"). Every other spell has a usual size: `wide` (Years ago today, Wide world, One impossible day) or `small` (Palette, Live portraits, People over time, Trips, Spin, Echoes, By heart, Passport, Golden hour, Where it began). Gaps are 12 pt; tile heights 204 / 104 / 160 pt (large / wide / small), radii 28 / 24 / 24. Each card draws its own art per size.
    - **iPhone (2 columns):** the hero full width; a wide is a row of its own; a small pairs with the next small later in the saved order; a lone small becomes wide. No holes.
    - **iPad (4 columns):** the hero takes 2 columns × 2 rows on the leading side; the next two units (a wide, or a pair of smalls) fill the 2 × 2 space beside it, and the hero's height follows them. After that, units go two to a row, preferring a partner of the same kind so heights match; a lone wide spans the row and a lone pair becomes two wides.
    - Saved order, hidden spells, Hold to arrange, entrances and Reduce Motion are unchanged. The rules are pure code (`SpellBento`) with tests.
  - **Four layouts, one switch:** Hold to arrange has a glass **Bento · Sky · Book · Reading** control under its title, with a small still preview of the choice (one adjustable VoiceOver element, 44 pt segments). It is saved locally (default Bento) and Home redraws when Arrange closes. Only the chosen layout is built.
  - **Sky layout:** only the spells section changes; the header, "Hold to arrange" and "More appear…" lines stay. The section is a deep navy sky that fades in from the page background, with faint background stars and dashed constellation lines. Every visible spell is a 4-point star with its name: today's spell (same hero rule as the bento) is the biggest, with a glow halo in Home's ambient color and its one-line subtitle; the next 4 in saved order are medium and bright; the rest are small and dim. Stars sit in rows (2–3 per row on iPhone, more on iPad), each jittered by a fixed offset from its spell id, never overlapping. Tap casts (same action as the tile); long press anywhere opens Arrange. Each star is one VoiceOver button in saved order ("Today's spell, <name>: <subtitle>"; stand-ins "<name>, coming soon", not buttons), touch target at least 44 × 44 pt. Twinkle and halo breathing use system-run animations (no per-frame redraw) and stop under Reduce Motion. Rules are pure code (`SpellSky`) with tests.
  - **Book layout:** a dark leather book that opens at today's spell, one spell per page in saved order. Swipe turns the page (a page swing about the leading edge; crossfade under Reduce Motion), colored tabs on the trailing edge jump to a page, tapping the page casts. Header line: "Page N of M".
  - **Reading layout:** three gold-framed tarot cards drawn for today: today's spell raised and glowing in the middle (gentle bob), two more picked by a daily rotation over the rest. Under them "Drawn for <date>" and a one-line caption, then the face-down deck of the remaining spells fanned out (shown with 4 or more visible spells). Tapping the deck turns its top card face up just below it (each tap draws the next, cycling); tapping a face-up card casts it. Header line: "Today's reading". The bob and the deck's sparkle are system-run loops and stop under Reduce Motion, where a drawn card fades in instead of flipping. Rules are pure code (`SpellReading`, `SpellLore`) with tests.
- **Ambient:** the blobs are tinted from the newest photo.
- **iPad (`iPadHome`):** sidebar; the spell deck below the hero, as a 4-column bento (same availability rules, saved order and Hold to arrange as iPhone; see Bento layout). **Build both hero variants; the user picks one later:**
  - **Variant A, Pleated days:** newest photo hero plus a column of pleated days beside it, as in the mockup. Pressing a pleat opens that day and fans its photos.
  - **Variant B, Fanned stack:** the iPhone 3D fanned stack, scaled up, beside a "This week" column.
  - Switch between them with `HomeHeroStyle` (enum `.pleats` / `.fan`) in a hidden Settings → Developer toggle; default `.pleats`. Keep each variant a self-contained view so the loser can be deleted cleanly.
- **Data:**
  - Timeline buckets (newest), then assets in the newest bucket.
  - People ranked by asset count (`/people` plus `/people/{id}/statistics`, cached).
  - Trips: the trips you add yourself; the app only suggests them, by the rules in `docs/spells/last-trip.md`.
- **Acceptance:**
  - Cold launch to an interactive Home in under 1.0 s with cached data, under 2.5 s on LAN without a cache.
  - The newest photo is tappable during its entrance animation.

### 5.3 Search — `Find`
- **Layout:** large title "Search", subtitle "Ranked by meaning, not file names", close button.
- **Results:**
  - A **best match** hero card on top with date and place, then a 3-column grid with rounded tiles that bloom in, staggered.
  - An "In these" row of faces recognized across the results.
- **Query parsing into chips:** as you type, recognized people names, places (from `/search/suggestions?type=city|country`) and dates or date ranges become chips that pop above the bar, for example Maya, Beach, Summer 2025. Chips feed the `personIds`/`city`/`takenAfter`/`takenBefore` filters, and the remaining text is the CLIP query.
- **Mode button in the bar:** Smart (`/search/smart`) · Filename (`/search/metadata` `originalFileName`) · Description · Text in photo (`/search/metadata` `ocr`). Smart is the default.
- **Bar:** stays at the bottom with the keyboard up.
- **Empty state:** recent searches plus example searches.
- **Motion:** a scan sweep while a request is in flight; results bloom in as each page arrives (cursor paging, 100 per page).
- **iPad:** a two-column layout, with the best match and filters on the left and the results grid on the right (derive).
- **Acceptance:**
  - Smart search returns results for natural language.
  - Typing a known person's name produces a person chip that filters the results.
  - The OCR mode finds text in photos.

### 5.4 People over time — `People` (iPad: `iPadPeople`)
- **Picker:** horizontal row of face circles; pick **1–3 people**. Selected faces get a glow ring and a check badge.
- **One person: time-lapse.**
  - A 220 pt circular portrait crossfades one face crop per year (or per month when zoomed in).
  - Faces are **eye-aligned**: Vision landmarks run on the face crop; fall back to centring the bounding box.
  - A progress ring sweeps around it, and a dotted outer ring rotates slowly.
  - Label: "Maya · 3 yrs" and "2023 · 288 photos". Age comes from `birthDate` when it is set; otherwise show the year only.
- **Two or more people:** overlapping translucent circles that breathe, with a count of shared photos and a **Together / Any of them** switch.
  - Together = assets containing every selected person (intersection, computed on the client from per-person search).
  - Any = the union.
  - Tapping the count opens a grid of those assets.
- **Time slider (shared component):** play button, monthly density bars, knob, year labels.
  - **Magnifier (from 3A):** lifting the thumb vertically while dragging changes the scale from years to months to days.
  - The lens bubble shows the scale under the finger ("2024" → "Mar 2024" → "Thu, Mar 14").
  - Light haptic each time the scale changes and at each month edge.
- **iPad:** same content as iPhone (decided 2026-12-10). Take only the **layout** from `iPadPeople` (sidebar, header with picker, two panels, full-width slider). **Don't** build the At your age or The moment you met panels from the mockup.
  - Left panel: the time-lapse (one person) or Together/Any (several).
  - Right panel: a photo grid for the current slider position.
  - Magnifier slider: full width along the bottom.
- **Data:** `/people` (name, birthDate, thumbnail); per-person assets via `/search/metadata` with `personIds` (paged, `takenAt` order); faces via `/faces?id=` for crops.
- **Acceptance:**
  - Scrubbing one person shows correctly ordered face crops with ages.
  - Together/Any counts match a server search with the same people.
  - The magnifier changes scale without lifting the finger.

### 5.5 Places + time — `Places` (iPad: `iPadPlaces`)
- **Map:** full-screen dark map, tilted (MapKit `.imagery` or `.standard` with a dark style and pitch ≈ 26°). Shows the selected trip or time range.
- **Pins:**
  - Cluster markers that **pop in sequence** in capture order, with ripples.
  - The trip **route line draws itself** (stroke animation) in time order.
  - A **photo stack bubble** fans out at the busiest cluster with a count badge; tap it to open the Viewer.
- **Header:** the name of your trip, its dates and number of days. **Home** appears dimmed as an off-screen indicator ("Home · 1,143 mi ↗", in miles or kilometers as the device's region uses them).
- **Bottom glass panel:**
  - Play button (animates the year).
  - Year and number of trips.
  - **"With people"** filter, which uses the 5.4 picker.
  - Trip labels over a weekly density chart; the selected trip is in the accent color.
  - Draggable knob, with the same magnifier behavior as 5.4.
- **Pinch out on a region:** the slider becomes a chart of **every visit to that region across years**; tap a bar to jump to that visit.
- **Entry points** to **Tip the map** (4A) and **One impossible day** (R2): the actions "See every visit here (3D)" and "One impossible day in <city>".
- **iPad (`iPadPlaces`):** sidebar includes TRIPS · <year> (a tap opens Places on that trip); map on the left, **One impossible day** panel on the right, year slider along the bottom.
- **Data:**
  - `/map/markers` (id, lat, lon, city, country), filtered by `fileCreatedAfter`/`fileCreatedBefore`.
  - Asset dates come from the markers and timeline buckets.
  - Trips are the ones you added (`docs/spells/last-trip.md`); home comes from §8.
- **Acceptance:**
  - Scrubbing a year fades pins in and out by date.
  - Your trips are labeled, and their map leaves out photos from the plane.
  - Play animates through the year in about 10 s.

### 5.6 Tip the map on its side — `PlacesTip`
- **Scene:** a neighborhood ground plane (grid plus street paths plus footprints for frequently photographed spots) that **tilts from flat to side-on**, driven by a "Flat ↔ On its side" slider and auto-animated on entry.
- Above each footprint, **one slab per year** with photos, stacked by year. Missing years leave gaps, so moving home shows as two stacks that start and stop at different heights.
- **Year axis** on the left. Scrubbing up (or auto-playing) **lights one year's layer** across all stacks: glow, slab scales to 1.18, and the year label brightens.
- **Legend:** color per place (for example "Old apartment · 2019–21", "New place · 2022–"). Places with names come from §8 home detection; others use the city or street from reverse geocoding.
- **Tap a slab:** grid of that year's photos at that spot.
- **iPad:** larger scene, legend panel on the right, year axis on the left (derive).
- **Implementation:** project the selected coordinates into a fixed-camera 2.5D scene (SwiftUI `Canvas` with a 3D transform, or Metal). Choose the region with MapKit first.
- **Acceptance:** the tilt animates smoothly at 60 fps (120 on ProMotion), slabs match per-year counts, and tapping a slab opens the right assets.

### 5.7 One impossible day — `ImpossibleDay` (iPad: panel in `iPadPlaces`)
- **Pick a city:** chips for the cities with the most photos.
- **Playback:** a 24-hour sequence of that city's photos ordered by **local clock time** (`localDateTime`), each from whichever year or trip it came from. It plays as a crossfading frame of about 2 s per beat.
- Over each frame: a large time ("06:12") and a chip with the real date and a short label (for example "Apr 3, 2018 · station"). The chip has a colored dot per year.
- **Background sky color** follows the time of day: dawn, then noon, dusk and night.
- **24-hour strip:** a bar per hour colored by year, with a playhead. Hours with no photos are **hatched**, with a note such as "Never photographed between 3 and 6 a.m."
- **Controls:** play/pause; drag the playhead to scrub.
- **Data:** assets for a city through `/search/metadata` with the `city` filter (paged); group by local hour and minute; pick one representative per beat.
- **Acceptance:** frames are in local-time order, real dates show at every cut, and empty hours are hatched.

### 5.8 All photos — `Gallery` (+ Select & delete, + Trash)
- **Header** (scrolls with the grid): a small tracked caps label "LIBRARY · 27,412" and a 44 pt **Select** glass pill. No title, picker or date-range subtitle.
- **Zoom levels:** Years / Months / Days by **pinch only, as one continuous zoom**, both ways. Pinching out at Years opens the **jump list** (one step beyond Years), which lists only years with photos.
  - Years: the dense wall (14 columns, 24 on iPad) per year. The year is a huge thin word (112 pt) with "3,104 photos" under it; tapping it opens the jump list.
  - Months (the mosaic): 4 columns (8 on iPad), 3 px gaps, 4 pt radius. Each month starts with its name in huge thin lowercase type (112 pt for the newest month, 88 pt for the rest) that drifts sideways with scroll, always toward the trailing side so it never leaves the screen (0.15 × the header's distance from the top, at most 60 pt, settling flush at the top; alternate months drift at half speed; still under Reduce Motion), then "2026 · 420 photos" (the newest month adds "tap the month to jump"; tapping the word opens the jump list). The month's first two rows are a **hero block**: a 2×2 live tile with the other tiles beside it, on the leading side in even months and the trailing side in odd ones (a month too small to fill the tiles beside it always leads), with a dark chip (star + the month's count). The hero crossfades (0.8 s, every 3 s) through up to 3 of the month's photos, only while on screen and not scrolling, and at most the two heroes nearest the screen's center move at once. Under Reduce Motion it shows its first photo. VoiceOver: "Highlights of March 2024, 3 photos"; activating opens the Viewer at the photo on show. The hero's first photo is not repeated in the rest of the month.
  - Days: 3 columns (6 on iPad) with day headers and place names.
  - Zoom anchors on the asset under the pinch center.
  - Light haptic at each change of level and at month boundaries while scrubbing.
- **Right-edge scrubber (All photos and Trash):** hidden at rest; it fades in while the grid scrolls and out 1.5 s after the last scroll or drag (always shown with VoiceOver). A slim thumb on the trailing edge; drag it to move through time (track spaced by photo count). A glass lens beside the finger shows the month and year ("Mar 2024") at every zoom level, with year labels along the track and a selection tick per month. VoiceOver: adjustable "Timeline scrubber", value "March 2024". (Left-edge year tabs were tried and removed: on a long library they were too short to read.)
- **Tiles:** thumbhash placeholders, then thumbnails. Badges: video duration, Live Photo, favorite, stack count.
- **Select mode** (restyled `Select`):
  - Tap or drag across tiles to select.
  - Select all within a section.
  - Bottom glass bar with share, size estimate and **Delete**.
  - Confirmation: **Move to Trash** (default, "restore within 30 days") or **Delete permanently** (`force: true`, with a second confirmation).
  - Undo toast after moving to Trash (calls restore).
- **Trash** (sidebar on iPad; on iPhone, the account menu → Trash): grid of trashed assets with Restore selected, Restore all and Empty Trash (confirmation).
- **iPad:** column counts 24/10/6, inspector for the selected asset, keyboard shortcuts.
- **Data:** `/timeline/buckets` and `/timeline/bucket`, which return columnar arrays (see §7 caveat); `DELETE /assets`; trash endpoints.
- **Acceptance:**
  - Smooth 120 fps scroll through 50k+ assets with lazy bucket loading.
  - Pinch zoom keeps the anchor asset in place.
  - Delete, restore and empty work and the grid updates immediately (optimistic, rolled back on error).

### 5.9 Viewer — `PhotoFrame` (5A) with gestures from `Photo` (5)
- **Ambient:** a blurred copy of the photo glows behind the viewer and breathes; the accent re-tints.
- **"The frame opens":** opening from a face crop (People, faces row, long-press) starts with a **tight mask on the face** that opens to the full photo while the face stays still. It closes back to the crop. Opening from a grid uses a matched-geometry zoom from the tile.
- **"Missing weekend" strip:** the filmstrip at the bottom.
  - Neighbors seconds apart touch edge to edge.
  - A capture gap of more than 6 h opens a **band** whose width grows with the gap, capped at 150 pt, labeled with the dates ("Fri → Mon · 3 days").
  - Crossing a band takes the same swipe distance whatever the gap.
- **Top glass bar:** close (chevron down), date and time with place and type ("Lisbon · Live Photo"), and a "More" menu (favorite, share, download original, info).
- **Bottom:** a details peek card with a mini map, place and camera line ("iPhone 17 Pro · 24 mm ƒ1.8 · 1/250 · HEIC"), and actions **Favorite · Share · Delete** (glass confirmation: Move to Trash).
- **Gestures:**
  - Swipe **up**: full details sheet with EXIF, people (faces), map and file info.
  - Swipe **down**: close.
  - Swipe **left/right**: next/previous.
  - Pinch: zoom to full resolution (load `size=fullsize` or the original).
  - **Long-press a face**: tag "Maya over time →", which opens 5.4 with that person.
- **Asset types:**
  - Video: inline controls (play/pause, scrubber, mute) using `/video/playback`. Auto-play muted only when Reduce Motion is off.
  - Live Photo: press and hold to play the motion video (`livePhotoVideoId`).
  - RAW: show the server preview, with a "RAW" chip.
  - Stack: a "1 of N" chip; swipe up on the chip to browse the stack.
  - Panorama: flat, with horizontal pan.
- **iPad:** the photo in the content area, details in the `.inspector`, the missing-weekend strip along the bottom, arrow keys to move, ⌫ to delete.
- **Acceptance:**
  - Opening is under 150 ms to the preview image, with the full-size image loaded progressively.
  - The frame-opens transition holds the face still.
  - Gap bands match the capture gaps.

### 5.10 Echoes — `EchoesRadioView`

[The Echoes spec](spells/echoes.md) defines the sound finder, tile, radio, and accessibility behavior.

- **Sound finder:** after Home settles with a complete library, the first round listens to up to 40 recordings and
  later openings listen to up to eight each. Downloads use Wi-Fi by default. Settings → Echoes allows cellular
  data, and Low Data Mode always pauses discovery. Clips and listening history stay on the device.
- **Home:** ten playable sounds unlock the spell. Until then, Hold to arrange shows “Still listening for sounds.”
  Bento tunes silently once each app opening and opens the radio on the sound shown.
- **Radio:** the photo fills the screen above a dial marked in years, with a station for each chosen sound.
  Listen starts playback. The dial moves to the next station when a clip finishes. The back orb, Listen or Next
  sound, and All photos sit along the bottom. The photo opens its recording in the Viewer.

---

## 6. Global gestures and shared components
- **TimeSlider** (People, Places, One impossible day, All photos scrubber): density bars, knob, play, labels, **magnifier** (vertical distance sets the scale), and haptics. One component, configured per screen.
- **One continuous pinch:** years → months → days → photo in All photos, and photo → zoom in the Viewer.
- **Pull down** on Home opens Search.
- **Long-press a face** anywhere opens People over time for that person.
- **Glass bottom bar:** the section switcher plus the search pill.
- Chips, pleats (iPad Home), glass card, ambient background, and the thumbhash image view.

---

## 7. Data and API (Immich **3.4.2**)

**Before writing DTOs, verify every endpoint and field against the 3.4.2 OpenAPI spec:**
`https://raw.githubusercontent.com/immich-app/immich/v3.4.2/open-api/immich-openapi-specs.json`.
The list below was read from the `main` branch (4.0.0-rc.0) on 2026-12-10 and may differ. Generate DTOs by hand from the 3.4.2 file; don't guess.

- **Auth:** header `x-api-key: <key>` on every request, including image, video and HLS requests. For `AVURLAsset`, pass the header in the asset options (`"AVURLAssetHTTPHeaderFieldsKey"`) or use an `AVAssetResourceLoaderDelegate`.
- **Endpoints**, all under `/api`:

| Need | Method + path | Notes |
|---|---|---|
| Ping / version | GET `/server/ping`, GET `/server/version` | version {major, minor, patch} |
| Features | GET `/server/features` (deprecated → `/public/config`) | smartSearch, ocr, map, facialRecognition, trash flags; hide features that are off |
| Me | GET `/users/me` | validates the key |
| Timeline buckets | GET `/timeline/buckets` | `visibility=timeline`, `withStacked`, `personId`, `isTrashed`; returns [{timeBucket, count}] |
| Bucket assets | GET `/timeline/bucket?timeBucket=…` | **columnar** arrays: id, fileCreatedAt, localOffsetHours, isImage, ratio, duration, livePhotoVideoId, isFavorite, thumbhash, city, country, latitude, longitude, stack… **Marked internal** — wrap in one adapter |
| Asset detail | GET `/assets/{id}` | type, localDateTime, exifInfo (city, country, lat/long, make, model, lensModel, fNumber, exposureTime, iso, focalLength, fileSizeInByte), people, livePhotoVideoId, stack, isFavorite, originalFileName, width/height |
| Faces | GET `/faces?id=<assetId>` | boundingBoxX1/X2/Y1/Y2, imageWidth/Height, person |
| Thumbnail | GET `/assets/{id}/thumbnail?size=thumbnail\|preview\|fullsize` | check that `fullsize` exists in 3.4.2 |
| Original | GET `/assets/{id}/original` | download / pinch to full resolution |
| Video | GET `/assets/{id}/video/playback` | HLS (`/video/stream/main.m3u8`) is optional; check 3.4.2 |
| Delete | DELETE `/assets` body `{ids, force}` | force=false moves to Trash |
| Favorite | PATCH `/assets` body `{ids, isFavorite}` | |
| Trash | POST `/trash/restore`, POST `/trash/restore/assets` `{ids}`, POST `/trash/empty` | trashed list: timeline with `isTrashed=true` |
| Smart search | POST `/search/smart` | query, size, cursor or page, filters (personIds, city, country, takenAfter/Before, type) — check filter shape in 3.4.2 |
| Metadata search | POST `/search/metadata` | originalFileName, description, `ocr`, personIds, city, takenAfter/Before, order; paged |
| Suggestions | GET `/search/suggestions?type=city\|country\|…` | for chip parsing |
| People | GET `/people` (page, size, withHidden=false), GET `/people/{id}/thumbnail`, GET `/people/{id}/statistics` | birthDate, name |
| Map | GET `/map/markers` (fileCreatedAfter/Before) | id, lat, lon, city, country, state |
| Reverse geocode | GET `/map/reverse-geocode?lat&lon` | footprint labels in 4A |

- **Caching:**
  - Thumbnails: memory (`NSCache`, about 300 MB) plus disk (about 2 GB, LRU) keyed by `assetId + size`.
  - Bucket JSON: disk, keyed by bucket and the server's `updatedAt`; refresh on foreground.
  - People and map markers: cached and refreshed hourly.
- **Prefetch:** thumbnails for ±2 screens of grid; the preview for the next and previous assets in the Viewer.
- **Concurrency:** one `ImmichClient` actor, at most 6 parallel image requests, and requests cancelled when a cell disappears.

---

## 8. Derived logic (on the client)
- **Home location:** the most frequent ~1 km grid cell among assets taken 20:00–08:00 local time over the last 2 years. Store it; let the user override it in Settings.
- **Trips:** added by you; suggestions follow `docs/spells/last-trip.md`. Label with "Mon d–d, yyyy · N days".
- **Ages:** age at `localDateTime` minus `birthDate`, shown as years, or months when under 2.
- **Local clock:** use `localDateTime` (wall-clock time at capture) for One impossible day and day grouping, never UTC.
- **Gap bands:** if the gap between neighbors is more than 6 h, band width = min(150, 24 + 30·log2(gap in hours / 6)) pt.
- **Face alignment:** crop the face box (+40%), then use Vision landmarks to rotate and scale so the eyes sit on a fixed line. Cache aligned crops on disk.
- **Together / Any:** fetch the asset IDs for each person once (paged, cached), then intersect or union on the client.

---

## 9. Quality bars
- **Performance:**
  - Scrolling at 120 fps on ProMotion, with no main-thread decoding: images are decoded off-main with `prepareForDisplay`.
  - Memory under 400 MB in the grid.
- **Accessibility:**
  - VoiceOver labels on every tile ("Photo, Dec 8, Sintra", "Video 0:42") and every control.
  - Dynamic Type for all text outside photos.
  - Reduce Motion as in §3; Reduce Transparency switches glass to solid `#1C1C1E`.
- **Errors:** an offline banner, retry on failure, and a 401 sends the user back to Connect with the stored URL filled in.
- **Privacy:** the API key lives only in the Keychain. No analytics. Optional iCloud sync stores trips and hidden
  suggestions, your chosen home location, the Home arrangement and legacy key names. Photos and videos
  stay on your Immich server. Trusted certificates and caches stay on this device.

---

## 10. Build order — one task per session

Commit after each task, report, and stop. Each task's acceptance criteria are in its screen section.

0. **Project hygiene:** confirm the project opens and builds, raise Swift to 6, set up the folders from §2, `git init`, and add a `.gitignore`.
1. **API client and Connect:** `ImmichClient`, DTOs checked against the 3.4.2 spec, Keychain storage, trust for self-signed certificates, the Connect screen. Unit tests decode sample JSON.
2. **Design system:** Tokens, Glass, AmbientBackground (drifting blobs plus accent extraction), motion helpers, Reduce Motion handling, Thumbhash, ImagePipeline.
3. **All photos (5.8) grid:** timeline buckets, the columnar adapter, lazy loading, three zoom levels plus pinch, scrubber.
4. **Viewer (5.9) basics:** photo, video, Live Photo and RAW display; swipe up/down/left/right; details sheet; favorite.
5. **Delete:** Select mode, delete confirmation, undo, Trash screen (restore and empty).
6. **Search (5.3):** smart, filename, description and text modes; chip parsing; bloom results.
7. **Home (5.2):** fanned hero, This week row, spell deck (built later, see `spells-plan.md`), pull down to search, bottom bar (now the dial).
8. **TimeSlider + magnifier** (shared component) with haptics.
9. **People over time (5.4):** picker, eye-aligned time-lapse, Together/Any.
10. **Places + time (5.5):** map, home detection, your trips, route drawing, year slider, region visits.
11. **One impossible day (5.7).**
12. **Viewer signature motion:** frame opens, missing-weekend strip, long-press a face.
13. **Tip the map (5.6).**
14. **Echoes (5.10).**
15. **iPad pass:** split view, sidebar, inspector, keyboard shortcuts, pointer, iPad layouts from §4 for every screen, both iPad Home hero variants (`HomeHeroStyle`).
16. **Polish:** accessibility audit, Reduce Motion/Transparency, performance profiling with Instruments, error states.

---

## 11. Open questions (decide before the related task)
- ~~Q1 — iPad Home~~ **Decided:** build both (pleats and fan) behind `HomeHeroStyle`; the user picks after trying them (§5.2).
- ~~Q2 — iPad People~~ **Decided:** mirror the iPhone design, using the iPad two-panel layout (§5.4).
- **Q3 — Echoes entry point (decided 2026-12-23):** open Echoes from its Home spell or the iPad sidebar after ten playable sounds are found. The Developer list can open a preview earlier.
- **Q4 — Echoes labels (decided 2026-12-23):** on-device sound recognition names each sound. The radio shows its name, date, and city when available. Older versions can still read their saved and synced key names.
- ~~Q5 (Task 1)~~ **Checked against the v3.4.2 OpenAPI file (2026-12-10):** `size=fullsize` exists (`AssetMediaSize`: original, fullsize, preview, thumbnail). HLS exists (`/assets/{id}/video/stream/main.m3u8`) but isn't used; playback uses `/video/playback`. Search changed in v3.2: `/search/smart` and `/search/metadata` take a nested `filter` (`SearchFilter`, for example `personIds: {all|any}`, `city: {eq}`, `takenAt: {gte, lt}`, `ocr: {matches}`, `originalFileName: {like}`); the flat fields are deprecated. Smart search in the new shape has **no cursor** (only `size` ≤ 1000), so the app pages by growing `size`; metadata search pages with `cursor`. Favorite is `PUT /assets` (not PATCH). Bucket `duration` is integer milliseconds.
