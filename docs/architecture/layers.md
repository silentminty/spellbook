# Layers

![The app's layers and which may use which](layers.svg)

The folders in `immich-native/` are layers by convention. They all compile into one app target, so nothing stops a file
from using a type in any other folder.

| Folder | What belongs there | May use |
|---|---|---|
| `API` | `ImmichClient`, DTOs, errors, key permissions, Keychain, certificate pins | Foundation only |
| `Derive` | Rules, grouping, layout math. Plain values in, plain values out. No network, no UI | Basic value types |
| `Data` | Stores: objects that own state, load it, save it and publish it | `API`, `Derive` |
| `Media` | Images, video, ThumbHash, sharing, the device's motion | `API`, `Derive` |
| `DesignSystem` | Glass, tokens, motion, haptics, shared controls | `Media` for ThumbHash |
| `Features` | Screens, one folder each | Everything below, plus `Session` and `Router` |
| `App` | Start, `Session`, `Router`, root views | Everything |

`App` and `Features` use each other on purpose: root views map a `Route` to a screen, and screens read `Session` and
`Router` from the SwiftUI environment.

## Where the code differs today

These uses point the wrong way. [Finding 4](findings.md#4-derive-is-not-the-pure-bottom-layer-it-is-meant-to-be) has
the full list and a suggestion.

- `Derive` uses `Asset` (in `Data`), because the app's main value type lives next to the stores. That is most of the rules
  files.
- `Derive` uses a few small types that live in `Features` (`SpellSubtitle`, `DaydreamTrack`, `SphereMath`, `ZoomLevel`), in
  `DesignSystem` (`Palette`) and in `App` (`AppSection`).
- Some files in `Derive` are not pure: `FaceAligner`, `SpinPhotoClassifier` and `EchoesListener` run Apple's Vision and
  sound analysis or read and write files, and `SpellPreferences` and `TableMovesStore` save to `UserDefaults`.
- `Data/AssetActions.swift` animates and plays haptics.
- Two controls in `DesignSystem` take a constant or a rule from `App` and `Features`.

## Where to put new code

- A decision that can be written as a function of values: `Derive`, with a test.
- Something that remembers, loads or saves: a store in `Data`, created by `Session`.
- A new endpoint: an extension method on `ImmichClient`, plus its permission
  (see [Testing](testing.md#key-permissions)).
- A view used by more than one feature: `DesignSystem` if it knows nothing about photos. There is no good home yet for
  shared views that do (see [finding 9](findings.md#9-shared-views-live-inside-one-features-folder)); today they stay
  with the feature that had them first.
