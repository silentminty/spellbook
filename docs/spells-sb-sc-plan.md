# Spells layouts SB (Spellbook) and SC (Today's reading)

Owner request 2026-12-21: add SB and SC as more choices in Hold to arrange's layout switch (today: Bento · Sky).
Built while the owner was away; defaults below were picked without asking (owner reviews on the phone).
One task per session, in order. Each task ends with: build check, unit tests, install on the owner's phone, code notes, commit on `v1` (only its own files), report, stop.

## Design source (match these exactly)

Canvas https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e, row "Spells v2 — how Home shows them":
- **SB · Spellbook**: `project/HomeSpellsBook.dc.html`
- **SC · Today's reading**: `project/HomeSpellsTarot.dc.html`

Mockup counts and place names (14 countries, PORTUGAL…) are sample text: use real data or neutral text, never made-up
counts. Lesson from the Sky layout: it was built from prose and didn't look like the mockup. Use the mockup's own
numbers (sizes, colors, angles, fonts) listed below; the reviewer renders a snapshot and compares.

## Hard rules (all tasks)

- Performance: no `TimelineView` / per-frame redraws, no blur or material per item. Loop motion only with system-run
  animations (state flip + `repeatForever`, like `StandInLoop` / `SkyLoop`); static art drawn once. Only the chosen
  layout is built.
- Same visibility, saved order, hero rule (`SpellBento.todaysSpell`), casting (`SpellCaster` / `\.castSpell`),
  long press → Arrange, deck header + hint line, Reduce Motion (all motion off), VoiceOver, 44 pt targets.
- No new endpoints or API-key permissions.

## Decisions (defaults, 2026-12-21)

- Switch becomes four options: **Bento · Sky · Book · Reading** (same glass control; still miniatures).
- Shared "lore" per spell in one place: ordinal word ("The first spell"…, by saved position), a one-sentence blurb,
  two ink colors (tab / card gradient) and an emblem (SF Symbol). Book tabs and Reading cards use these.
- **Book:** opens at today's spell's page. One spell per page in saved order. Swipe left/right turns the page
  (a page-turn: the page rotates about its leading edge with perspective, system-animated; crossfade under Reduce
  Motion). Tap a tab to jump. Tap the page to cast. Header hint: "Page N of M".
- **Reading:** three cards drawn for today: today's spell in the middle (raised, glowing, gentle bob), plus two more
  picked by a daily rotation over the rest (stable within a day, changes the next day). Below: the face-down deck of
  the remaining spells. Tap the deck → the top card flips face up just below it (castable); each tap draws the next
  one, cycling. Tap a drawn card → cast.

## Tasks

### Task 1: Rules and lore (pure logic + tests), no UI — DONE (893e264)
- `SpellLayoutStyle` gains `book`, `reading` (titles "Book", "Reading"); unknown values still → `bento`.
- `SpellReading` (pure, `Derive/`): `draw(visible:hero:today:) -> (cards: [SpellID] (≤3, hero in the middle when
  present), rest: [SpellID])`, daily-stable; tests: hero in the middle, three distinct, fewer than three visible,
  same within a day, changes next day, rest = visible minus cards in saved order.
- `SpellLore` (one file): `ordinal(_ index:)` ("The first spell" … "The thirteenth spell"), `blurb(_:)`,
  `inks(_:) -> (UInt32, UInt32)`, `emblem(_:)` for all 13 spells. Tab/card colors from the mockups where given
  (Years ago today #6b3f4f→#c46a4f, Silver #59616b→#d8dde2, Passport #a83a4a→#ff8a8a, Golden hour #a8466a→#ff9a5a,
  People #283c52→#5a7d99, Live portraits #7a5520→#f3d48a); pick the rest in the same spirit. Tests: every spell
  has lore.
- The Arrange switch lists only layouts that have a view (keep Bento · Sky until Tasks 2–3 add theirs).

### Task 2: Book layout — DONE (12f78e2 + mockup fixes ac7c084)
Mockup numbers (390 pt wide frame): cover 318×528 at (24,124), radius 10/20/20/10, gradient 150° #4a2235 → #2a1220
→ #1a0a14, inset gold hairline rgba(214,170,90,.35), shadow 0 30 60 black .6. Page block (parchment edges)
#d9cfb8 with stacked edge lines #bfb39a/#b3a78f. Page 306×516 at (30,130), radius 4/12/12/4, gradient 90° #15121d →
#1e1a29 6% → #1b1726, inner gutter shadow; inner border inset 12 pt rgba(214,170,90,.45) radius 6. Text block at
left 30, top 34: ordinal 13 pt semibold #d6aa5a, title 34 pt heavy tracking −0.8, blurb 15 pt 80% white. Art area
below (about 288×200): the spell's own bento card at `.large` size, clipped to radius 14, no extra glass. Footer at
bottom 30: the spell's subtitle (`SpellSubtitle`) 13 pt semibold 70%. Page curl at bottom-trailing: 46 pt triangle
(gradient #e9e0cb → #b9ad94, shadow), grows to 60 pt now and then (system animation). Gold ribbon 16 pt wide down the
page near the trailing third (gradient #8a6a2a → #e6c070 → #8a6a2a, notched end), swaying ±2° over 6 s.
Tabs on the trailing edge, outside the book: 24×44 pt, radius 0/8/8/0, gradient of the spell's inks; current tab
36 pt wide with a soft glow of its light ink; 6 pt gaps; scrolls if more than fit (44 pt targets). Under the book:
previous / current / next names (15 pt; neighbors 55% semibold, current heavy) and the hint "Swipe to turn · Hold
to arrange" (13 pt, 70%). Book is centered, max width 390 on iPad. VoiceOver: the page is one button "<title>:
<blurb>. Page N of M" with adjustable actions for next/previous page; tabs are buttons named after their spell.

### Task 3: Reading layout — DONE (7988ae2 + fan fix 0645a25)
Mockup numbers: three cards 108×180, 3 pt gold frame (gradient 145° #f3d48a, #a8792e 45%, #e6c070 70%, #7a5520),
radius 12, inner radius 9 with 8 pt padding, art area (radius 6) above the name (13 pt heavy, centered). Left card
rotated −9° at (26,152), right +9° at (256,152), middle at (141,128) raised, shadow 0 20 40 black .65 plus a gold glow
rgba(243,212,138,.35), bobbing 8 pt over 5 s. Card art: the spell's inks as a gradient with its emblem (Silver: the
silver heart). Title "Drawn for Dec 21" (date of today, 20 pt heavy) and "The three spells with the most to say
today." (14 pt, 75%) centered under the cards. Deck: face-down cards 72×116, 2 pt gold frame, back radial #2c2466 →
#120e2a, fanned from −36° to +36° in 8° steps about a point well below (transform-origin 50% 230%), top card shows a
gold twinkling sparkle. Caption "<N> more · tap to draw · hold to arrange" (14 pt semibold, 78%). Drawn card: flips
face up (rotation3DEffect, system animation; fade under Reduce Motion) just below the deck, same face as the three.
VoiceOver: each face-up card is a button "<name>" (middle: "Today's spell, <name>"); the deck is a button "<N> more
spells. Draw one". Fewer than 4 visible spells: no deck.
- Extra mockup numbers (read from the mockup 2026-12-21; frame y below is relative to the middle card's top, mockup y 128):
  - Header: "Today's reading" on the Spells title line (14 pt semibold 70%), the same way the Book shows "Page N of M"
    (see `header(hint:page:)` in `SpellDeck.swift`).
  - Card face inside the frame: linear 170° from a dark tint of the spell's ink to near black (mockup: #2a1a24→#120a10,
    #2b1d4a→#120a1c, #262a31→#0d0f12); 8 pt padding, 8 pt gap between art and name; name line-height 1.1.
  - Side cards: y 24, shadow 0 16 30 black .6, z under the middle card. Middle: y 0, zIndex above.
  - Title block: centered, top y 240, 4 pt between the two lines; title tracking −0.3.
  - Deck area: top y 342, height 240. Back cards 72×116 at x 159 (centered in 390), top 40 inside the area, rotated
    −36°…+28° in 8° steps about (50%, 230%); top card +36° and lifted to top 22, back radial #3a2f8a→#120e2a 70%,
    sparkle 26 pt four-point star #f3d48a twinkling (scale .8↔1.15, opacity .7↔1, 2.4 s). Back cards: frame gradient
    145° #f3d48a→#7a5520, radius 9 (inner 7), shadow 0 8 16 black .5. Caption at area y 216, centered.
  - Background glows are the Home's existing ones: don't add new blurred glows.
- Docs (end of this task): `docs/v1-spec.md` §5.2 (four layouts); code notes `HomeScreen` and `Spells`.
