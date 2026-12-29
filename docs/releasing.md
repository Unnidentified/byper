# Releasing

## Version numbers

Starting after `v3.2.4`, releases use plain dotted numbers with no `v` prefix (`MAJOR.MINOR.PATCH`, for example `3.2.5`, not `v3.2.5`). The git tag, release title, `docs/changelog.md` heading, `CFBundleShortVersionString` in `src/app/Info.plist`, and the `BYPER_VERSION` default in `pkg/build_pkg.sh` all share that exact string. Historical releases `v3.2.4` and earlier keep their existing `v`-prefixed tags untouched so published URLs and history stay intact.

`CFBundleVersion` is a monotonic plain integer that increments by 1 on every release (starting with the next release after `v3.2.4`), instead of duplicating `CFBundleShortVersionString`.

`src/app/Info.plist` is the single source of truth for the CLI. The Makefile reads `CFBundleShortVersionString` out of it and passes the value to the compiler as `BYPER_VERSION`, so `byper --help` reports the app version. There is no CLI version to bump by hand. `BYPER_VERSION=9.9.9 make all` overrides it for a test build, the same way `pkg/build_pkg.sh` honours the variable.

- **MAJOR** for a redesign, or for anything that breaks an install path, a CLI flag, a settings key, or the minimum macOS version.
- **MINOR** for new features that keep the old behaviour working.
- **PATCH** for fixes only.

## Pre-releases

Use `X.Y.Z-beta.N` first, then `X.Y.Z-rc.N` when the build is a candidate for the final tag (no `v` prefix). The GitHub pre-release flag carries the status. The title is exactly the tag, with no `(beta)` and no `-test` suffix.

A pre-release never becomes Latest. If one is abandoned, leave it published and do not reuse its number. The next attempt is `beta.N+1`.

A pre-release does not bump the cask. `Casks/byper.rb` keeps pointing at the last stable release for the whole beta and rc cycle, so `brew install --cask byper` never hands out a preview. The cask is bumped when the stable release is cut, not before.

When a `byper` change originates in or affects `Unnidentified/pathp` (`Vendor/byper/`), apply the change here as well, cut the corresponding tag or cumulative pre-release, and re-sync `pathp` via `./scripts/sync-byper.sh <tag>` so both repositories stay aligned.

## Branches

- `main` is always releasable. Everything on it has passed CI.
- `release/X.Y` is cut from `main` when a minor line still needs patches after the next minor has started. Fixes land there first and merge forward into `main`, never the other way round.
- Work branches are short lived and named `type/short-description`, where type is one of `feat`, `fix`, `docs`, `chore`, `ci`, `refactor`, `test`. They are squash merged and deleted once merged.
- Tags are never moved after a release is published. The one exception is a mistake caught the same day, and then the release notes say what changed.
- Open a separate GitHub issue for each distinct fix or feature item before changing code, and close it from the PR description with `Fixes #N` so every landed change stays tracked.

## Cutting a release

1. Bump `CFBundleShortVersionString` in `src/app/Info.plist` to `X.Y.Z`, increment `CFBundleVersion` to the next plain integer, and update the `BYPER_VERSION` default in `pkg/build_pkg.sh` to `X.Y.Z`.
2. Add the `## X.Y.Z` entry at the top of [changelog.md](changelog.md) using the release description template below. Place any lowercase release screenshots under `assets/releases/X.Y.Z/`. For UI changes, generate `#2c2c2c` background-free cutouts using [Showcase screenshots](#showcase-screenshots) below.
3. Verify the notes extract cleanly:

   ```bash
   python3 scripts/extract-changelog.py X.Y.Z
   ```

4. Build and package:

   ```bash
   make all
   ./pkg/build_pkg.sh
   mv byper-installer.pkg byper-installer-X.Y.Z.pkg
   mv byper-installer.dmg byper-installer-X.Y.Z.dmg
   shasum -a 256 byper-installer-X.Y.Z.pkg byper-installer-X.Y.Z.dmg > sha256sums.txt
   ```

5. Tag the merge commit on `main`, not the branch commit:

   ```bash
   git tag -a X.Y.Z -m "X.Y.Z"
   git push origin X.Y.Z
   ```

6. Publish the release with lowercase asset names (`byper-installer-X.Y.Z.pkg`, `byper-installer-X.Y.Z.dmg`, and lowercase `sha256sums.txt`), using the extracted changelog section as the body:

   ```bash
   python3 scripts/extract-changelog.py X.Y.Z > /tmp/release-notes.md
   gh release create X.Y.Z \
     byper-installer-X.Y.Z.pkg \
     byper-installer-X.Y.Z.dmg \
     sha256sums.txt \
     --title "X.Y.Z" \
     --notes-file /tmp/release-notes.md
   ```

   Alternatively, run the manual Build workflow in GitHub Actions with `version` set to `X.Y.Z` and `release` ticked (and `prerelease` ticked for beta or rc).
7. Update `Casks/byper.rb` in its own PR once the release URL resolves. Use the plain dotted download path `releases/download/#{version}/byper-installer-#{version}.pkg` (no `v` prefix for `3.2.5` and newer) and the `.pkg` hash from `sha256sums.txt`:

   ```bash
   grep ' byper-installer-X.Y.Z.pkg$' sha256sums.txt
   ruby -c Casks/byper.rb
   git add Casks/byper.rb
   git commit -m "chore: bump the cask to X.Y.Z"
   git push
   ```

   CI fails the PR if the cask version is ahead of `CFBundleShortVersionString` or if a version newer than `3.2.4` still carries a `v` prefix in its URL.

## Showcase screenshots

Visual release entries use a background-free `#2c2c2c` selection-pill cutout with layered drop shadows and preserved Display P3 metadata (`iCCP`, `cICP`, `pHYs`). This keeps before/after comparisons crisp on both light and dark GitHub themes without wallpaper clutter.

Dependencies on macOS:

- `python3` with `numpy` and `Pillow`
- `swiftc` from Xcode Command Line Tools (compiles `scripts/render_shell_mask.swift` into a cached temp binary)

Capture conditions:

- Use a flat, predictable menu bar wallpaper (for example `#18181a` for dark or `#f1f1f1` for light) when taking source captures so the pill edge, battery track, and terminal nub separate cleanly from the background.
- Keep `byper` in the same battery/state view when pairing before and after captures where possible, and save lowercase files under `assets/releases/<version>/`.

Commands:

- Standard `3.2.6+` cutout with a matching flat light capture for exact symmetric pill mask extraction:

  ```bash
  ./scripts/make_release_cutout.py source-dark.png assets/releases/X.Y.Z/popover-after.png \
    --pill-from-light source-light.png \
    --debug-zoom /tmp/zoom-after.png
  ```

- Single capture on a flat or busy wallpaper (uses the supersampled analytic capsule when no flat menu bar is detected, or force it with `--analytic-pill`):

  ```bash
  ./scripts/make_release_cutout.py source-dark.png assets/releases/X.Y.Z/popover-after.png \
    --analytic-pill \
    --debug-zoom /tmp/zoom-after.png
  ```

- Pre-`3.2.6` "before" screenshot (`tr=5` continuous, `br=26` circular):

  ```bash
  ./scripts/make_release_cutout.py old-popover-dark.png assets/releases/X.Y.Z/popover-before.png \
    --legacy --analytic-pill \
    --debug-zoom /tmp/zoom-before.png
  ```

The script automatically enforces `max_border_alpha == 0.0` (so shadows never clip) and asserts that source `iCCP`, `cICP`, and `pHYs` chunks survive verbatim in the output PNG. `--shell-width` defaults to `231` (`244` with `--legacy`). Always inspect the `--debug-zoom` sheet on `#ffffff`, `#0d1117`, and checkerboard before committing. Useful overrides include `--target-pill-hex`, `--src-pill-rgb`, `--battery-state` (`auto`, `bypass`, `charging`, `low-power`, `low-battery`, `idle`), `--shell-rect x,y,w,h`, `--notch-x`, and `--pill-box x,y,w,h`.

## Release notes template

Every release description lives in [changelog.md](changelog.md) under `## <version>` and is extracted straight into the GitHub Release body:

```markdown
#### app:
- <user-visible change, in plain words> ([#<PR>](https://github.com/Unnidentified/byper/pull/<PR>))

</br>

| <before caption> | <after caption> |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/<version>/popover-before.png" width="320" alt="<what it shows>" /> | <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/<version>/popover-after.png" width="320" alt="<what it shows>" /> |

#### repo:
* <PR title> by @Unnidentified in [#<PR>](https://github.com/Unnidentified/byper/pull/<PR>)

> Full Changelog: [<previous>...<version>](https://github.com/Unnidentified/byper/compare/<previous>...<version>)
```

- `#### app:` lists only user-visible app and CLI features, fixes, and behaviour changes in plain words, each linked to its PR. Leave out pure repo housekeeping.
- Include `</br>` and the centered two-column screenshot table only when the release has visual changes; omit both when there is nothing visual to show. All release screenshot files live in `assets/releases/<version>/` with lowercase filenames, rendered with `scripts/make_release_cutout.py` in the `#2c2c2c` background-free cutout style.
- `#### repo:` lists every merged PR and commit in the release (both app changes and repo housekeeping such as docs, chore, ci, refactor, and test) using its PR title or commit message: `* <PR title> by @Unnidentified in [#<PR>](https://github.com/Unnidentified/byper/pull/<PR>)`.
- End with `> Full Changelog: [<previous>...<version>](https://github.com/Unnidentified/byper/compare/<previous>...<version>)`.
- No em dashes, no en dashes, and no emoji anywhere.

## History

Some releases before 3.0.0 did not follow the scheme above. Releases `v3.2.4` and earlier retain their original `v`-prefixed tags so existing links and cask pins stay valid.

| Old | New |
|---|---|
| `v2.1.0 (beta)` | `v2.1.0-beta.1` |
| `v2.2.0 (beta)` | `v2.2.0-beta.1` |
| `v2.5.0-test` | `v3.0.0-beta.1` |
| `v2.2.5`, `v2.2.6`, `v2.2.7`, `v2.2.8`, `v2.2.9` | unchanged |
| `v2.3.0`, `v2.3.1`, `v2.4.0`, `v2.4.1` | unchanged |

`v2.5.0-test` was the first Liquid Glass build. It is a preview of the 3.0.0 redesign, so it became `v3.0.0-beta.1`. There was never a 2.5.0.
