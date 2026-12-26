# Changelog

What changed in each release of byper, newest first.

Starting after `v3.2.4`, versions use plain dotted numbers with no `v` prefix (for example `3.2.5`, not `v3.2.5`), and each entry is written in the release description template from [releasing.md](releasing.md): `#### app:` changes first, optional centered visual table in `assets/releases/<version>/` when there are visual changes, then the full `#### repo:` PR list and compare link. `scripts/extract-changelog.py` pulls the matching `## <version>` section directly into the GitHub Release body so the changelog and release notes never drift apart. Historical releases `v3.2.4` and earlier keep their original `v` tags untouched.

## v3.2.4

#### app:
- Fixed AppleSMC `B0AC` signed 16-bit byte order (little-endian instead of big-endian), resolving wildly inflated battery wattage readings (such as `362.9W` on battery) and wrong charging-state detection whenever current is non-zero ([#71](https://github.com/Unnidentified/byper/pull/71))
- Documented how charge bypass behaves when an underpowered USB-PD charger cannot cover peak system load ([#71](https://github.com/Unnidentified/byper/pull/71))

#### repo:
* fix: decode B0AC little-endian and resolve open issues by @Unnidentified in [#71](https://github.com/Unnidentified/byper/pull/71)
* docs: remove code of conduct and refresh ui showcase by @Unnidentified in [#67](https://github.com/Unnidentified/byper/pull/67)
* docs: refresh docs and community files by @Unnidentified in [#66](https://github.com/Unnidentified/byper/pull/66)
* chore: bump the cask to 3.2.3 by @Unnidentified in [#65](https://github.com/Unnidentified/byper/pull/65)

> Full Changelog: [v3.2.3...v3.2.4](https://github.com/Unnidentified/byper/compare/v3.2.3...v3.2.4)

## v3.2.3

#### app:
- Matched the native menu bar battery pill proportions, continuous squircle corners, and semibold digits to the system battery icon, added a charging bolt next to the percentage, and improved dark-bar digit legibility in coloured states ([#63](https://github.com/Unnidentified/byper/pull/63))
- Replaced withdrawn release `3.2.2`

#### repo:
* docs: update menu bar icon showcase by @Unnidentified in [#64](https://github.com/Unnidentified/byper/pull/64)
* fix: match menu bar pill and add bolt by @Unnidentified in [#63](https://github.com/Unnidentified/byper/pull/63)

> Full Changelog: [v3.2.1...v3.2.3](https://github.com/Unnidentified/byper/compare/v3.2.1...v3.2.3)

## Earlier releases

Releases `v3.2.1` and earlier predate this changelog format and remain published on the [GitHub Releases](https://github.com/Unnidentified/byper/releases) page with their original `v`-prefixed tags untouched.
