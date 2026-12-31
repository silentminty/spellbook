# What's new: a sheet after an update

After an update, SpellBook shows once what is new, on a sheet over Home. The same sheet has the log of earlier updates and
opens from Settings at any time. Approved 2026-12-31.

Mockups: [working ideas canvas](mockups/README.md), page "What's new", row N2b (N1 and N3 weren't picked). The versions and
features in them are examples. Where this document and a mockup differ, this document is right.

## The sheet

From top to bottom, all of it scrolling except Continue:

1. **The fan.** Three photos, one for each new thing, with its emblem (a spell's `SpellLore.emblem`, or any SF Symbol) in a
   dark round badge at the bottom of the card. The middle card is in front, a bit larger and has the main thing's badge; the
   outer ones lean 12° out. Behind them the front
   photo, very blurred, colors the top of the sheet and fades to near-black.
2. **"new in 1.1"** in the thin title style.
3. **Three new things**, always one main and two others: emblem in color, a bold title, one short line. The main one comes
   first and is larger.
4. **Earlier updates**, under a thin line: newest first, each with a small fan of three photos, the version in the thin
   style and one or two short lines. The heading just shows above Continue on a normal iPhone, so people see there is more.
   Without an earlier version the whole part is left out.

**Continue** stays at the bottom, white, over a fade. Swiping the sheet down does the same.

When the sheet opens, the three cards start as one stack and spread into the fan once. With Reduce Motion they are just there.

On iPad it is a centered sheet, taller than usual (580 x 880 pt where there is room) and with a smaller fan, so all three
things and the first earlier update show without scrolling. The content is at most 460 pt wide.

VoiceOver: the fans are decoration and hidden; the title and "Earlier updates" are headings; each new thing and each earlier
version is one element. Large text makes the sheet scroll further; nothing is cut off.

## The photos

From the person's own library: favorites first, then the newest photos. No videos, panoramas or trashed photos, and no photo
twice while there are enough. No receipts, documents, screenshots or other photos of paper either: each photo is checked on
the device with Spin's paper check, and one that can't be checked within 3 seconds is left out. They are chosen once when the sheet opens, so they don't change under the eyes. If there are
too few, the photos that come with the app (`SampleLibrary.photoFile`) fill the gaps.

## When it shows

By itself only when all of this is true:

- The log has an entry the person hasn't seen: newer than the version last seen, and not newer than the app itself.
- Home is in front, with nothing over it and not being edited, and it has been for a second.

It shows once. It counts as seen as soon as it opens.

- **Skipped versions:** only the newest unseen entry is shown large. The others are under Earlier updates.
- **A release with no entry,** such as a small fix, shows nothing.
- **New installs never see it.** The first launch without a sign-in saves the current version as seen.
- **People who update from a build before this feature** have no version saved. If they are signed in and the app has saved
  photos (`Caches/timeline`), it is an update. The Keychain outlives deleting the app, so being signed in isn't enough: a
  reinstall counts as new.
- Signing out and in again changes nothing.

The version last seen is saved on this device only (`whatsNew.seen` in `UserDefaults`); it isn't synced.

## In Settings

"What's new" with a chevron, in About under the version. It opens the same sheet at the newest entry that isn't newer than
the app, whether it was seen or not.

## The log

One list in the code, `WhatsNew.log`, newest first. It has App Store versions, not every TestFlight build. An entry has a
version, three new things, the main one first (emblem, title, one line), and one or two short lines for when it is an
earlier update.
Write what people can see or do; no fixes. The same text can be used for the App Store.

The first two entries:

| 1.1 | Title | Line |
|---|---|---|
| iPad (main) | SpellBook, redesigned for iPad | A new Home with your photos up front, and spells that fill the screen. |
| By heart | By heart is a wall of photos | Your favorites hang together on one page. |
| Spin | Spin has a room of its own | On iPhone, painted in your photo's colors. |

As an earlier update, 1.1 says "Redesigned for iPad" and "By heart is a wall of photos".

1.0 has no new things, only the line "First release". An entry like that is only ever an earlier update; it never opens the
sheet by itself.
