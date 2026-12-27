# Photos that aren't uploaded yet

A photo you just took is missing from SpellBook until some app has uploaded it to the server. So SpellBook also shows the
recent photos and videos of this phone that the server doesn't have, with a small icon (`icloud.slash`) in the bottom
right corner. SpellBook doesn't upload; use the official Immich app for that.

## Rules

- The last 30 days of Apple Photos, without hidden photos and albums shared with you.
- A photo counts as uploaded when the server has a file with the SHA-1 of its original or its edited version. It doesn't
  matter which app uploaded it, and Trash counts too.
- Files are read once; their checksums are saved per account in Application Support. Files that are only in iCloud are
  read on Wi-Fi only, and don't show until then.
- Once the server has had a photo, SpellBook remembers that. A photo deleted on the server later doesn't come back.
- Without a connection, the photos that were missing at the last check show, and photos taken since then.
- They show in All photos, Home's recent photos and the photo page. The spells, trips and search don't see them.
- They can be opened, zoomed, played, shared and deleted. Favorite and the spells of the photo page are off.
- Delete takes the photo out of Apple Photos, after iOS's own question. It stays in Recently Deleted there for up to 30
  days; there is no Undo in SpellBook. If the server got a copy since the last check, that goes to Trash too.
- Checked when the app opens, when the network changes, once a minute on Home and All photos, on pull to refresh and when
  Apple Photos changes.
- No access to Apple Photos: the app works as before.

## Server

`POST /search/metadata` with `filter.checksum.in`, at most 100 photos at a time. It needs `asset.read`, which the app needs
anyway. (`/assets/bulk-upload-check` would need `asset.upload`.)

A photo in the server's Locked folder can't be recognized: an API key can't see it, so it shows as not uploaded.

## Code

- `PhonePhotoStore`: which photos are missing, and what is remembered.
- `PhoneLibrary`: the phone's recent photos and their checksums; tests use a stand-in.
- `TimelineStore.shownBuckets` and `TimelineBucket.shown`: the server's months with the phone's photos laid among them.
  `buckets` and `assets` stay the server's, so the saved months and the library index never contain a phone photo.
- `PhoneMedia`: pictures, videos and files. IDs start with `phone:`, and `ImagePipeline` and the player look for that.
