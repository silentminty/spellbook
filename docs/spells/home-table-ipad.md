# Home on iPad: Charms

**Put away for now** *(2026-12-30)*: an iPad always shows [Bento](home-bento-ipad.md). The code and this page stay for when Charms comes back.
"No sidebar" and "Opening a page" still hold.

Home on iPad is one dark table that fits the window. Every spell is an object on it, one lamp hangs over it, and nothing scrolls.
On iPhone the table moves under a fixed lamp; on iPad the table stays put and **the lamp moves**.

This page says what is different on iPad. Everything else is as in [the iPhone's Charms](home-table.md): the objects, what each
shows, and how each moves when awake. In the code Charms is called `table`.

Mockups: the iPad canvas ([all canvases](../mockups/README.md)), page Home, row "New Home, no sidebar", `PadCharms` and
`PadCharmsPort`. Where a mockup and this page differ, this page is right.

## No sidebar

- The iPad has no sidebar. Home is the only root, and everything else opens from it at the full width of the window.
- **Search** is a round glass button at the bottom right of Home, in both layouts. ⌘F opens it from any page.
- Trash, Settings and signing out are in the account button, as on iPhone.
- What else the sidebar had goes away: its faces, recent searches, trips and connection status. People over time, Search and Trips
  have the first three, and the offline banner says when there is no connection.
- A window that gets wide while the iPhone's All photos or People section is open shows Home with that page pushed on it.

## Layouts

- **An iPad shows only Bento** *(2026-12-30)*. The edit bar has no switch, and a saved choice of Charms is ignored but kept.
- The iPad's choice is its own, on the device. What an iPhone syncs doesn't change it, and it doesn't change the iPhone's.
- [Bento on iPad](home-bento-ipad.md) scrolls from the day’s photos to a grid of spells.
- A narrow iPad window (compact width) shows the iPhone's Bento.

## The table

Two arrangements, one for a window at least as wide as it is high and one for a taller one. Centers, in points of the mockup's window:

| Object | Size | Tilt | Wide, 1180 × 820 | Tall, 820 × 1180 |
|---|---|---|---|---|
| Today | 300 × 330 | 0° | 590, 358 | 410, 398 |
| Years ago today | 118 × 136 | 5° | 118, 228 | 105, 262 |
| By heart | 140 × 175 | -7° | 300, 306 | 118, 520 |
| Palette | 250 × 150 | 4° | 420, 116 | 500, 122 |
| Atlas | 200 × 231 | 3° | 838, 196 | 690, 300 |
| Daydream | 160 × 203 | -5° | 1050, 262 | 700, 560 |
| People over time | 82 × 296 | -8° | 108, 480 | 92, 812 |
| Live portraits | 140 × 182 | -5° | 306, 516 | 292, 712 |
| Spin | 200 × 152 | 4° | 1010, 528 | 672, 806 |
| Trips | 300 × 190 | -3° | 560, 650 | 340, 936 |
| All photos | 178 × 148 | -4° | 286, 684 | 168, 1078 |
| Wide world | 176 × 167 | -3° | 850, 676 | 612, 1074 |

- The table fills the whole window, under the status bar too. Centers stretch with the window's width and height separately.
  Objects keep their proportions and scale by the smaller of the two, at most 1.3 times.
- An object whose spell isn't available or is hidden leaves bare table. The others stay where they are.
- Echoes is put away and has no spot yet.
- **Header:** the day line and the large thin title at the top left, always on one line. The title shrinks rather than reach
  Palette's own spot. The account button is at the top right, with a quiet "Edit" beside it.
- An object's name and line appear under it. Where they would leave the window's safe area, they appear above it instead.

## The lamp

**What moves it**

| Touch | The lamp |
|---|---|
| Finger down on the table | Glides to the finger in about 0.25 s |
| Finger dragged | Follows the finger |
| Trackpad pointer, or Pencil held over the screen | Follows it, without a touch |
| Tap on an object | Goes to it, and its page opens right away |
| VoiceOver or keyboard focus on an object | Goes to it |

- **It always comes to rest on an object.** When the finger lifts, or the pointer leaves the window, the lamp glides to the nearest
  one and stays there. It doesn't go back to Today by itself.
- A pointer that lies still doesn't hold the lamp: only a move does.
- A page that closes shows Home with the lamp on the object it was opened from.

**Which object has the light**

- The nearest one, measured from its edges rather than its middle, so a large object doesn't win over a small one beside it. Another
  object takes over only when it is clearly nearer, so the light doesn't flicker between two.
- Over bare table, away from every object, none has it while the finger or pointer is there.
- Exactly one object, or none, is awake at any time.

**Glow, wake, sleep**

1. **Glow:** every object is brighter and slightly bigger the nearer the lamp is, up to 1.05, as on iPhone. It fades to nothing about
   520 pt away, in the mockup's points. This follows the lamp directly.
2. **Wake:** an object that keeps the light for 0.12 s opens and starts its own motion. Its name comes in 0.1 s later. Objects the lamp
   only passes glow but don't open.
3. **Sleep:** when the light goes to another object, the name goes first, then the object closes.

## The welcome round

- Home opens with the lamp on Today. Once the spells are on the table and it has been still for 1.5 s, the lamp goes around **once**:
  Atlas, Daydream, Spin, Wide world, Trips, All photos, Live portraits, People over time, Years ago today, By heart, Palette, and back
  to Today, where it rests.
- It spends 2.9 s on each: about 1.2 s to glide there, the rest awake. Each wakes when the lamp arrives. Objects that aren't there are
  skipped, and moved ones are visited where they lie.
- Only once each time the app is launched. Not when coming back from a page or from the background.
- A touch, a moving pointer, a key, opening a page, editing or leaving the app ends it for good. Whatever was touched takes the lamp; after
  leaving the app it is on Today.
- No round with Reduce Motion or VoiceOver on.

## Touch

- **Tap** opens the object's page, lit or not. The pile opens the Viewer on its front print.
- **Drag** moves the lamp. A drag that starts on an object never opens it.
- A **sideways drag that starts on the pile** turns to the next or previous photo, as on iPhone, and leaves the lamp on it.
- **Hold** an object for 0.33 s: it lifts and follows the finger. Holding the bare table, or "Edit", starts editing. All as on iPhone,
  without scrolling along.
- An object can be put anywhere in the window's safe area. The header's buttons always stay on top and tappable.
- **Editing:** as on iPhone. The bar is at the bottom center and Search hides. The lamp waits.
- Places are saved on the device, one set for the wide table and one for the tall one. Tidy up clears the set on screen. They aren't
  synced, and the iPhone's synced places don't change.

## Opening a page

A page opens **out of its object**: a hole over the object grows until the page fills the window, with Home around it until then.

- The hole is a circle over the globe, the watch's face and the locket, and a rounded rectangle, turned like the object, for the others.
- The page is already in place under the hole; it doesn't slide or grow. 0.22 s in. *(2026-12-30; was 0.3, as on iPhone)*
- Going back, the hole closes onto the object, 0.22 s, however the page was left (its back button, or a swipe back that has finished).
- It lands where the object lies now, also after the iPad was turned. If the object is gone, the page fades out.
- Only between Home and the first page on it. Pages further in open the usual way, and so does the Viewer.
- "Open tiles with animation" in Settings also shows on iPad and turns this off. Reduce Motion: a short fade.

## Accessibility

- As on iPhone. VoiceOver reads the header, then the objects in reading order (top to bottom, then left to right), then Edit and Search.
- Reduce Motion: the light still moves and objects show their open state, but nothing glides, grows or turns.
- Touch areas are at least 44 × 44 pt, also in a small window.

## Smoothness

- Moving the lamp changes only the lamp and the brightness of the objects. The table's views are worked out again only when another
  object wakes or falls asleep.
- Sleeping objects do no work, and nothing runs while Home is covered or the app isn't active. After the round there is no timer.

## Decisions

- 2026-12-27: no sidebar. It repeated the spells and pushed every page off center.
- 2026-12-27: Charms is the default on iPad, and Bento stays in Edit.
- 2026-12-30: Charms is put away on iPad for now. Bento, photos first, is the only layout.
- 2026-12-27: the lamp goes around once, then rests on Today. In the mockup it wanders forever.
