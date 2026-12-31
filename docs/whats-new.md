# What's new: a sheet after an update

After an update, SpellBook shows once what is new, on a sheet over Home. The same sheet has the log of earlier updates and
opens from Settings at any time. Approved 2026-12-31.

Mockups: [working ideas canvas](mockups/README.md), page "What's new", row N2b (N1 and N3 weren't picked). The versions and
features in them are examples. Where this document and a mockup differ, this document is right.

## The sheet

From top to bottom, all of it scrolling except Continue:

1. **The fan.** Three photos, one for each new thing, with that spell's emblem (`SpellLore.emblem`) in a dark round badge at
   the bottom of the card. The middle card is in front and a bit larger, the outer ones lean 12° out. Behind them the front
   photo, very blurred, colors the top of the sheet and fades to near-black.
2. **"new in 1.1"** in the thin title style.
3. **Up to three new things**: emblem in color, a bold title, one short line.
4. **Earlier updates**, under a thin line: newest first, each with a small fan of three photos, the version in the thin
   style and one or two short lines. The heading just shows above Continue on a normal iPhone, so people see there is more.
   Without an earlier version the whole part is left out.

**Continue** stays at the bottom, white, over a fade. Swiping the sheet down does the same.

When the sheet opens, the three cards start as one stack and spread into the fan once. With Reduce Motion they are just there.

On iPad it is the usual centered sheet, with the content at most 460 pt wide.

VoiceOver: the fans are decoration and hidden; the title and "Earlier updates" are headings; each new thing and each earlier
version is one element. Large text makes the sheet scroll further; nothing is cut off.

## The photos

From the person's own library: favorites first, then the newest photos. No videos, panoramas or trashed photos, and no photo
twice while there are enough. They are chosen once when the sheet opens, so they don't change under the eyes. If there are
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
version, two or three new things (spell, title, one line) and one or two short lines for when it is an earlier update.
Write what people can see or do; no fixes. The same text can be used for the App Store.

The first two entries:

| 1.1 | Title | Line |
|---|---|---|
| By heart | By heart is a wall of photos | Your favorites hang together on one page. |
| Daydream | Tap the sun to play Daydream | The moon works too. |
| Spin | Spin has a room of its own | On iPhone, painted in your photo's colors. |

As an earlier update, 1.1 says "By heart is a wall of photos" and "Spin has a room of its own".

1.0 has no new things, only the line "First release". An entry like that is only ever an earlier update; it never opens the
sheet by itself.
