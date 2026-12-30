# Spell: Palette

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-21. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## Name

- **"Palette"** on the card, Book page and Arrange; the page title reads "2026 palette". It was "Color of your
  year". *(2026-12-21)*
- The code id stays `colorOfYear` / `color-of-year`, so saved spell order and hidden spells carry over.

**See also** `gallery-wall.md` (2026-12-23): the gallery wall as a second view, on iPad only for now.

## What it means

This year's photos as a **paint-store fan deck**: one chip per month, painted with the colors of one standout
photo from that month, plus a label chip with the year in numbers. Each color leads back to a real moment.

## As built before this spec

For reference; the rules below replace it.

- Card: 12 bars, January to December, each a 2–3 color gradient averaged from up to 16 thumbhashes of that month
  (`MonthColors`). Empty months are faint.
- Tap a bar: All photos at that month. Tap elsewhere: the newest month with photos. No page of its own.

## Rules

- **This year only.** The spell always shows the current calendar year by the photo's local wall-clock date
  (`LocalClock`). Home never shows an earlier year, not even in January. *(2026-12-21)*
- **Shows when** this year has at least one photo. Until the first photo of the new year, the spell is hidden
  from Home, and the tray of spells to add shows it dimmed with "Needs a photo from this year". It never falls back to last
  year. *(2026-12-21)*
- **What counts:** photos, videos and Live Photos. Trashed assets never count.
- **On-device:** everything (colors, stats) comes from the whole-library index the app already loads. No new
  endpoints or API-key permissions. Immich has no per-year statistics, so the app computes them. *(2026-12-21)*

## A month's color: one standout photo

An average of a month's photos means nothing; the color comes from **one photo** instead. *(2026-12-21)*

- **Standout photo,** in this order: the month's most colorful favorite; otherwise the most colorful photo of the
  month's busiest day. "Most colorful" means the least grey thumbhash (`Palette.greyness`); ties go to the newer
  photo. Photos without a thumbhash are skipped; if none has one, the newest photo is the standout.
- **Colors:** the 3 main colors of the standout's thumbhash (the ambient palette code), **as they are**: a grey
  photo gives grey colors. The curated stand-in palettes Home's ambient glow uses for grey photos are not used here.
  If no photo in the month has a thumbhash, the chip is a neutral warm grey.
- The averaged `MonthColors` stays for All photos; this spell no longer uses it.

## Tap: the palette page

A tap opens its own page (pushed; the back orb leads back to Home and wears the house). Direction **C · Paint
chips** picked over A · Poster and B · Ring; C2 (color from one photo) and C3 (label chip) added. *(2026-12-21)*

- **Title:** "2026 palette" in the thin display style, with "4,012 photos" under it, followed by the year's
  "first" when there is one (see Stats).
- **Fan deck:** 13 chips fanned from a pivot: January to December left to right, then the **label chip**. A month
  chip shows its 3 colors, with the month ("JUL") on a paper strip at the bottom. Tap a chip to pull it out of the
  fan (it lifts; the others dim).
- **Opens on** the current month's chip.
- **Pulled-out month** *(2026-12-21)*:
  - The chip's top **develops into the standout photo** (the colors crossfade into the photo's thumbnail).
  - Below the fan: the month name, a stats line ("688 photos · 31 favorites · Lisbon, Sintra"), a source line
    ("Colors from a favorite · Jul 14, Lisbon" / "Colors from Jul 14, the busiest day") and a strip of 5 photos:
    the standout, then 4 spread across the month. No swatches or hex codes: the chip already shows the colors.
    *(swatches removed 2026-12-21)*
  - Tapping a photo opens the Viewer over the month's photos.
  - Colors have **no names**. *(2026-12-21)*
- **Every month chip is always there,** so the deck keeps its shape all year and gets painted in month by month
  *(2026-12-21)*:
  - **January:** one painted chip, eleven unpainted.
  - **Months still ahead:** unpainted paper chips (cream, no color, month label only). They can't be pulled out.
  - **A past month with no photos:** the same unpainted chip, but it can be pulled out: "Unpainted · No photos in
    April", with no photo strip. It never borrows a neighbor's color.
- **Label chip** (last in the fan; cream, the year written up its length, "PALETTE" at the bottom): pulled out,
  it shows "2026 in numbers" (see Stats). *(2026-12-21)*
- **Year arrows** (bottom middle on iPhone *(2026-12-24)*, top right on iPad; "‹ 2026 ›" in a glass capsule; replaced the year menu 2026-12-21): left steps to the
  next older year with photos, right to the next newer one; an arrow dims at either end. For browsing only; Home still
  shows only this year. VoiceOver: one adjustable "Year" element. A past year opens on its December chip (or its last month with photos). *(2026-12-21)*
- **All photos orb** (bottom right): opens the month being looked at; with the label chip pulled out, the year's newest
  month with photos. It replaced the "Open July" button. *(2026-12-24)*
- **Share** (top right *(2026-12-24)*): shares an image of the page's title, the fan and the year in numbers.

## Stats

All computed on the device from the library index for the page's year. *(2026-12-21)*

- **Year in numbers** (label chip, 6 tiles): photos and videos; videos and their total length ("318 · 2 h 14 m");
  favorites; cities · countries; busiest day ("Jul 14 · 212"); longest streak of days in a row with photos.
- **The year's first** (line under the title): the first country photographed for the first time this year
  ("First time in Portugal"), if any; otherwise the change in count against the same span of last year
  ("+18% vs 2025"); otherwise nothing.
- **Month line:** photos, favorites, and the month's top 2 cities by count.
- Cities and countries come from each photo's `city` / `country`; photos without them don't count there.
- Top people are left out: the index doesn't record who is in each photo.

## Home card

- **A small fan of chips that matches the page** (the 12-bar ribbon is gone). Same colors and chip look as the
  page: the 12 month chips (no label chip on the card), unpainted chips for empty and ahead months, the current
  month's chip lifted a little. *(2026-12-21)*
- **Fans out when it loads:** the chips start stacked and spread into the fan, once each time Home appears (not on
  every scroll), with a light spring. Under Reduce Motion it appears already fanned. *(2026-12-21)*
- **Usual size: small** (was wide), since a fan is about as tall as it is wide. Large when it is today's spell.
  *(2026-12-21)*
- **Sizes:** small: the fan above the title and subtitle; large: the fan centered and bigger, title and subtitle
  below; wide (only when the bento stretches a lone small tile): title and subtitle on the leading side, the fan
  on the trailing side.
- **Icon and line** *(2026-12-22)*: on the Bento card the spell's emblem (`paintpalette.fill`) leads a line above
  the title, like Years ago today's card. The line is this year's count ("1,284 photos"). The Book page keeps title then year (or "Since Mar") for now. A tap opens the page on the current month. The Book page, Sky star and
  Arrange preview use the same fan art.

## Accessibility

- Each chip is a button: "July, 688 photos", "April, no photos", "December, not yet", "2026 in numbers".
  Unpainted future chips are not buttons.
- Reduce Motion: the fan appears without fanning out; pulling a chip out and the photo developing crossfade.
- Chips, orbs and the year arrows keep 44 pt touch targets.

## iPad

Same page, made for the bigger screen. Panel painted in the month's colors picked over a plain one. *(2026-12-30)*

- **A bigger fan.** It grows with the page, as one with its lettering; the pulled-out chip shows a sharper photo.
- **All of the month's photos,** in place of the strip of 5: a grid of squares, the standout first and twice as large,
  then newest to oldest. A photo opens the Viewer over the month.
- **Wide pages** (at least 800 pt, and wider than tall): the photos are in a panel on the right, 400 pt wide and full height. It is
  always there and follows the pulled-out chip; it scrolls by itself. The fan and the bottom buttons keep to the left.
- **Tall pages and narrow windows:** the panel starts below the fan and runs to the bottom of the screen; the whole page scrolls.
- **The panel's paint:** the month's three colors, faint, over a dark ground. An empty month has only the dark ground.
- **Label chip:** the year in numbers, then "The photos behind the colors": each painted month's standout, tagged with its month.
- **Keyboard:** left and right arrows walk the chips, skipping the months still ahead.
- The Wall is unchanged.
