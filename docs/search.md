# Search

All mockups, picked and not: [mockup canvases](mockups/README.md).

Defined 2026-12-26. Anything not listed here stays as in [the v1 spec](v1-spec.md) §5.3. This page describes iPhone.
On iPad, the photos open beside the bubbles in wide landscape windows. Other windows use the sheet.
[Search on iPad](search-ipad.md) describes the layouts, More like this, the pointer and keyboard.

Mockups: S1, S5, S6 and S7 on the approved canvas, page "Connect and Search". S9 to S12, the steps in between, on the working ideas
canvas, page "Search and first screens".

## What it means

You remember a photo by who was there, where it was and when. Search starts with those, as things to tap. Typing is for
the rest.

**The app brings the facts.** People, places, dates and what goes with what come from the library. A language model only
handles words: it never decides who, where or when.

## Start (S1, S9)

- Title "search", subtitle "Tap what you remember", close at the top right. The edge swipe closes Search.
- **Bubbles:** up to 11 round photos, 80 to 140 pt, with their name inside at the bottom. They drift a few points, each at
  its own pace. The biggest are the likeliest.
  About half are the same every day, so that you find them, and half change with the day.
  - **The same:** 3 named people (recently opened first, then by number of photos) and 3 cities (by number of photos, without
    the one nearest home; a favorite from there, else the newest photo).
  - **Today:** "Christmas" from December 15 to 31, or else the city away from home that most photos of these days (3 either
    way) in earlier years are from.
  - **A recent trip:** the city more than 80 km from home with the newest photos, for four weeks.
  - **A surprise:** someone or somewhere with 10 photos or more that hasn't been searched for in 60 days: people not opened
    lately, and cities without a photo for a year. A person one day, a place the next.
  - **Two looks,** others every day, from a list of 28 (beach, sunset, dog, dancing, ...), the ones not shown for longest first.
    Small searches find their photos, one at a time, at most 8 a day. The server always answers with something, so Apple's
    Vision checks on the phone that a photo shows the look. New looks wait for the next time Search opens.
  - **What you search for:** a person, a city and a word that were searched for on 2 days or more in the last 30 come first, but
    only one of each, so that the rest still changes. A search counts once a photo is opened from it or it is kept. Kept on
    this device, never sent, and cleared with the recent searches.
  - A day without some of these has a fourth person.
  - **No seasons:** "Fall" would show everything taken in those months, indoors too. Typed, a season still works.
  - They change once a day, not while Search is in use.
- Nothing overlaps, at every iPhone width. With larger text the names stay readable: fewer, larger bubbles.
- **Kept searches** in one row under the bubbles, newest first. No row when there are none.
- **Recent searches** are no longer listed here. They come back as suggestions once the field has the focus and is empty.
- **The keyboard stays down** until the field is tapped. The mode button (Smart, Filename, Description, Text in photo)
  shows only while the field has the focus or another mode than Smart is chosen.
- The field's placeholder: "Or say it your way".
- A small library may have few bubbles, or none. Then the example searches stand in their place, as before.

## Tapping (S10)

- A tap selects a bubble (accent ring and glow) and adds its words to the field. A second tap takes them out. The field's
  text is the only record: typing "maya" selects Maya's bubble, too.
- The search starts by itself 0.45 s after the last tap, as it does after typing. Several quick taps make one search.
- **The photos rise** from the bottom on a glass sheet and cover the lower 40%. The bubbles move up and stay usable. The
  sheet's title names what is selected; "Keep" is at its right.
- **The bubbles change to what goes with the selection:**
  - One person: the people most often in photos with them, the cities and years of those photos. This needs the person's list
    (`PeopleStore.knownTimelineAssets`), which is one request for 1,000 photos and is kept. Only for a selected person,
    never ahead of time.
  - A city, a season or a year: the same from the library in memory: other places and years that have photos in it.
  - Several: what is left when all of them hold.
  - Looks can't be counted. They keep their bubble.
  - A selected bubble never moves away. New ones grow in where others left, over about 0.4 s.
  - What is known to give no photos isn't offered.
- With nothing selected and no text, the sheet leaves and the first bubbles return.

## Photos pulled up (S11)

- Dragging the sheet up, or scrolling its photos, opens it to the full page. It follows the finger. Dragging down from the
  top of the photos brings the bubbles back.
- At full height the selection stands in round chips (photo, name, ×) above the field, with "Keep" at the end. The ×
  removes it. The title is the first selection ("maya"), the subtitle the rest ("in Lisbon", "summer").
- Typing and pressing Search opens it at full height at once.
- The photo page opens from a photo as today and returns to the same place.

## A person, a place (S5, S6)

At the top of the full page, before the photos:

- **One person selected** (other words may be, too): a strip of the years the person has photos in that match, up to 7, oldest
  left. The newest is wide. A tap makes that year wide and moves the photos to that year; a second tap on it opens the
  person's year page. Under it: "Maya over time". Not shown with fewer than 2 years.
- **One city, state or country selected, and no person:** a dark map card with a light at each group of photos and up to 3 round photos. A tap
  opens Atlas there; for a state or a country Atlas shows all of it. Under it: the saved trips that touch the place, newest first, up to 2, then "Atlas". Not shown when no photo there has a location.
- **States** (and provinces) are recognized when the library has photos there. The server's lists say which there are; no
  model is asked. The longest name wins ("New Mexico" isn't Mexico), then of the same name the country, the city, the state.
  "New York state" is the state.
- Everything in both comes from what the app already has. Only a state asks the server once for the names of its cities,
  because the library's photos know their city but not their state. A city of the same name far from the state is left out.
- **Best / Newest:** a switch above the photos. "Best" is the server's order. "Newest" sorts the photos loaded so far by date. The
  server can't sort Smart results. A search with only people, places and dates is always newest first, so it has no switch.

## More like this (S7)

- **Ways in:** the photo page's More like this button (on iPhone between Download and Share; on iPad in the ••• menu), and in the menu when a photo in the results is held. Opened from a photo, back returns to that photo.
- The photo stands in the middle. The six closest are around it, the next twelve further out, smaller and dimmer. A tap on
  any of them opens it full size, with the others on either side. More like this there comes back to this page, with that
  photo in the middle and a new search around it.
- Chips: **Anywhere** (chosen first), **Same place** (its city) and **With …** (its first named person). A chip that has
  nothing to say isn't shown.
- "All" at the end shows the results as the usual grid. Back, or "All" again, returns to the photos around the middle one.
- A chosen chip stays when another photo moves to the middle. "Same place" goes when the photo is from somewhere else.
- `POST /search/smart` with `queryAssetId`, and `filter` for the chips. Permission `asset.read`, which the app has. The
  photo itself is left out of its own results.
- The server answers 400 when its machine learning hasn't handled the photo yet: "Immich hasn't looked at this photo yet."
  Photos that are only on the phone don't have the button.
- Back returns to where it was opened, however many photos have been in the middle.

## Kept searches

- "Keep" saves the words. It then reads "Kept"; a second tap lets go of it. Up to 12, on this device, for each server.
- A kept search shows its first photo, and runs again when it is opened, so new photos appear.
- Hold one to remove it.

## The way you talk (S12)

- **Time words** the app understands by itself, without a model: "two years ago" and "2 years ago" (that calendar year), "a year
  ago", "last summer" (the latest one that has ended), and the same for the other seasons and Christmas.
- **A season, month or Christmas without a year means every year.** Until now it meant this year.
- **Apple's on-device model** (`FoundationModels`) takes what is left when it has 3 words or more, in Smart mode, and when the
  model is available. It answers with two texts: the words about time, copied from the query, and what the photo shows, in 1 to 4
  words. Nothing else.
  - The time words go through the app's own rules. Words that aren't in the query, or that the rules don't know, are ignored.
  - What the photo shows replaces the text for the smart search. Names and places that the app has already recognized are taken
    out first. An empty answer is ignored.
  - The search doesn't wait: the usual one starts at once. If the answer comes within 2.5 s and differs, one better
    search replaces it, unless the photos have been touched. A new letter cancels it.
  - Tried on a Mac: about 0.8 s for a sentence, 2 to 5 s the first time. Asked for dates, places and people itself, it made them up. That is why it isn't asked.
  - Nothing leaves the phone. Without Apple Intelligence, Search works as it does without this.
- Recognized words take their color in the sentence, and the chips below have the same colors: people, places, times,
  and what the photo shows. They are heavier too. The sentence is colored while the field isn't being edited: the field
  itself can't color words, so while typing they are plain.
- **The sentence stands large** at the top of the full page, before the map or the years, in the same colors. A tap on it
  puts the cursor in the field. It shows for three words or more of which some were recognized and some not; a few names
  or tapped bubbles are named by the title, as before.

## Not now

- **Only exact matches.** "Maya dancing on ice" also finds her on ice, and dancing: the server ranks photos by how close they
  are and gives no score, so there is no telling where the matches end. Idea: the usual results come at once, then Apple's
  on-device model looks at the first 24 or so and says for each whether it shows just that. Those move up under "Exactly
  this", the rest stay under "Also close", and nothing moves once the photos are touched. Only for a description of
  several words. First try on a Mac how often it is right and how long it takes.
- Bubbles suggested by the model ("candles", "waves"): try it after this is in use.
- Suggestions while typing (S3), "Almost" (S4), everywhere at once (S8), and a Home tile for a kept search.
- Number of photos found: Immich counts only with one more API key permission (`asset.statistics`).

## For everyone

- **VoiceOver:** bubbles are buttons with "selected"; the sheet has a "Show all photos" and a "Show bubbles" action. After a search the
  number of loaded photos is announced once.
- **Reduce Motion:** nothing drifts; the sheet and bubbles fade.
- Touch targets are at least 44 pt.
- **Speed:** working out the bubbles never blocks the main thread; with 100,000 photos they are there within 0.3 s of opening. The
  drift rests while the photos scroll and when Search is covered.
- **The server:** opening Search asks nothing that isn't kept, apart from the looks: up to 8 small searches a day and a few thumbnails. One search per pause.
