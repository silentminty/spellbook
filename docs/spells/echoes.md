# Spell: Echoes

All mockups, picked and not: [mockup canvases](../mockups/README.md).

**Inactive for now** *(2026-12-24)*: put away in `SpellID.shelved`. It isn't on Home, in the tray of spells to add, in the iPad sidebar or in
Settings, and the app downloads no recordings to listen to and saves no new sounds. Sounds found before stay on the device, and
saved arrangements keep its place. Taking `.play` out of that set brings everything below back.

Defined 2026-12-23. Replaces **Play your library** (`docs/v1-spec.md` §5.10). Owner decisions are dated. Anything not
listed here follows `docs/v1-spec.md` §5.2.

## What it means

Every other spell is about looking. Echoes is about **listening**: a laugh, a beach, a birthday song, heard before the
picture is seen. The object is a **radio**: its dial runs through the years, and the stations are moments with sound.

Mockups: the [design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e), rows "Play your library — what the tap
opens" (A, the page) and "Echoes — the Home tile (Bento)" (T1, the tile). Picked over a mixtape per year (B), a photo cut
into chimes (C), a round dial (T2) and a hidden photo (T3). *(2026-12-23)*

**Not part of Spin.** Spin is a whole day, photo first, one quick push. Echoes is one moment, sound first, left playing.
Most days have no good sound, so merging would weaken both. *(2026-12-23)*

## As built before this spec

For reference; the rules below replace it.

- Nine keys (12 on iPad), each the loudest 3 seconds of a recent video or Live Photo. Two taps play two at once.
- Loudest was often wind or a bump, only the six newest months were used, and every key downloaded its whole video first.

## Rules

- **The sound finder is built first,** with a plain list of what it found. The page and tile follow, and everything is
  judged on real recordings at the end. If the sounds are weak, Echoes is dropped and Spin gets a small "hear this day"
  button. *(2026-12-23)*
- **Shows when** at least 10 good sounds have been found. *(2026-12-23)* Until then, the tray of spells to add gives the reason
  "Still listening for sounds".
- **Home never makes a sound.** Opening Echoes from Home starts the radio by itself, except with VoiceOver on. Opened from
  the iPad sidebar, the page is silent until Listen is pressed. *(2026-12-23)*
- **On-device:** no new endpoints and no new API-key permissions. Sounds are recognized on the device.
- Trashed recordings never count. Dates are wall-clock dates (`LocalClock`).
- The saved spell id stays `play`, so saved and synced arrangements keep their place.

## Finding sounds

Immich has no sound search, so a recording has to be downloaded to be heard. A large library can't be listened to in
full; the finder takes a spread and adds to it over time.

### Which recordings

- Videos up to 60 seconds, and Live Photos. Never one that was already listened to.
- **Spread over the years:** take the years in turn, starting with those that have the fewest sounds. Within a year,
  favorites first, then two videos for every Live Photo, in random order.
- **How many:** up to 40 recordings in the first round, and up to 8 each time the app opens after that. One at a time, at
  low priority. A round stops when the app leaves the foreground and carries on next time.
- **Only on Wi-Fi,** unless the owner of the phone allows more: Settings → Echoes → **Use cellular data**, off by default,
  with the line "Echoes downloads videos to listen for sounds." *(2026-12-23)* Off means never on an expensive connection
  (cellular or a personal hotspot). Low Data Mode always pauses it, whatever the setting. The choice is kept on the device
  and not synced. Turning it off stops a round that is running on cellular.
- The downloaded video is deleted right after listening. What stays is the found clip: a small mono audio file.
- At most 150 sounds are kept. When it's full, a better sound replaces the weakest one of the year that has the most.

### Which moment

- Classify the sound track with Apple's SoundAnalysis (`SNClassifySoundRequest`, version 1), in windows of about 1.5
  seconds that overlap by half.
- A window counts when a label from the table below reaches 0.5. The moment is the best run of up to **8 seconds**
  around the strongest window, with short fades at both ends. A recording gives at most one sound.
- **Thrown away:** silence, and moments where wind on the microphone (`wind_noise_microphone`) is as strong as the sound.
- Clips are evened out in loudness, so a bird and a firework are about as loud.

| Name shown | Labels | Weight |
|---|---|---|
| laughter | `laughter`, `giggling`, `belly_laugh`, `chuckle_chortle`, `snicker` | 1.0 |
| a baby laughing | `baby_laughter` | 1.0 |
| singing | `singing`, `choir_singing`, `humming`, `yodeling` | 1.0 |
| cheering | `cheering`, `applause`, `clapping` | 0.9 |
| children playing | `children_shouting` | 0.9 |
| waves | `sea_waves`, `ocean` | 0.9 |
| fireworks | `fireworks`, `firecracker` | 0.9 |
| music | `music` | 0.8 |
| birdsong | `bird`, `bird_vocalization`, `bird_chirp_tweet` | 0.8 |
| barking | `dog_bark`, `dog_bow_wow`, `dog_howl` | 0.8 |
| a cat | `cat_meow`, `cat_purr` | 0.8 |
| a crackling fire | `fire_crackle` | 0.8 |
| running water | `waterfall`, `stream_burbling`, `liquid_splashing` | 0.7 |
| rain | `rain`, `raindrop` | 0.7 |
| thunder | `thunder`, `thunderstorm` | 0.7 |
| crickets | `cricket_chirp` | 0.7 |
| church bells | `church_bell` | 0.7 |
| a train | `train`, `train_horn`, `train_whistle` | 0.6 |
| voices | `speech`, `babble`, `whispering` | 0.3 |

- The moment's score is its label's average confidence times the weight. The name is the label group with the highest
  score, so a laugh in the middle of talking is "laughter".
- **Voices** are kept apart: the finder's list shows them, but they aren't counted among the 10 and aren't on the dial
  until the owner has judged them.
- Labels the device doesn't know are ignored. The table and the limits sit together in one place, to be tuned.

## The page

Pushed from Home. The measurements are for a 390 × 844 pt screen, from mockup A.

- **The photo** fills the whole screen: the recording's still. If there's a face, the crop moves to keep the largest one
  in view, above the text. It fades to near-black behind the dial and buttons.
- **On it,** left, above the dial: the sound in the thin title style ("laughter", 44 pt), and under it "Saturday, May 8,
  2021 · Portland" (no place when the recording has none).
- **The dial:** a band of warm-lit glass, 390 × 152 pt at y 572. A fixed red needle stands in the middle and the years run
  past behind it. A short tick for each month, a longer one for each quarter, a long one with its number for each year.
  Under the ticks, a dot for every sound. The light is dim in static and bright on a station.
- **Bottom bar:** back orb on the left, the control in the middle, the All photos orb on the right, which opens All photos
  on this recording: its photo flies there. Share is at the top right and shares the recording. This is the button rule in
  `docs/v1-spec.md` §4.
- **The control** is a white capsule. Before listening: **Listen**. While listening: a pause button and **Next sound**.
- **Tapping the photo** pauses the radio and opens the Viewer on the recording, over the whole library. The recording
  plays there with sound, carrying on from where the radio was. A Live Photo is so short that it plays from its start.
  *(2026-12-23)*

### Tuning

- **Strength** goes from 1 on a sound to 0 between two of them. In static, the photo blurs (up to 24 pt), loses color and
  sinks behind moving TV grain, and the year stands in the middle in large thin figures (104 pt). Close to a sound the
  text fades in, and the photo comes through sharp.
- **The sound comes first:** while tuning in, the sound is already half up when the photo starts to show.
- **Swiping the dial** goes to the next sound in that direction and stops there, however hard the swipe. A second swipe
  goes one further. *(2026-12-23)*
- **Dragging the dial** moves through the years and catches on every sound it reaches, with a firm tap; pulling on (44 pt)
  gets past it. Letting go settles on the nearest sound. It never rests on static.
- **Next sound** runs to the next one in about a second (at most 1.7 seconds for a long way). After the newest it goes
  back to the oldest.
- **Left alone while listening,** each sound plays through once (twice when it's shorter than 4 seconds), then the radio
  moves on to the next. In this way it plays a year's sounds in order before the next year. *(2026-12-23)*
- **On the dial:** at most 3 sounds per year, the best ones, with a different choice each day when a year has more. They
  stand at their real dates, moved apart to at least 0.3 years where needed, always in the right order.
- **While a sound plays,** the photo breathes very slightly (up to 2.5%) and the dial's light flickers with its loudness.
- **Haptics:** a light tick as each year passes under the needle, at most one every 55 ms, and one firm tap on arrival.

### Sound

- Static is soft generated hiss, much quieter than the sounds (about 15%).
- The radio plays even when the phone's silent switch is on, like a video would. Other audio pauses, and picks up
  again when Echoes stops.
- The screen stays awake while listening.
- It stops when the page is left, the app goes to the background, a call comes in or headphones are unplugged. It never
  starts again by itself, except on coming back from the Viewer when it was on as the photo was tapped. *(2026-12-23)*

## Home tile (Bento)

Tile T1. *(2026-12-23)*

- **The photo fills the tile** above **the dial,** which runs along the bottom edge: the page's dial at a smaller size,
  without the dots. The photo's crop is centered in the space above the dial.

| Tile | Size | Dial height | Dial scale | Text's bottom above the dial |
|---|---|---|---|---|
| Large | 350 × 204 | 54 | 1.0 | 12 |
| Wide | 350 × 104 | 32 | 0.62 | 9 |
| Small | 169 × 160 | 40 | 0.76 | 9 |

- **Title block,** the standard one: the emblem (`dot.radiowaves.left.and.right`) with a short line, then "Echoes". The
  line says what you'll hear: "Laughter · 2021".
- **Every time the app is opened, the tile tunes once** to another sound, like Spin: static, the dial runs, the new photo
  comes in, about 1.25 seconds, without sound or haptics. Then it stands still.
- **A tap opens the page on the tile's sound,** tuned in and playing. Going back, the tile shows the sound the page was on.
- Book, Sky, Reading and Arrange keep their look, except that the old piano keys become the dial, standing still. Casting
  Echoes from there opens the page on the current sound.

## Accessibility

- **Reduce Motion:** no grain, no running dial, no breathing. The next sound crossfades in. It still moves on by itself
  while listening.
- **VoiceOver:** the photo is a button: "Laughter, Saturday, May 8, 2021, Portland". The dial is one adjustable element:
  swiping up or down goes to the next or previous sound and reads it. New sounds are not announced while listening, so
  the voice doesn't talk over them.
- Tile: "Echoes: laughter, 2021".
- Touch targets are at least 44 pt.

## iPad

Same page. The photo fills the screen, the dial spans the full width at the same height with more years in view, and the
text and buttons keep their places. The sidebar's Play item becomes Echoes, and shows only when the spell does.

## Later

- The dial could also tune to one kind of sound (laughter, water, music).
