# Plan: the photo page

Builds [photo-page.md](photo-page.md). One task at a time, each with its own commit and unit tests. It builds on the
[performance plan](review/plan.md), which is done: paging must stay as smooth as it is now.

| Task | What | What must be true afterwards |
|---|---|---|
| 1. Layout **(done)** | Title, back, All photos with the flight, the shorter bar, Share in the menu | Every control of the old page is still there. Paging is as smooth as before. Closing still returns to the photo's tile, and All photos lands on the photo's tile |
| 2. Which spells **(done)** | `Derive/PhotoSpells.swift`: a pure rule that gives a photo's spells, their lines and where they open. By heart learns to open at a given photo; Atlas uses its opening place | Unit tests for every row of the table, the order, the limit of five and the spell it came from. No search through the library while the page draws |
| 3. The star **(done)** | The arc, opening a spell, and coming back to the photo | One tap opens each spell at this photo and back returns to it, also from search. VoiceOver, Reduce Motion, larger text and landscape as in the spec |

Task 3 started with the riskiest part: closing the cover, showing the spell and coming back without a flash of the page
underneath. A picture of the page that is left covers the change; see "Opening and returning" in the spec.
