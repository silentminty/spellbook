# Plan for the performance findings

The order in which the [findings](findings.md) get fixed. One task at a time, each with its own commit, tests and a measurement
before and after, made as described in the [README](README.md#how-it-was-measured). Finding 2 and tasks 1 to 6 are done.

| Task | Findings | What must be true afterwards |
|---|---|---|
| 1. Swipes (**done**) | 4 | A quick flick always changes the photo (fan, Table pile, Years ago today, iPhone and iPad), and Home scrolls when a swipe up starts on the photo fan |
| 2. Viewer (**done**) | 1 | Turning pages is as smooth with 100,000 photos as with 3,000. Deleting, stacks, the weekend strip, zoom and closing back to the photo's tile work as before |
| 3. Search (**done**) | 3 | One Smart search sends one request until the user scrolls on. Results are built as they come on screen |
| 4. Resting (**done**) | 7, 10 | Home's animations rest while another section covers it and while Home scrolls. No tile searches the library while it draws |
| 5. Background requests (**done**) | 5, 6 | The camera list goes on where it stopped, and its first full run waits for Wi-Fi. Faces are asked for only near what is shown, and saved on the way |
| 6. Saved months (**done**) | 9, 11, 12, 13 | Nothing is encoded or written on the main thread, each month is read once, and restoring a photo keeps the library on screen |
| 7. Recalculating | 8 | The library index follows the timeline by itself, with one rebuild for a batch of changes ([architecture finding 5](../architecture/findings.md#5-views-keep-the-library-index-up-to-date)) |

Tasks 1 and 2 come first because people notice them most. Task 7 is last: it touches the most code and gains the least on screen.

Each task marks its findings as **Fixed** in `findings.md`, with the new numbers.
