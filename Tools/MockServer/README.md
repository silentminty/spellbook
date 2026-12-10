# Mock Immich 3.4.2 server (development only)

A small fake server for running the app in the simulator without a real Immich.
It serves ~2,900 generated assets (2020 → today) with trips (Tokyo, Paris, New York,
Porto, Madrid, Barcelona), people (Maya, Sam, Leo, Ana), faces, videos, Live Photos,
stacks, OCR words and trash.

```sh
./gen_media.sh            # once: makes test images/videos with ffmpeg into ./media
python3 server.py         # serves http://0.0.0.0:2283, API key: testkey
```

Run the app against it (Debug builds only):

```sh
xcrun simctl launch booted <bundle id> -debugURL http://127.0.0.1:2283 -debugKey testkey
# optional: -debugSection home|allPhotos|people|places|play|search|trash
#           -debugSearch "Maya beach 2025"
#           -debugRoute viewer|faceviewer|tip|day|play|trash|settings
```

These launch arguments are compiled only in DEBUG and write the session to the Keychain.
