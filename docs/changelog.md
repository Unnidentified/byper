# Changelog

What changed in each release of byper, newest first.

Starting after `v3.2.4`, versions use plain dotted numbers with no `v` prefix (for example `3.2.5`, not `v3.2.5`), and each entry is written in the release description template from [releasing.md](releasing.md): `#### app:` changes first, optional centered visual table in `assets/releases/<version>/` when there are visual changes, then the full `#### repo:` PR list and compare link. `scripts/extract-changelog.py` pulls the matching `## <version>` section directly into the GitHub Release body so the changelog and release notes never drift apart. Historical releases `v3.2.4` and earlier keep their original `v` tags untouched.

## 3.2.5

#### app:
- Routed `-h` to help instead of engaging bypass, added `byper json power`, escaped JSON strings, rejected invalid `byper caffeinate app` bundle IDs, added `lpm` usage text with readback polling, and kept the terminal dashboard clean on `SIGHUP` ([#73](https://github.com/Unnidentified/byper/pull/73))
- Fixed `byper off` hanging for 85s and failing at 100% charged (`ncr: 0x00400001`), and labeled `0x00400001` as `Battery Fully Charged` instead of `Thermal Throttle (Too Hot)` ([#73](https://github.com/Unnidentified/byper/pull/73))
- Fixed master-slider mid-apply cancel/restore dropping bypass, reconciled charging state from SMC-backed telemetry while IORegistry lags after `byper off`, removed the unsafe `unlink` on `/tmp/byp_lldb.lock`, and fixed `AppDelegate` temporary pointer UB, `willSleepNotification` registration, non-blocking CLI pipe reads, and `exportSessionLog` threading ([#73](https://github.com/Unnidentified/byper/pull/73))
- Stacked the Settings `Logger` row above a full-width `Export CSV` button with `Live session CSV` subtitle so labels never wrap or clip ([#73](https://github.com/Unnidentified/byper/pull/73))
- Synced zsh and bash completions, hardened `byper-installer`, `pkg/` scripts, `install.sh`, and `uninstall.sh`, added SMC type/size checks, sanitized `execve` environments, and added `O_CLOEXEC`/`O_EXCL`/`fchown` protections ([#73](https://github.com/Unnidentified/byper/pull/73))

</br>

| Menu bar popover | Settings logger row |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.2.5/menubar-collapsed.png" width="260" alt="Menu bar pill and collapsed popover at 100 percent charged on AC" /> | <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.2.5/settings-logger.png" width="260" alt="Expanded Settings panel showing unwrapped Logger row and full-width Export CSV button" /> |

#### repo:
* chore: prepare 3.2.5 release by @Unnidentified in [#74](https://github.com/Unnidentified/byper/pull/74)
* fix: harden engine, fix ui races, and align repo by @Unnidentified in [#73](https://github.com/Unnidentified/byper/pull/73)
* chore: bump the cask to 3.2.4 by @Unnidentified in [#72](https://github.com/Unnidentified/byper/pull/72)

> Full Changelog: [v3.2.4...3.2.5](https://github.com/Unnidentified/byper/compare/v3.2.4...3.2.5)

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
