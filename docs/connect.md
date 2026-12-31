# Connect: the book opens

The first screen, for signing in. Approved 2026-12-27. It replaces the look of [the v1 spec](v1-spec.md) §5.1; what
signing in does stays: server URL and API key, certificates, permissions.

Mockups: [working ideas canvas](mockups/README.md), page "Connect", row L3b. K2 is the info sheet. L1, L2 and L4 weren't
picked. Where this document and a mockup differ, this document is right.

## The three pages

One screen with one book. Going from page to page moves the book and the photos; nothing is pushed.

1. **Cover.** The golden book from the app icon, with three sample photos floating above it. "spellbook", "Open it, and
   your photos come out.", **Open with my server**, **Try with sample photos**, "Unofficial. Not affiliated with Immich or
   FUTO."
2. **Server.** The photos go into the book, and the book gets small and moves up. "where do your photos live?", the
   address, **Turn the page**. The button works once the server has answered.
3. **Key.** "and the magic words?", the key, **Connect**, and the permissions right there.

A round back button at the top left goes back one page. What was typed stays.

On an iPad in landscape the book stands at the left and each page's content at the right; the places are in
[Settings](settings.md#sign-in-on-ipad-landscape), which shares the book. *(2026-12-31)*

When the key is accepted, the book grows, the photos fly out of it, "it's open" shows, and Home follows by itself about a
second later. **Try with sample photos** does the same from the cover. The mockup's "Open my library" button is left out:
it would be one more tap.

### Where it opens

- First launch, or after signing out: the cover. A server used before is already filled in on page 2. Signing out in
  [Settings](settings.md#a-page) brings the book back to the cover without a blank screen in between.
- After the server rejected the key (`message` is set): the key page, with that message. If the server doesn't answer, back
  to the server page.

### Everything from before stays

- Server page, under the field: the check with its version, the reason when it fails, the certificate with **Trust this
  certificate**, and the warning for a connection that isn't encrypted.
- Key page: Paste, showing and hiding the key, and errors such as a rejected key.
- `-debugURL` and `-debugConnectKey` still sign in on their own.
- The keyboard doesn't open by itself on the cover. On pages 2 and 3 the field gets the focus when it is empty.

## Permissions

`KeyPermission.required` splits them everywhere: on the key page, in the info sheet and in Settings.

- **Required** (`asset.read`, `asset.view`, `user.read`): in a gold box, first, always in full ("asset.read").
- **Optional**, "Each adds a feature": the other eight, below, in two columns, in Immich's order from top to bottom.
- Each has its mark: an empty circle before the check, a green check mark when the key has it, a red cross when it's
  missing, a question mark when the check failed.
- The info button beside "Optional" opens the sheet.
- Below, on the key page: "Make a key in Immich web › Account Settings › API Keys."

**The check** runs when Connect is tapped, as before. The marks come in one after another, all within a second. Any change
to the key or the server clears them.

| Result | Line above the button | Button |
|---|---|---|
| All there | none | Signs in |
| A required one is missing | "asset.view is required. Add it to the key in Immich, then check again." With more than one: "asset.read and asset.view are required. Add them to…" | **Check again**: asks the server again with the same key |
| Only optional ones are missing | One: "No asset.delete: you can't delete or restore photos." More: "No asset.delete and stack.read. The features that need them won't work." | **Connect anyway** |

What one missing optional permission means:

| Permission | Words after the colon |
|---|---|
| `asset.update` | you can't mark favorites |
| `asset.delete` | you can't delete or restore photos |
| `asset.download` | you can't share originals |
| `face.read` | you can't see who is in a photo |
| `map.search` | the places offered as your home have no names |
| `person.read` | you can't see the people in your library |
| `person.statistics` | people aren't sorted by how often they're photographed |
| `stack.read` | you can't open stacked photos |

**The sheet**, "Permissions", has the same two groups, each permission with its mark and what it is for
(`KeyPermission.use`). Under Required: "SpellBook can't open without these three." Under Optional: "Leave one out and only
that feature is off."

**Settings** shows them as a ring of keys ([Settings](settings.md#a-page)), with the same sheet behind an info button.

## Look

Ground `#070121`, with a warm glow behind the book (`#FFB450` at 20%, fading out at 165 pt). Buttons: `#FFE2A0` to
`#E0A03C`, top to bottom, `#14100A` text, 56 pt high. Titles: the thin title style, lowercase. Fields on pages 2 and 3 have
no box, only a 1.5 pt `#E8B65C` line under them. Permission names are monospaced.

Measurements on a 390 × 844 screen, from the top left corner:

- The book is the image `ConnectBook` (1024 × 1024, transparent around the book), drawn 390 × 390 with its top at 170.
  Pages 2 and 3: 0.56 of its size around its center, moved up 150. Opened: full size, moved down 110.
- Photos (`sample-sunset-at-smoky-mountain`, `sample-chicago-from-highrise`, `sample-rose`), radius 14, a 1 pt `#FFE2A0`
  edge at 55% and a soft gold shadow. On the cover: 92 × 116 at (52, 176) turned −9°; 100 × 126 at (150, 104) turned 3°;
  80 × 100 at (254, 132) turned 9°. They bob, each at its own pace. On pages 2 and 3 they shrink to 0.1 toward the middle of
  the book and fade out. Opened: 1.55 times their size, moved by (8, 54), (0, 40) and (4, 60).
- Cover text and buttons sit at the bottom: 24 at the sides, 40 below. Page 2 and 3 content starts at 292 (key page: 278).
- Required box: radius 18, `#FFD48A` at 12% inside, a 1.5 pt `#E8B65C` edge, its heading `#FFD48A`.

On other screens the book stays centered and the distances scale with the height. Content is at most 520 wide.

## Motion and access

- Moves between pages: one spring of about 0.8 s, all of it at once.
- Reduce Motion: no bobbing or flying; pages crossfade, and Home follows without the second's wait.
- Dynamic Type: everything scrolls when it doesn't fit. At accessibility sizes the permissions are in one column.
- VoiceOver: the book and photos are hidden. Each permission is one element: "asset.read, required, granted". A new line
  above the button is announced. The title of each page is a header and gets the focus when the page changes.
- Touch targets are at least 44 pt.
- The photos are decoded small and off the main thread.

## Tasks

One task per session. Each ends with the tests for what changed, `swift-format`, a commit on `v1` and a report.

### Task 1: Required and optional

- `KeyPermission`: `requiredOnes`, `optionalOnes`, and the words for a missing optional one. `ConnectModel.missingNote`
  gives the lines of the table above for both cases.
- One view for the two groups, used by today's Connect screen and by Settings in place of `CompactPermissionList`; the sheet
  in its new form. Remove what nothing uses any more.
- Tests: the groups cover all 11 once, every optional one has its words, and each line of the results table.

### Task 2: The book

- `ConnectView` becomes the three pages above. Put the page rules (which page it opens on, back, next, what the button says)
  in `ConnectModel` or a plain type, so tests can reach them. Split the views into files of their own under
  `Features/Connect/`.
- Signing in waits for the opening animation, but saves the session only once, also when the app goes to the background
  meanwhile.
- Tests: where it opens in each case, next only with a server that answered, back keeps what was typed, a changed key or
  server clears the marks, Check again and Connect anyway.
