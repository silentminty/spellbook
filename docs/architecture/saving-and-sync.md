# Saving and sync

## What is stored where

| What | Where | Separate for each |
|---|---|---|
| Server address and API key | Keychain | One at a time |
| Last server address, to prefill Connect | Keychain | Kept after sign-out |
| Trusted certificates | `UserDefaults` | Host |
| Month list and months, month colors | Caches, `timeline/` | Server |
| People and their photo lists | Caches, `people/` | Server |
| Images | Caches, `images/` | Server |
| Faces for Years ago today | Caches, `years-ago-today/` | Server and API key |
| Trips, saved days, hidden suggestions | Application Support, `Trips/` | Account |
| Which photos have camera details | Application Support, `CameraPhotos/` | Account |
| Sync ledger | Application Support, `Sync/` | Account, plus one shared file |
| States of cities | Application Support, `TripPlaces/` | Nothing: one table for all |
| Echoes sounds | Application Support, `Echoes/` | Server; deleted on sign-out |
| Chosen home location | `UserDefaults` | Account |
| What Daydream showed | `UserDefaults` | Account |
| What Spin, By heart, Atlas and Wide world showed | `UserDefaults` | Server |
| Recent searches and people | `UserDefaults` | Server |
| Home: order, sizes, hidden spells, layout (separate iPad choice), places on the Table | `UserDefaults` | Device |

"Account" means the server address and the Immich user id together, hashed by `TripStore.accountFileName`. The mix of
server and account is a known problem: see
[finding 1](findings.md#1-most-caches-are-kept-per-server-not-per-account).

Trips are the one thing that can't be fetched again. `TripStore` writes the whole file at once (atomically), and moves a file
it can't read aside instead of overwriting it.

## iCloud sync

`Data/SyncStore.swift` copies small settings through `NSUbiquitousKeyValueStore`, which allows 1 MB for the whole app.
Photos are never part of it. The local files stay the source of truth, so the app works the same with sync off.

### What syncs

Sync is on by default and can be turned off in Settings.

- **For the same Immich user:** saved trips (including Immich photo IDs), saved days, hidden trip suggestions and the chosen
  home location.
- **For all your devices:** Home's spell order and sizes, hidden spells, the iPhone layout choice, and where things lie in the Charms layout.
- **Never:** photos, videos, caches, API keys, trusted certificates, recent searches and people, and other device settings.

Existing key names from older versions continue to sync.

### How it works

There are two documents, defined in `Derive/SyncDocuments.swift`:

- **Account** (`sync.account.<user id>`): trips, saved days, hidden suggestions, home location. The key has no server
  address, because one device may reach the same server at another address.
- **Shared** (`sync.shared`): the Home arrangement.

Every trip, day and setting has its own time stamp. The **ledger** is a local copy of what was last synced; comparing it with
the current values shows what changed here, and what was deleted. A sync pass does this for each document:

1. Read the local values, and stamp those that differ from the ledger.
2. Merge with the cloud's document, item by item; the newer stamp wins.
3. Write the result to the local stores, then to the ledger, then to the cloud.

A pass runs one second after a change, when the app becomes active, when it goes to the background with a change waiting, and
when iCloud reports a change. A document from a newer app version is left alone, and Settings says so.

`SyncStore` knows nothing about trips or spells. `AppModel.startSync` gives it four closures: read and apply, for the account
and for shared values. `SyncPreferences` does the shared half.

**When you add something that can change:** `TripStore` and `LibraryIndex` report their own changes. Changes to the Home
arrangement don't, so the view has to call `session.sync?.changed()` after saving
([finding 8](findings.md#8-every-view-that-edits-home-must-remember-to-sync)).

The reasons behind these choices are in the [sync plan](../icloud-sync-plan.md).
