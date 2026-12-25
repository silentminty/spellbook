# Spell: Years ago today

Defined 2026-12-21. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## What it means

Photos and videos taken on **today's month and day in an earlier year**, grouped by year. It's a look back at
one calendar day across your whole library.

## Rules

- **Exact day only.** A photo counts when its month and day match today's. There's no "nearby days"
  fallback: on a day with no matches the spell hides (Spin covers surprises). *(2026-12-21)*
- **Which date:** the photo's local wall-clock date, where it was taken (`LocalClock`), not the phone's time
  zone.
- **Earlier years only:** any year before this one, including last year. *(2026-12-25)* Opened from the photo page, the page
  is about that photo's date, and then this year's photos are on it too ("This year").
- **Feb 29:** in a non-leap year, Feb 28 also shows Feb 29 photos. *(2026-12-21)*
- **What counts:** photos, videos and Live Photos. Trashed assets never count.
- **No cap:** a day with hundreds of photos shows them all. Only the card summarizes with counts.
  *(2026-12-21)*
- **On-device:** computed from the whole-library index the app already loads. Immich's own memories ("On this
  day") are not used. *(2026-12-21)*

## Wording

- One year back: **"Last year"**. Further back: **"N years ago"**. *(2026-12-21)*
- Card subtitle: "4 years · 38 photos".

## Icon

- SF Symbol **`clock.arrow.circlepath`** (`SpellLore.emblem(.yearsAgoToday)`). *(2026-12-21)* It is the spell's
  icon everywhere: the Home card (before the date line), the Book page and Arrange, and the back orb of a page
  opened from the spell (e.g. All photos from the Timeline orb), which leads back to the Years ago today page.

## Home card

- Shown only when there are matches. When visible, it's today's spell (the hero).
- The spell's icon (see Icon) sits before the date line. *(2026-12-21)*
- A fan of up to 3 cards, one per year, each with a year chip, laid out like a timeline: the front year in the
  middle (the newest at first), the next older year peeking out on the left and the next newer year on the right.
  *(2026-12-21)*
- **Swipe the fan** sideways to move through **all** matching years, like a carousel. Back in time is to the left:
  a finger moving right pulls the older year in from the left, moving left pulls the newer year in from the right.
  It stops at the newest and the oldest year (no looping). The front card's year chip and
  "Last year" / "N years ago" line follow. The motion and tilt match the photo fan at the top of Home. A tap opens
  the page scrolled to the front card's year. Covers load as each year comes to the front (favorite or newest
  first, swapped in place when the people answer arrives). *(2026-12-21)*
  - Bento only. In Book, a sideways swipe turns the page, so the fan stays still there (tap still works).
  - The swipe starts only when the finger moves more sideways than vertically, so scrolling and holding to arrange
    keep working.
  - VoiceOver: the card is adjustable (swipe up or down to change year). Reduce Motion: crossfade.
- **Cover photo per year,** in this order *(2026-12-21)*:
  1. a favorite from that day (newest favorite first);
  2. a photo with a person in it, named people before unnamed;
  3. the newest photo of that day.
- **Finding people:** Immich's `POST /search/metadata`, with a taken-date filter around that day and
  `withPeople: true`, returns each asset's people (Immich 3.4.2; needs `asset.read`, which the app already
  requires, so no new permission). The search window is widened by a day on each side, and the results are
  filtered on the device by local date, because the server compares UTC instants. Only the years on screen
  are asked, and the answers are cached per day. With no network the rule falls back to 1 then 3.

## Tap: the "years ago today" page

A tap opens its own page instead of the Viewer. *(2026-12-21)*

- **Look:** the All photos mosaic style. The title is the date in the thin lowercase display style ("december
  21"), with "6 years · 112 photos" under it.
- **One section per year, newest year first.** Each has a big thin year number, a small line ("Last year" /
  "3 years ago"), the year's cover photo (rule above) as a 2×2 hero, then tiles. Within a year, photos run
  **oldest first**, so the day reads from morning to night.
- **One zoom level, no pinch:** 3 columns on iPhone, 6 on iPad. Same page on iPad, wider. *(2026-12-21)*
- **Tap a tile:** the Viewer opens on that photo over the whole page (every year, in page order), so swiping
  carries on into the next year.
- **Select, share and delete** work as in All photos.
- **Bottom bar (iPhone),** like All photos *(2026-12-21)*:
  - leading: the **back** orb: it wears the icon of the page underneath (the house here, since this page sits on
    Home) and goes back one page *(2026-12-21)*;
  - middle: **Jump** orb *(moved from the trailing side 2026-12-24)*, opening a years-only jump list (one row per year: year, count and a color strip
    from that day's photos; tap to scroll there);
  - trailing: a **Timeline** orb in place of Search. It opens All photos at the Days level, scrolled to this
    month and day in the year at the top of the page, so you can look at the days around it. If that date has
    no photos, it opens the closest day with photos, favoring the newer day when both are equally close.
    All photos opens as a page on top of this one *(2026-12-21)*: swiping back returns here, and so does its
    back orb, which wears this spell's icon. While pushed, All photos draws its own bottom orbs (back; Jump and
    Search on the trailing side), since the bottom bar hides on pushed pages. The Timeline orb wears All photos'
    icon (`photo.on.rectangle`), since that is where it leads. *(2026-12-21)*

## Accessibility

- VoiceOver: each year header reads "2023, 3 years ago, 18 photos". The cover hero is labeled like any tile.
- Reduce Motion: the page opens with a crossfade, and there's no hero motion.
- Orbs and tiles keep 44 pt touch targets.

## Decided later

- Jump orb and its years-only jump list: built for now; the owner may remove them after trying the page.
  *(2026-12-21)*
