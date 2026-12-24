# Atlas land

`land.json` holds the world's coastlines and country borders, simplified for the globe in Atlas (`docs/spells/atlas.md`).

The data is [Natural Earth](https://www.naturalearthdata.com) 1:50m, which is in the public domain, read from the
[world-atlas](https://github.com/topojson/world-atlas) npm package (ISC).

Format: `land` are closed rings (fill them with the even-odd rule), `bor` are open lines. Lines are separated by `;`. Each
is a run of whole numbers, longitude then latitude in twentieths of a degree; the first pair is a position, every later
pair the difference from the one before. A comma is left out before a minus sign.

To make it again: `npm install --no-save world-atlas@2.0.2 topojson-client@3.1.0 && node make.js` in this folder.
