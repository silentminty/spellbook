# App, session and navigation

![App start and session](app-start.svg)

## Start

`MyApp.swift` creates one `AppModel` and puts it in the environment. `ContentView` shows one of three phases:

| `AppModel.phase` | Screen |
|---|---|
| `launching` | Only the background, while something is being decided |
| `connect` | `ConnectView`, prefilled with the last server |
| `ready(Session)` | `RootView` |

`AppModel.start()` reads the Keychain. With a saved key it creates the `Session` at once and shows Home from the caches; the
key is checked in the background. Without one it shows Connect, which checks the server address, the key and each
[permission](testing.md#key-permissions) before it calls `AppModel.connected(…)`.

A 401 from any request goes from `ImmichClient` to `AppModel.unauthorized()`. That and signing out both end in
`disconnect`: sync stops, `Session.tearDown()` stops the stores, the Keychain item is deleted, and Connect opens.

## Session

`App/Session.swift` is everything that belongs to one signed-in server. It is created in one place (`AppModel.makeSession`)
and it creates the client, the image pipeline and every store in its `init`. `RootView` gets `.id(ObjectIdentifier(session))`,
so a new session also means new views: no screen can keep state from the old one.

`Session` also connects the stores to each other:

- It watches `LibraryIndex` and `AssetActions` and calls `updateLibrary(…)` on the spell stores when something changes.
  Each watcher uses `withObservationTracking`, which reports one change, so it registers itself again every time.
- When `user` is set to another account, it switches trips, the home location, the camera photo list and sync to it.
- It matches saved days to photos in the library.

## Who owns which state

| State | Owner | Lives |
|---|---|---|
| Phase, network status, sync, ambient colors | `AppModel` | As long as the app |
| Client, caches, all stores | `Session` | Until sign-out |
| Section, pushed pages, open Viewer, search | `Router` (`@State` in `RootView`) | As long as the session's views |
| Home's spells, arrangement and edit mode | `SpellDeck` (`@State` in `HomeView`) | As long as Home |
| A page's selection, scroll and animation | `@State` in the page | As long as the page |
| Small view settings | `@AppStorage` in the view | On the device |

Views read `Session`, `Router`, `AppModel` and `Ambient` from the environment and pass plain values to their subviews.

## Navigation

`Router` is the only navigation state. `Route` lists every page that can be pushed, and `RouteDestination` in
`RootView.swift` turns a `Route` into a view. Both are exhaustive switches, so the compiler points out a missing page.

- **Compact width** (`PhoneRootView`): one `NavigationStack` for each section on the dial (All photos, Home, People). A visited
  section stays alive under the others, so code that reacts to the router must first check that its page is on screen.
- **Regular width** (`PadRootView`) uses one full-width stack rooted at Home. When a window widens, the active dial
  section becomes the first page above Home, followed by its pushed pages. Narrowing the window keeps that Home stack.
- **Viewer** and **Search** are full-screen covers. Search has its own stack and its own Viewer, so `Router` has a second
  set of properties for them (`searchPath`, `searchViewer`).

Some requests are not pages. To open All photos on a certain day, a page sets `router.allPhotosDay` and pushes
`.allPhotos`; the grid on screen carries out the request and clears it. People and the photo's flight into its tile work the
same way.

`RootView` also passes on app events: becoming active refreshes the timeline, people and sync, and going to the background
tells some spells to pick something new.
