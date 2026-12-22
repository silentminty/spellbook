# Spells sky (SE): second layout, picked in Hold to arrange

Approved 2026-12-21. Hold to arrange lets the owner pick how Home shows spells: **Bento** (SD, built in
`docs/spells-bento-plan.md`) or **Sky** (SE). Do **one task per session**, in order. Each task ends with: build check,
unit tests, install on the owner's phone, update the code notes it touches, commit on `v1`, report,
stop. No simulator screenshots or visual checks: the owner tests on the phone.

Start after bento Task 5 (stand-in spells) is in: the sky shows all 13 spells.

## Design source

- Canvas: https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e, artboard **SE · Spells: sky of stars**
  (`project/HomeSpellsSky.dc.html`). Its header hint "Bright ones have news" and its counts are mockup text: use
  the rules below instead.
- Arrange screen: `project/SpellArrange.dc.html` (as built in `SpellArrangeView`).

## Decisions (owner, 2026-12-21)

- **Switch:** a two-option glass control **Bento · Sky** at the top of Hold to arrange, with a small live preview
  of the chosen layout. Saved; Home redraws when Arrange closes. Default: Bento.
- **Brightness:** today's spell (same hero rule as the bento, `SpellBento.todaysSpell`) is the biggest star with a
  glowing halo and a one-line subtitle. The next 4 visible spells in saved order are medium and bright with names;
  the rest are small and dim with names. (A later "has news" signal may raise a star; not now.)
- **Area:** only the spells section turns into sky. Home above (header, fan, day row) is unchanged; below the fold
  the spells area fades into a deep navy sky with faint background stars and dashed constellation lines.

## What doesn't change

- Visibility (available and not hidden), saved order, hidden spells, availability rules, "nothing until
  `LibraryIndex` is ready", the deck header and the "More appear as…" line. Long press anywhere on the sky opens
  Arrange. No new endpoints or API-key permissions.

## Tasks

### Task 1: Sky rules (pure logic + tests) — **done** (cfe0cee)
- `SpellLayoutStyle` (`bento`, `sky`) stored by `SpellPreferences` (new key, default `bento`, unknown value →
  `bento`).
- New pure `nonisolated` `SpellSky` (in `Derive/`, no SwiftUI): given the visible spells in order, the hero and the
  sky width, returns each star's position (points), magnitude (`hero`, `bright`, `dim`) and the sky's height, plus
  the constellation lines (pairs of spells).
  - Placement: rows down the sky, 2–3 stars per row on iPhone width (more on iPad), each star jittered inside its
    cell by an offset seeded from its `SpellID` raw value (stable across launches and days, not random per run).
    Hero in the first row. Star + label boxes never overlap and stay inside the width; labels may be ~120 pt wide.
  - Lines: join each star to the next in saved order within small groups (3–4 stars), like the artboard's dashed
    constellations; no line crosses a label box if avoidable (best effort, not tested).
- Tests (Swift Testing): magnitudes follow hero + order; positions stable for the same input; no overlaps and
  inside bounds for every subset size 0…13 at iPhone (350 pt) and iPad (~700 pt) widths; height grows with count;
  empty input → no stars, zero height; preference round-trip and default.
- Code notes: `Spells` note, Key API.

### Task 2: One "cast" action per spell — **done** (e743b7f)
- Today each card runs its own tap action inside the card (Spin spins its reels first). Pull the action of every
  spell into one place (e.g. `SpellCaster.cast(_ spell:, data:)` using `Router`/`Session`) so a star and a tile do the
  same thing. Spin from a star: haptic, pick the random day as Spin does, open the Viewer there (no reels).
  Stand-in spells with no action stay non-casting.
- Cards keep their current behavior and visuals (Spin's tile still spins its reels, then casts). No visible change.
- Tests where the logic is pure (e.g. which spells cast, Spin's day pick is already tested — reuse).
- Code notes: `Spells` note.

### Task 3: Sky view — **done** (a3833f9, touch-target fix in follow-up)
- New `SpellSkyView` (iPhone and iPad) drawing `SpellSky`'s result: navy sky panel that fades in from Home's
  background at its top edge, faint background star dots, dashed constellation lines, a 4-point sparkle star per
  spell (sizes ≈ hero 48, bright 22–26, dim 14–18 pt; colors per artboard), name under each star, hero halo in the
  Home glow color plus its subtitle (the same short text its tile shows).
- Motion: gentle twinkle on each star (staggered), halo breathing on the hero; entrances like the bento's rise;
  all motion off under Reduce Motion.
- Performance (owner hit extreme slowness from per-frame stand-in art, fixed in f6ed665): no `TimelineView`/per-frame
  redraws and no blur per star. Loop motion with system-run animations (state flip + `repeatForever`, as
  `StandInLoop` in `StandInSpellCard.swift` does); draw the background starfield and lines once (e.g. `Canvas`, no
  timeline).
- Tap a star → cast (Task 2); long press → Arrange. Each star is one VoiceOver button, in saved order, label = name
  (hero: "Today's spell, <name>: <subtitle>"); stand-ins read "<name>, coming soon" and aren't buttons. Hit targets
  at least 44 × 44 pt (the star plus its label).
- Not wired to Home yet: show it only from a `#Preview` in this task.
- Code notes: `HomeScreen` note (Spell deck section).

### Task 4: Switch in Hold to arrange + docs — **done** (e57581b)
- `SpellArrangeView`: the **Bento · Sky** glass control at the top with a small live preview (miniature of the
  chosen layout); saves `SpellLayoutStyle`. `SpellDeckView` shows the bento or the sky from the saved style and
  redraws when Arrange closes (as order/hidden changes do today). The deck header's hint stays "Hold to arrange".
- VoiceOver: the control is an adjustable/segmented element with both names.
- Docs: `docs/v1-spec.md` §5.2 (Spells: two layouts, the switch, sky rules); code notes `HomeScreen` and `Spells`.
