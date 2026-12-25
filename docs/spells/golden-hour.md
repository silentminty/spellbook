# Spell: Golden hour

**Put away for now** *(2026-12-23)*: hidden from Home and the tray of spells to add. The notes below are a draft from the first talk;
nothing in them is decided.

## As built

A stand-in, always on Home until it was put away: a drawn low sun on a dusk gradient, "Photos from the day's best light". It shows no photos, and
a tap does nothing.

## What's weak

- It has no meaning yet beyond "sunset photos", and an album of sunsets gets dull quickly.
- The clock alone can't find them: 6 PM is broad daylight in June and night in December.
- The right time isn't enough either: an indoor dinner at sunset isn't a golden hour photo.

## What the app already knows

- When and where a photo was taken gives the **exact height of the sun** at that moment, calculated on the device. No new
  endpoints or API-key permissions.
- A look at the picture on the device can then confirm golden light or a sunset sky.

## Directions

1. **One long sunset (recommended).** All your evenings, in order of the sun's height, become one sunset. You pull the sun
   down, and the photos go from gold to pink to blue, each from a different year and place.
2. **Tonight's light.** Today's sunset time at home, and your photos from the same light. Useful, but thin as a page; it could
   be a line on the Home tile instead.
3. **A wall of sunsets.** Simple, but close to an album, and Palette already covers color.
4. **Cut it.**

## Open questions

- Is direction 1 the meaning?
- Sunsets only, or sunrises too? Suggested: sunsets only at first.
- Does it stop when the gold ends, or go on into the blue after sunset? Suggested: go on, from the sun about 6° above the
  horizon to 6° below it.
- Which photos can be trusted? Suggested: only photos with their own location. Photos shared through chat apps usually lose
  their capture time and location, and get the time they were received or saved instead. Their sun height would be wrong, so
  they are left out, and no photo borrows a place from another. Photos from cameras without GPS are left out too.
- How many photos are needed before it shows on Home?
