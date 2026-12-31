# Settings: the book again

Approved 2026-12-31, on iPhone and iPad. Settings looks like [signing in](connect.md) carried on: the same ground, the same golden book with three photos
floating out of it, the same thin lowercase titles and gold lines. It replaces the long list of glass boxes. Nothing Settings can do today is lost.

It also gives sign-in a landscape layout on iPad (below), because the two share it.

Mockups: [iPad canvas](mockups/README.md), page "Settings, Trash, Connect", rows "A" and "Sign-in". A2 wasn't picked. Where this document and a mockup differ,
this document is right.

## The list

The first page has the book, the name, one line about the server, and one line per setting with its value at the right.

- **Name:** "maya's spellbook", from the first word of the user's name. No name yet: "your spellbook". Sample photos: "sample spellbook".
- **Server line**, one of these, the first that applies. A tap opens Your key, except for the last two, which open Small print.
  - Required permission missing, red cross: "photos.example.com, can't open everything"
  - Optional missing, red cross: "photos.example.com, one key is missing" ("3 keys are missing")
  - `http`, yellow open lock: "photos.example.com, not encrypted"
  - Otherwise "photos.example.com" with a green check mark once the permission check has answered, and no mark before that or when it couldn't be made.

| Line | Value | A tap |
|---|---|---|
| Home town | The city, "Chosen" while its name is unknown, or "Not found yet" | Its page |
| Your key | "opens everything", "one is missing", "3 are missing", "checking…", "couldn't check" | Its page |
| iCloud | "in sync", "off", "full", "update needed" | Its page |
| Motion | "on" or "off" | Its page |
| Echoes | "Wi-Fi only" or "cellular too" | Its page. Hidden while Echoes is put away, as now |
| What's new | The app's version | The What's new sheet, as now. No line when there is nothing to show |
| Trash | How many photos, only when the app already knows it; no request for it | The Trash page |
| Small print | | Its page |
| Developer | | Its page. Only when unlocked |
| Sign out | | Its page |

**With the sample photos** there is no Your key and no iCloud, the server line reads "Photos that come with SpellBook", and the last line is
"Leave sample photos".

## A page

A tap on a line: the photos go into the book, and the page comes in where the list was. The back button, a swipe from the left edge and Esc bring back the
list and the photos; from the list they leave Settings. A page stays open while Trash, a sheet or another app is in front.

- **home town:** "Atlas opens with your home in the middle. Tap a light to move the house." A dark map with a glowing light on each candidate and a small house
  on the one in use. The map can't be moved; it shows all candidates with some room around them. Below it the same candidates as lines, with "412 night photos" and a check mark:
  lights can lie on top of each other, and VoiceOver uses the lines. **Find it for me** goes back to the detected home. Without candidates: no map,
  "Not enough photos yet. Home is found from where you take photos at night."
- **your key:** a ring with one key for each permission, the required ones longer, brighter and at the bottom. A missing one is a dotted red outline and is
  picked when the page opens. The box under the ring says "11 of 11" and "Three it can't open without, eight that each add a feature."; a tap on a key shows its name and
  `KeyPermission.use`, or what is lost without it. Marks come in one after another while the check runs, as on sign-in. **Check again**. With something
  missing: "Everything else works. Add it to your key in Immich web › Account Settings › API Keys, then check again." (not "Everything else works" for a required one).
  An info button opens the permission sheet that is there now.
- **icloud:** what syncs, a cloud with dotted threads to a phone and a tablet, the switch "Keep my devices the same", the last change or the problem in today's
  words, and "Photos are never sent to iCloud." Off: the threads fade and the cloud empties.
- **motion:** a photo growing from a tile to a page and back, again and again, and the switch "Open tiles with animation". Off, it stands still. Captions as now.
- **small print:** SpellBook and Immich versions, the server's whole address, who is signed in, "This connection isn't encrypted." when that is so, trusted
  certificates with **Remove**, **Clear image cache**, and "SpellBook is an independent app, not affiliated with Immich or FUTO." Seven taps on the Immich version still unlock Developer.
- **developer:** what is there now.
- **sign out?** "Your API key leaves this device. Your photos stay where they are, on your server." **Sign out** and **Stay**. With the sample photos: "leave
  them?", "What you changed here is forgotten.", **Leave** and **Stay**. No alert on top.

**Signing out** ends on the cover of sign-in: the page fades, the photos come out of the book again, and the book goes to its place there, in landscape on
iPad without moving at all. No blank screen in between.

## The way in

The round button with the initials on Home opens Settings directly. Its menu goes away: Trash and Sign out are in Settings. VoiceOver calls it "Settings".

## Places

The book is drawn 390 × 390 as in [connect.md](connect.md); the numbers are its middle and its scale.

| | iPhone 390 × 844 | iPad portrait 820 × 1180 | iPad landscape 1180 × 820 |
|---|---|---|---|
| Book, list | (195, 190), 0.5 | (410, 330), 1.0 | (310, 400), 1.2 |
| Book, a page | (195, 150), 0.42 | (410, 215), 0.66 | (310, 400), 1.2 |
| Name | top 252, size 40 | top 450, size 54 | top 540, size 54, under the book |
| List | top 362, 24 at the sides, lines 53 high | top 590, 520 wide, 66 high | at 650, top 142, 450 wide, 66 high |
| Page | top 212 | top 340, 520 wide | at 650, top 118, 450 wide |

- **Which layout:** landscape's when the window is at least 1000 wide and wider than tall; portrait's in other regular-width windows; else the iPhone's. A pure rule,
  the same one for sign-in. In between, distances scale with the window; text doesn't.
- Lines: 1.5 pt `#E8B65C` at 50%. Values: secondary text. Titles of pages: centered under the book; in landscape at the left of the page's own column, while the name and the server line stay under the book.
- When it doesn't fit (small windows, large text) the page scrolls. In landscape only the right side scrolls.
- The back button is the one from sign-in, at the top left.

## Sign-in on iPad, landscape

Today it is the iPhone's page in the middle of a wide window. In the landscape layout:

- **Cover:** the book at the left as above, "spellbook", its line, both buttons and "Unofficial…" at the right (at 650, 450 wide), left aligned, in the middle of the height.
- **Server** (top 118) and **key** (top 84) stand at the right, high enough that the field and its button stay above the keyboard. The book keeps its size and place; only the
  photos go into it.
- **Opened:** the book moves to (590, 400), scale 1.15, with the photos larger above it, all inside the window, and "it's open" below.
- Turning the iPad or resizing the window on any page keeps what was typed and the focus.

Portrait and iPhone stay exactly as they are. So does what signing in does.

## Motion and access

- One spring of about 0.8 s for the book and the photos, all of it at once. The photos bob, each at its own pace.
- Reduce Motion: no bobbing, flying, threads or growing tile; pages crossfade.
- VoiceOver: book, photos, map art and ring art are hidden or have one label; each key is a button ("asset.delete, optional, missing"). A page's title is a header and gets the
  focus when it opens; back returns the focus to its line.
- Touch targets at least 44 pt, also the keys and the lights. Pointer: lines and buttons highlight.

## Not in it

No new settings, no new server calls and no new permissions.
