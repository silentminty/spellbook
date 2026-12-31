# Releasing

How SpellBook gets its version numbers, tags and GitHub Releases. Decided 2026-12-31. It applies to everyone who makes a
release, coding agents included.

## Version numbers

| Change | Version |
|---|---|
| A new spell, a redesign or another new feature | 1.2, 1.3, … |
| Fixes only | 1.2.1, 1.2.2, … |
| The app becomes something else | 2.0 |

- A version keeps its number through all of its betas, until it is on the App Store.
- The build number goes up by one with every upload and never starts again, not even with a new version.
- Both are in `SpellBook.xcodeproj/project.xcproj`: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`.

## Tags

| What | Tag | Commit |
|---|---|---|
| A TestFlight upload | `v1.2-beta.6` (6 is the build number) | the one that was uploaded |
| An App Store release | `v1.2` | the one Apple approved, so the same as its last beta |

- Tag after the upload, so a tag always means "this is what people got".
- Use annotated tags: `git tag -a v1.2-beta.6 <commit> -m "SpellBook 1.2, build 6 (TestFlight)"`.
- Push one tag at a time by name, never with `--tags`.
- Never move, reuse or delete a tag that is on GitHub. A bad build gets a new build number and a new tag.
- Builds before `v1.1-beta.5` have no tags, and don't get them later.

## GitHub Releases

- **Every App Store version** gets one.
- **The first tagged beta of a version** gets one too, marked as a pre-release. Later betas only get a tag.
- No app file is attached: link to TestFlight or the App Store. GitHub adds the source code itself.
- There is no separate changelog file. The Releases page is the changelog.

The text, in this order:

1. One sentence on what this version is, and where to get it.
2. **New:** the three things from the version's entry in `WhatsNew.log`, the main one first ([what's new](whats-new.md)).
3. **Fixed:** what people would notice. Leave it out when there is nothing.
4. **Needs:** the iOS version, and the Immich version it was tested with.
5. The line that SpellBook isn't affiliated with Immich or FUTO.

## Branches

- Release from `main`. It is the only lasting branch.
- Only work that would leave the app half-finished for days gets a branch of its own. Merge it when it is done, then delete
  it.
- An urgent fix while `main` has unfinished work: branch from the App Store version's tag, fix it there, release it as
  1.2.1, and merge the fix back into `main`.

## Each release, in order

1. Set the version (when it is a new one) and the next build number.
2. For a new App Store version with features, add its entry to `WhatsNew.log`. A version with only fixes needs none.
3. Run the full unit tests.
4. Commit as `Project: build 6`, or `Project: version 1.2` when the version changes too.
5. Upload the build from that commit.
6. Tag that commit, then push the branch and the tag.
7. Write the GitHub Release if this build gets one.
8. When Apple approves a build for the App Store and it is out, tag its commit `v1.2` and publish the release.

Uploads, pushes to `main`, tags and GitHub Releases are public and hard to take back. A coding agent does them only when the
maintainer asks.
