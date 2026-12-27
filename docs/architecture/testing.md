# Testing

## Unit tests

`immich-nativeTests` uses Swift Testing: about 740 tests in one flat folder. The [README](../../README.md#tests) has the
command. The tests run inside the app (it is their host), so the app starts first.

| Well covered | How |
|---|---|
| Rules in `Derive`, layout math | Plain values in and out |
| Spell stores, trips | Created with their own `UserDefaults`, seed, clock and closures |
| Search requests | `SearchModel.init(source:typingPause:patience:)` with a stub, which also stands in for the on-device model (`SearchListener`) |
| Timeline refresh, saved months, restoring | A stand-in for `TimelineSource`, no network |
| Library index | The same stand-in, and a `LibraryIndex.Timer` whose time the test moves |
| Images | `ImagePipeline.init(cacheName:thumbnailPath:fetch:)` with a stub |
| Sync | An in-memory `SyncCloud` |
| Navigation | `Router` is a plain object |
| Decoding | Sample JSON |

| Not covered | Why |
|---|---|
| `Session` and its wiring | Creates everything itself |
| `AssetActions`, `PeopleStore`, `SearchStore` | They need a real `ImmichClient` ([finding 7](findings.md#7-the-riskiest-stores-cant-be-tested-without-a-server)) |
| Screens and gestures | There are no UI tests; they are checked by hand |

For a new store, follow `SpinStore` or `WideWorldStore`: pass in the `UserDefaults`, the seed, the clock and anything that
loads.

## Mock server

`Tools/MockServer` is a small Python server that behaves like Immich 3.4.2, with about 2,900 generated photos, people,
trips, videos and Live Photos. Its [README](../../Tools/MockServer/README.md) explains how to run it, how to make the library
larger or remove kinds of data, and which launch arguments open a page directly (`-debugRoute`, `-debugSection`,
`-debugSearch`). Those arguments exist only in Debug builds. Never test against a personal server.

## Key permissions

An Immich API key has a list of permissions, and the app asks for as few as it can. `KeyPermission.all`
(`API/KeyPermissions.swift`) is that list. Connect checks each one with a harmless request, and the mock server refuses a
request without the right permission, like the real one.

When you call a new endpoint:

1. Find its permission in Immich's server source for 3.4.2.
2. If it is new, add it to `KeyPermission.all` and to the [README](../../README.md#requirements).
3. Add the route to `ROUTE_PERMISSIONS` in `Tools/MockServer/server.py`, and make the mock server answer it.
