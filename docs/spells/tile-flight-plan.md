# Plan: The tile becomes the page

Builds what [tile-flight.md](tile-flight.md) describes. iPhone and Bento only.

| Task | What | What must be true afterwards |
|---|---|---|
| 1. The shared flight | `Derive/TileFlightPath.swift` (where everything is on the way, pure and tested), `Features/Home/Spells/TileFlight.swift` (the layer over the window, both directions), its state in `Router` | The photo always covers its opening and keeps its shape. An interrupted flight leaves nothing behind |
| 2. By heart and Spin | Both share their photo between tile and page. The found face is remembered per picture, so both crop alike. Spin's tray keeps its turn | No jump of the crop or the tray at either end |
| 3. Daydream | The tile hands over its picture; the page draws it until the preview is there | No spinner and no wait on opening |
| 4. Live portraits | The wall leaves the frame empty while the portrait is away | Lands in the right frame, also with a long wall |

Years ago today keeps its own flight (`YearsAgoFlight`), because its tile has windows and its page has words on the photo.

Checks: swift-format, all unit tests, then on the phone: open and close each of the four, close after moving on to another photo, open
with the tile half off screen, and open twice quickly.
