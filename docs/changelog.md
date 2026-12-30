# Changelog

What changed in each release of byper, newest first.

Starting after `v3.2.4`, versions use plain dotted numbers with no `v` prefix (for example `3.2.5`, not `v3.2.5`), and each entry is written in the release description template from [releasing.md](releasing.md): `#### app:` changes first, optional centered visual table in `assets/releases/<version>/` when there are visual changes, then the full `#### repo:` PR and commit list and compare link. `scripts/extract-changelog.py` pulls the matching `## <version>` section directly into the GitHub Release body so the changelog and release notes never drift apart. Historical releases `v3.2.4` and earlier keep their original `v` tags untouched.

## 3.3.2

#### app:
- Kept active app windows focused when opening the popover (skipping `makeKey()` on `ByperPopoverPanel` when another window in the same app is already key) and handled Escape via a local key monitor while non-key ([#101](https://github.com/Unnidentified/byper/pull/101))
- Switched the popover's outer shell tint from warm brown to neutral frosted grey (`#333432` at `0.48` clear / `0.62` dark, `#333333` solid fallback on macOS 11 to 25 or Reduce Transparency), keeping the inner card (`#291C16`), slider, graph, and controls unchanged ([#103](https://github.com/Unnidentified/byper/pull/103))
- Added a smooth `0.14` s fade-out animation on popover close (`0` s with Reduce Motion) with generation guards against rapid toggle races ([#108](https://github.com/Unnidentified/byper/pull/108))
- Dismissed the invisible `1x1` `NSPopover` anchor immediately on close so the menu bar selection pill clears cleanly without lingering during the panel fade-out ([#110](https://github.com/Unnidentified/byper/pull/110))
- Bypassed fade-out dismissal when switching directly between a host coordinator status item and the popover, deferring sibling mouseDown dismissal until mouseUp ([#118](https://github.com/Unnidentified/byper/pull/118))

</br>

| Before (`3.3.1`) | After (`3.3.2`) |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.3.2/popover-before.png" width="320" alt="Background-free cutout of the byper 3.3.1 popover with the warm brown tinted Liquid Glass outer shell" /> | <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.3.2/popover-after.png" width="320" alt="Background-free cutout of the byper 3.3.2 popover with the neutral frosted grey Liquid Glass outer shell" /> |

#### repo:
* docs: fix Project layout heading indentation by @Unnidentified in [#120](https://github.com/Unnidentified/byper/pull/120)
* fix: bypass popover fade on sibling menu switch by @Unnidentified in [#118](https://github.com/Unnidentified/byper/pull/118)
* chore: bump the cask to 3.3.2 by @Unnidentified in [#116](https://github.com/Unnidentified/byper/pull/116)
* chore: prepare 3.3.2 release by @Unnidentified in [#114](https://github.com/Unnidentified/byper/pull/114)
* docs: refresh ui showcase and stale docs by @Unnidentified in [#112](https://github.com/Unnidentified/byper/pull/112)
* fix: dismiss popover pill immediately on close by @Unnidentified in [#110](https://github.com/Unnidentified/byper/pull/110)
* fix: add smooth fade-out animation to GlassPopover by @Unnidentified in [#108](https://github.com/Unnidentified/byper/pull/108)
* docs: require per-item GitHub issues and Fixes links by @Unnidentified in [#107](https://github.com/Unnidentified/byper/pull/107)
* docs: note syncing pathp changes back to byper by @Unnidentified in [#104](https://github.com/Unnidentified/byper/pull/104)
* fix: use neutral frosted grey for popover shell by @Unnidentified in [#103](https://github.com/Unnidentified/byper/pull/103)
* ci: run security checks on macos-15-intel by @Unnidentified in [#102](https://github.com/Unnidentified/byper/pull/102)
* fix: keep active window focused when popover opens by @Unnidentified in [#101](https://github.com/Unnidentified/byper/pull/101)

> Full Changelog: [3.3.1...3.3.2](https://github.com/Unnidentified/byper/compare/3.3.1...3.3.2)

## 3.3.1

#### app:
- Fixed IEEE-754 float truncation in `BatteryMonitor` that flipped battery percentage between adjacent integers (for example `58` -> `57` -> `58`) and synced menu bar pill percentage updates immediately with the popover header ([#99](https://github.com/Unnidentified/byper/pull/99))
- Added `statusItemScreenFrame`, `openPopover()`, and `closePopover()` on `ByperHostController` so host apps can coordinate same-process menu bar dropdown dismissal and single-click switching ([#99](https://github.com/Unnidentified/byper/pull/99))

#### repo:
* fix: prevent battery percentage float truncation by @Unnidentified in [#99](https://github.com/Unnidentified/byper/pull/99)
* docs: rename shell variable to fix doc link check by @Unnidentified in [#98](https://github.com/Unnidentified/byper/pull/98)
* docs: note local CI fallback when runners stall by @Unnidentified in [#97](https://github.com/Unnidentified/byper/pull/97)
* chore: fold 3.3.1 into 3.3.0 by @Unnidentified in [#96](https://github.com/Unnidentified/byper/pull/96)

> Full Changelog: [3.3.0...3.3.1](https://github.com/Unnidentified/byper/compare/3.3.0...3.3.1)

## 3.3.0

#### app:
- Added hostability seams so byper can run standalone or as an isolated module inside a host app: injected `UserDefaults`, login-item management, and quit callbacks into `BatteryMonitor` with idempotent `shutdown()` teardown ([#86](https://github.com/Unnidentified/byper/pull/86))
- Decoupled App Intents from `AppDelegate` via `ByperIntentsBridge.monitorProvider` ([#87](https://github.com/Unnidentified/byper/pull/87))
- Fixed `ToggleBypassIntent` failing to compile on older Swift compilers (such as macOS 15 CI runners) due to a ternary string literal passed to `IntentDialog` ([#93](https://github.com/Unnidentified/byper/pull/93))
- Extracted `ByperHostController` from `AppDelegate` to manage the status item, popover, hotkey, appearance observer, App Nap activity, one-time font registration, and termination cleanup without mutating app activation policy ([#88](https://github.com/Unnidentified/byper/pull/88))
- Added `install-cli-only <cli-src>` mode to `byper-installer` (installing only `/usr/local/bin/byper` `root:wheel` `4755` plus `byp` and `chbypass` symlinks without touching `/Applications/byper.app`), plus `CLIEngineBridge.helperInstaller`, `allowInstallPrompts`, and strict SUID-root checking via `isCliSuidRoot` ([#89](https://github.com/Unnidentified/byper/pull/89))
- Added a per-uid GUI presence lockfile (`/tmp/byp_gui.<uid>.lock` and `/tmp/byp_gui.<uid>.pid`) honored by `byper auto run` and the caffeinate orphan reaper, plus `standaloneAppRunning()` and runtime cleanup in `Casks/byper.rb` ([#90](https://github.com/Unnidentified/byper/pull/90))
- Replaced checkmark glyphs in CLI and app output with ASCII `[ok]` ([#85](https://github.com/Unnidentified/byper/pull/85))

#### repo:
* fix: avoid ternary IntentDialog literal conversion by @Unnidentified in [#93](https://github.com/Unnidentified/byper/pull/93)
* feat: track active host with per-uid gui lockfile by @Unnidentified in [#90](https://github.com/Unnidentified/byper/pull/90)
* feat: add cli-only installer mode and helper hooks by @Unnidentified in [#89](https://github.com/Unnidentified/byper/pull/89)
* refactor: extract ByperHostController from AppDelegate by @Unnidentified in [#88](https://github.com/Unnidentified/byper/pull/88)
* refactor: decouple intents from AppDelegate by @Unnidentified in [#87](https://github.com/Unnidentified/byper/pull/87)
* refactor: inject UserDefaults and quit hooks into monitor by @Unnidentified in [#86](https://github.com/Unnidentified/byper/pull/86)
* fix: replace checkmark glyphs with ASCII ok by @Unnidentified in [#85](https://github.com/Unnidentified/byper/pull/85)
* chore: update 3.2.6 cask checksum by @Unnidentified in [#84](https://github.com/Unnidentified/byper/pull/84)

> Full Changelog: [3.2.6...3.3.0](https://github.com/Unnidentified/byper/compare/3.2.6...3.3.0)

## 3.2.6

#### app:
- Switched the popover host to a native `.transient` `NSPopover` so the menu bar selection pill matches macOS across light and dark wallpapers, while hiding `NSPopoverFrame`'s stock chrome to keep the custom Liquid Glass shell ([#78](https://github.com/Unnidentified/byper/pull/78))
- Gave both the outer shell and inner card a minimal `1` pt rounded top-right corner, matched the outer bottom-right corner radius to the inner card (`15`), and centered a bold height-matched power button in the top-right corner `14pt` clear of the percentage ([#78](https://github.com/Unnidentified/byper/pull/78))
- Fixed popover vertical bounce when expanding and collapsing sections by disabling `NSHostingController` auto-sizing, removing staggered `refit()` timers, and driving resize and top-edge pinning synchronously from `PopoverSizeKey` ([#78](https://github.com/Unnidentified/byper/pull/78))
- Fixed clicks on the bottom third of the status-item pill (`y=22..32`) and same-click `.transient` close-then-reopen flicker on the menu bar icon ([#78](https://github.com/Unnidentified/byper/pull/78))
- Fixed the thermal graph freezing for a split second before closing on a second click of the menu bar battery icon ([#78](https://github.com/Unnidentified/byper/pull/78))
- Narrowed the popover shell to `231 pt` with a `26 pt` master slider rail, equal `8 pt` side gaps, and a concentric `18 pt` knob (`4 pt` from the cap and sides), keeping the `178 pt` card untouched and the progress line inset at `11 pt` to stay clear of the top-left corner curve; updated `3.2.6` same day with rebuilt installers and refreshed `after` showcase ([#83](https://github.com/Unnidentified/byper/pull/83))

</br>

| Before (`3.2.5`) | After (`3.2.6`) |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.2.6/popover-before.png" width="320" alt="Background-free cutout of the byper 3.2.5 popover with the old narrower pill, 5 pt top-right corner, 26 pt bottom-right corner, and smaller power icon" /> | <img src="https://raw.githubusercontent.com/Unnidentified/byper/main/assets/releases/3.2.6/popover-after.png" width="320" alt="Background-free cutout of the byper 3.2.6 popover with the native selection pill, 26 pt rail, equal 8 pt side gaps, concentric 18 pt knob, 1 pt top-right corner, 15 pt bottom-right corner, and bold height-matched power icon" /> |

#### repo:
* feat: narrow popover rail and equalize side gaps by @Unnidentified in [#83](https://github.com/Unnidentified/byper/pull/83)
* docs: add cutout tooling and refresh ui showcase by @Unnidentified in [#82](https://github.com/Unnidentified/byper/pull/82)
* docs: use PR titles and commits in repo release notes by @Unnidentified in [#81](https://github.com/Unnidentified/byper/pull/81)
* docs: duplicate app entries into repo release notes by @Unnidentified in [#80](https://github.com/Unnidentified/byper/pull/80)
* chore: bump the cask to 3.2.6 by @Unnidentified in [#79](https://github.com/Unnidentified/byper/pull/79)
* fix: use native popover, align corners, and lock resize by @Unnidentified in [#78](https://github.com/Unnidentified/byper/pull/78)
* Restore license heading in README by @Unnidentified in [c87b1ee](https://github.com/Unnidentified/byper/commit/c87b1ee)
* Update some content layouts in the README by @Unnidentified in [40428d8](https://github.com/Unnidentified/byper/commit/40428d8)
* docs: restyle historical release entries by @Unnidentified in [#77](https://github.com/Unnidentified/byper/pull/77)
* docs: remove visuals from 3.2.5 release notes by @Unnidentified in [#76](https://github.com/Unnidentified/byper/pull/76)
* chore: bump the cask to 3.2.5 by @Unnidentified in [#75](https://github.com/Unnidentified/byper/pull/75)

> Full Changelog: [3.2.5...3.2.6](https://github.com/Unnidentified/byper/compare/3.2.5...3.2.6)

## 3.2.5

#### app:
- Routed `-h` to help instead of engaging bypass, added `byper json power`, escaped JSON strings, rejected invalid `byper caffeinate app` bundle IDs, added `lpm` usage text with readback polling, and kept the terminal dashboard clean on `SIGHUP` ([#73](https://github.com/Unnidentified/byper/pull/73))
- Fixed `byper off` hanging for 85s and failing at 100% charged (`ncr: 0x00400001`), and labeled `0x00400001` as `Battery Fully Charged` instead of `Thermal Throttle (Too Hot)` ([#73](https://github.com/Unnidentified/byper/pull/73))
- Fixed master-slider mid-apply cancel/restore dropping bypass, reconciled charging state from SMC-backed telemetry while IORegistry lags after `byper off`, removed the unsafe `unlink` on `/tmp/byp_lldb.lock`, and fixed `AppDelegate` temporary pointer UB, `willSleepNotification` registration, non-blocking CLI pipe reads, and `exportSessionLog` threading ([#73](https://github.com/Unnidentified/byper/pull/73))
- Stacked the Settings `Logger` row above a full-width `Export CSV` button with `Live session CSV` subtitle so labels never wrap or clip ([#73](https://github.com/Unnidentified/byper/pull/73))
- Synced zsh and bash completions, hardened `byper-installer`, `pkg/` scripts, `install.sh`, and `uninstall.sh`, added SMC type/size checks, sanitized `execve` environments, and added `O_CLOEXEC`/`O_EXCL`/`fchown` protections ([#73](https://github.com/Unnidentified/byper/pull/73))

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
* delete comments from codebox in README by @Unnidentified in [6d42d15](https://github.com/Unnidentified/byper/commit/6d42d15)
* Update README to improve phrasing of an explanation by @Unnidentified in [0f479d0](https://github.com/Unnidentified/byper/commit/0f479d0)
* Update UI README with image layout changes by @Unnidentified in [85f450e](https://github.com/Unnidentified/byper/commit/85f450e)
* Update README uninstall instructions by @Unnidentified in [9491b2e](https://github.com/Unnidentified/byper/commit/9491b2e)
* docs: remove code of conduct and refresh ui showcase by @Unnidentified in [#67](https://github.com/Unnidentified/byper/pull/67)
* docs: refresh docs and community files by @Unnidentified in [#66](https://github.com/Unnidentified/byper/pull/66)
* chore: bump the cask to 3.2.3 by @Unnidentified in [#65](https://github.com/Unnidentified/byper/pull/65)

> Full Changelog: [v3.2.3...v3.2.4](https://github.com/Unnidentified/byper/compare/v3.2.3...v3.2.4)

## v3.2.3

#### app:
- Matched the menu bar battery pill proportions (25.5 by 12 pt, continuous squircle corners), semibold digits, and charging bolt to the system battery icon, and raised dark-bar track brightness in coloured states for legibility ([#63](https://github.com/Unnidentified/byper/pull/63))
- Hardened SUID privilege boundaries and installer safety ([#57](https://github.com/Unnidentified/byper/pull/57))
- Replaced withdrawn release `3.2.2`

#### repo:
* chore: bump the version to 3.2.3 by @Unnidentified in [460bf5f](https://github.com/Unnidentified/byper/commit/460bf5f)
* docs: update menu bar icon showcase by @Unnidentified in [#64](https://github.com/Unnidentified/byper/pull/64)
* fix: match menu bar pill proportions, weight, and charging bolt by @Unnidentified in [#63](https://github.com/Unnidentified/byper/pull/63)
* chore: bump the cask to 3.2.2 by @Unnidentified in [#62](https://github.com/Unnidentified/byper/pull/62)
* chore: bump the version to 3.2.2 by @Unnidentified in [6b41963](https://github.com/Unnidentified/byper/commit/6b41963)
* fix: keep the menu bar digit legible over the coloured charge by @Unnidentified in [1a4c1b3](https://github.com/Unnidentified/byper/commit/1a4c1b3)
* update README to include requirements notice by @Unnidentified in [4b50a79](https://github.com/Unnidentified/byper/commit/4b50a79)
* Fix formatting issues in README.md by @Unnidentified in [350647a](https://github.com/Unnidentified/byper/commit/350647a)
* docs: add breathing room below the floated preview images by @Unnidentified in [#59](https://github.com/Unnidentified/byper/pull/59)
* docs: wrap the menu ui preview text around floated images by @Unnidentified in [#58](https://github.com/Unnidentified/byper/pull/58)
* fix: harden SUID privilege boundaries and installer safety by @Unnidentified in [#57](https://github.com/Unnidentified/byper/pull/57)
* docs: refresh the menu ui preview with the new captures by @Unnidentified in [#56](https://github.com/Unnidentified/byper/pull/56)
* docs: record that 3.2.0 was withdrawn to a pre-release by @Unnidentified in [#55](https://github.com/Unnidentified/byper/pull/55)

> Full Changelog: [v3.2.1...v3.2.3](https://github.com/Unnidentified/byper/compare/v3.2.1...v3.2.3)

## v3.2.1

#### app:
- Cleared the lid sleep switch on both the Homebrew uninstall and pkg Uninstall paths so removing byper restores sleep on lid close ([#52](https://github.com/Unnidentified/byper/pull/52))
- Resolved the console user's settings domain in privileged paths instead of root's empty domain ([#52](https://github.com/Unnidentified/byper/pull/52))

#### repo:
* chore: bump the cask to 3.2.1 by @Unnidentified in [#54](https://github.com/Unnidentified/byper/pull/54)
* chore: bump the version to 3.2.1 by @Unnidentified in [#53](https://github.com/Unnidentified/byper/pull/53)
* fix: clear the lid sleep flag on both uninstall paths by @Unnidentified in [#52](https://github.com/Unnidentified/byper/pull/52)

> Full Changelog: [v3.2.0-beta.1...v3.2.1](https://github.com/Unnidentified/byper/compare/v3.2.0-beta.1...v3.2.1)

## v3.2.0-beta.1

#### app:
- Kept the machine and built-in display awake with the lid shut when `On lid close` is armed ([#46](https://github.com/Unnidentified/byper/pull/46))
- Reaped the caffeinate child on stop, quit, and launch so killed runs never leak sleep assertions ([#49](https://github.com/Unnidentified/byper/pull/49))
- Removed the leftover package receipt and four `/tmp` runtime files on uninstall ([#48](https://github.com/Unnidentified/byper/pull/48))
- Renamed two popover chip abbreviations and matched every chip to the checkbox brown ([#45](https://github.com/Unnidentified/byper/pull/45))
- Pre-release renamed from `v3.2.0` to `v3.2.0-beta.1` on the same day

#### repo:
* chore: bump the cask to 3.2.0 by @Unnidentified in [#51](https://github.com/Unnidentified/byper/pull/51)
* chore: bump the version to 3.2.0 by @Unnidentified in [#50](https://github.com/Unnidentified/byper/pull/50)
* fix: reap the caffeinate child on stop, quit and launch by @Unnidentified in [#49](https://github.com/Unnidentified/byper/pull/49)
* fix: remove the leftover receipt and the four /tmp runtime files on uninstall by @Unnidentified in [#48](https://github.com/Unnidentified/byper/pull/48)
* ci: stop the squash commit reference doubling by @Unnidentified in [#47](https://github.com/Unnidentified/byper/pull/47)
* fix: keep the display on when the lid closes by @Unnidentified in [#46](https://github.com/Unnidentified/byper/pull/46)
* fix: rename two chip abbreviations and give every chip the checkbox brown by @Unnidentified in [#45](https://github.com/Unnidentified/byper/pull/45)
* docs: correct the stale cask line in the handoff by @Unnidentified in [#44](https://github.com/Unnidentified/byper/pull/44)

> Full Changelog: [v3.1.1...v3.2.0-beta.1](https://github.com/Unnidentified/byper/compare/v3.1.1...v3.2.0-beta.1)

## v3.1.1

#### app:
- Stable release carrying the combinable caffeinate conditions, row summary chips, powersave per-app picker, terminal monitor redraw fix, and bundle-derived version string from the `3.1.0` beta cycle ([#42](https://github.com/Unnidentified/byper/pull/42))
- Supersedes `v3.1.0-beta.1`, `v3.1.0-beta.2`, `v3.1.0-beta.3`, and withdrawn `v3.1.0`

#### repo:
* chore: bump the cask to 3.1.1 by @Unnidentified in [#43](https://github.com/Unnidentified/byper/pull/43)
* chore: bump the version to 3.1.1 by @Unnidentified in [#42](https://github.com/Unnidentified/byper/pull/42)
* docs: move the release comparison images into docs/images by @Unnidentified in [#41](https://github.com/Unnidentified/byper/pull/41)

> Full Changelog: [v3.1.0-beta.3...v3.1.1](https://github.com/Unnidentified/byper/compare/v3.1.0-beta.3...v3.1.1)

## v3.1.0-beta.3

#### app:
- Combined caffeinate conditions independently so bypass, lid close, charger, and per-app can all be armed at once ([#37](https://github.com/Unnidentified/byper/pull/37))
- Added abbreviated row summaries, soft brown square checkmarks, dimmed unchecked labels, powersave per-app submenu, and fixed per-app Low Power Mode release when switching to a windowless app ([#38](https://github.com/Unnidentified/byper/pull/38), [#40](https://github.com/Unnidentified/byper/pull/40))

#### repo:
* fix: abbreviate the popover row summaries and align the checkboxes by @Unnidentified in [#40](https://github.com/Unnidentified/byper/pull/40)
* chore: bump the cask to 3.1.0 by @Unnidentified in [#39](https://github.com/Unnidentified/byper/pull/39)
* fix: tighten the popover rows and soften the checkmarks by @Unnidentified in [#38](https://github.com/Unnidentified/byper/pull/38)
* feat: add combinable caffeinate conditions by @Unnidentified in [#37](https://github.com/Unnidentified/byper/pull/37)
* ci: harden the checks by @Unnidentified in [#36](https://github.com/Unnidentified/byper/pull/36)
* revise padding of menu UI description in README by @Unnidentified in [0056728](https://github.com/Unnidentified/byper/commit/0056728)
* revise padding of menu UI description in README by @Unnidentified in [11bb98c](https://github.com/Unnidentified/byper/commit/11bb98c)

> Full Changelog: [v3.1.0-beta.2...v3.1.0-beta.3](https://github.com/Unnidentified/byper/compare/v3.1.0-beta.2...v3.1.0-beta.3)

## v3.1.0-beta.2

#### app:
- Redrew each terminal monitor row in place so layout changes and short windows never leave stale frames or separator rules behind, and removed the noisy time-remaining estimate ([#35](https://github.com/Unnidentified/byper/pull/35))

#### repo:
* fix: redraw the monitor frame in place by @Unnidentified in [#35](https://github.com/Unnidentified/byper/pull/35)

> Full Changelog: [v3.1.0-beta.1...v3.1.0-beta.2](https://github.com/Unnidentified/byper/compare/v3.1.0-beta.1...v3.1.0-beta.2)

## v3.1.0

#### app:
- Combined caffeinate conditions independently so bypass, lid close, charger, and per-app can all be armed at once ([#37](https://github.com/Unnidentified/byper/pull/37))
- Tightened popover rows and softened checkmarks ([#38](https://github.com/Unnidentified/byper/pull/38))
- Withdrawn to a pre-release and superseded by `v3.1.1`

#### repo:
* chore: bump the cask to 3.1.0 by @Unnidentified in [#39](https://github.com/Unnidentified/byper/pull/39)
* fix: tighten the popover rows and soften the checkmarks by @Unnidentified in [#38](https://github.com/Unnidentified/byper/pull/38)
* feat: add combinable caffeinate conditions by @Unnidentified in [#37](https://github.com/Unnidentified/byper/pull/37)
* ci: harden the checks by @Unnidentified in [#36](https://github.com/Unnidentified/byper/pull/36)
* revise padding of menu UI description in README by @Unnidentified in [0056728](https://github.com/Unnidentified/byper/commit/0056728)
* revise padding of menu UI description in README by @Unnidentified in [11bb98c](https://github.com/Unnidentified/byper/commit/11bb98c)

> Full Changelog: [v3.1.0-beta.2...v3.1.0](https://github.com/Unnidentified/byper/compare/v3.1.0-beta.2...v3.1.0)

## v3.1.0-beta.1

#### app:
- Redesigned the terminal monitor layout with a clock, spinner, plain status sentence, battery bar, and power-flow rows ([#29](https://github.com/Unnidentified/byper/pull/29))
- Added caffeinate, session logger, and automation commands to the CLI ([#31](https://github.com/Unnidentified/byper/pull/31), [#32](https://github.com/Unnidentified/byper/pull/32))
- Shrank the popover to fit when the Byper row collapses ([#30](https://github.com/Unnidentified/byper/pull/30))
- Added the Homebrew cask ([#27](https://github.com/Unnidentified/byper/pull/27), [#28](https://github.com/Unnidentified/byper/pull/28)) and derived the CLI version from `Info.plist` ([#33](https://github.com/Unnidentified/byper/pull/33))

#### repo:
* chore: bump the version to 3.1.0 by @Unnidentified in [#34](https://github.com/Unnidentified/byper/pull/34)
* fix: derive the cli version from the app bundle by @Unnidentified in [#33](https://github.com/Unnidentified/byper/pull/33)
* feat: port the app features to the cli by @Unnidentified in [#32](https://github.com/Unnidentified/byper/pull/32)
* feat: redesign the terminal monitor by @Unnidentified in [#29](https://github.com/Unnidentified/byper/pull/29)
* fix: shrink the popover when the byper row collapses by @Unnidentified in [#30](https://github.com/Unnidentified/byper/pull/30)
* fix: fail the cask uninstall when files survive by @Unnidentified in [#28](https://github.com/Unnidentified/byper/pull/28)
* update Apple Silicon requirement to M1-M5 by @Unnidentified in [58ac90e](https://github.com/Unnidentified/byper/commit/58ac90e)
* feat: add a homebrew cask for the installer by @Unnidentified in [#27](https://github.com/Unnidentified/byper/pull/27)
* revise README content for clarity by @Unnidentified in [a6b3b9e](https://github.com/Unnidentified/byper/commit/a6b3b9e)
* docs: correct claims the source contradicts by @Unnidentified in [#26](https://github.com/Unnidentified/byper/pull/26)
* fix a typo in macOS's requirements section by @Unnidentified in [5ebfea0](https://github.com/Unnidentified/byper/commit/5ebfea0)
* rename CLI Commands to CLI Usage by @Unnidentified in [a975499](https://github.com/Unnidentified/byper/commit/a975499)
* clarify logger functionality in README by @Unnidentified in [2c51afa](https://github.com/Unnidentified/byper/commit/2c51afa)
* fix typo in settings dropdown description by @Unnidentified in [9ddbcec](https://github.com/Unnidentified/byper/commit/9ddbcec)
* improve README wording and formatting by @Unnidentified in [526a69e](https://github.com/Unnidentified/byper/commit/526a69e)
* docs: describe the panel rows, and correct claims the source contradicts by @Unnidentified in [#25](https://github.com/Unnidentified/byper/pull/25)
* docs: make the panel shot larger in the readme by @Unnidentified in [#24](https://github.com/Unnidentified/byper/pull/24)
* docs: size the panel shot in pixels so it fits its cell by @Unnidentified in [#23](https://github.com/Unnidentified/byper/pull/23)
* docs: drop the backdrop behind the panel shot by @Unnidentified in [#22](https://github.com/Unnidentified/byper/pull/22)
* Add files via upload by @Unnidentified in [4a4d584](https://github.com/Unnidentified/byper/commit/4a4d584)
* delete docs/images/popover-dark.png by @Unnidentified in [0fc16e8](https://github.com/Unnidentified/byper/commit/0fc16e8)
* docs: new panel shot in the readme, comparison re-rendered by @Unnidentified in [#21](https://github.com/Unnidentified/byper/pull/21)
* remove outdated/duplicates from README by @Unnidentified in [cc417d1](https://github.com/Unnidentified/byper/commit/cc417d1)
* fix: match the menu bar battery to the system icon by @Unnidentified in [#19](https://github.com/Unnidentified/byper/pull/19)
* Correct position of some installation instructions by @Unnidentified in [342a35c](https://github.com/Unnidentified/byper/commit/342a35c)

> Full Changelog: [v3.0.1...v3.1.0-beta.1](https://github.com/Unnidentified/byper/compare/v3.0.1...v3.1.0-beta.1)

## v3.0.1

#### app:
- Matched the menu bar battery corner radius (8.15 px), D-shaped nub, idle fill opacity, digit contrast, and dark-bar alphas to the system battery icon ([#18](https://github.com/Unnidentified/byper/pull/18), [#19](https://github.com/Unnidentified/byper/pull/19))
- Derived install paths at runtime and cleaned up the install and uninstall scripts ([#18](https://github.com/Unnidentified/byper/pull/18))

#### repo:
* chore: bump the version to 3.0.1 by @Unnidentified in [2df5732](https://github.com/Unnidentified/byper/commit/2df5732)
* docs: add the icon comparison to the readme by @Unnidentified in [ce91a8a](https://github.com/Unnidentified/byper/commit/ce91a8a)
* fix: match the menu bar battery to the system icon by @Unnidentified in [0bcb49f](https://github.com/Unnidentified/byper/commit/0bcb49f)
* update README with clearer bypass feature explanation by @Unnidentified in [2f42c70](https://github.com/Unnidentified/byper/commit/2f42c70)
* fix: match the menu bar digits and drop the hardcoded paths by @Unnidentified in [#18](https://github.com/Unnidentified/byper/pull/18)
* add reminder to check for updates before PR by @Unnidentified in [72073bf](https://github.com/Unnidentified/byper/commit/72073bf)
* update handoff.md to remove non-live features by @Unnidentified in [c837c10](https://github.com/Unnidentified/byper/commit/c837c10)
* fix link formatting in README by @Unnidentified in [d5a493a](https://github.com/Unnidentified/byper/commit/d5a493a)
* refine README content and formatting by @Unnidentified in [477ef20](https://github.com/Unnidentified/byper/commit/477ef20)
* docs: cut the rhetorical constructions and redraw the icon sheet by @Unnidentified in [#16](https://github.com/Unnidentified/byper/pull/16)
* docs: rewrite the handoff and bring the docs up to date by @Unnidentified in [#15](https://github.com/Unnidentified/byper/pull/15)
* clarify build process in README by @Unnidentified in [54c1bb6](https://github.com/Unnidentified/byper/commit/54c1bb6)
* fix formatting in readme by @Unnidentified in [f99e8c8](https://github.com/Unnidentified/byper/commit/f99e8c8)
* add byper pill preview image to README by @Unnidentified in [bf02eb2](https://github.com/Unnidentified/byper/commit/bf02eb2)
* docs: show the popover in the readme by @Unnidentified in [#14](https://github.com/Unnidentified/byper/pull/14)

> Full Changelog: [v3.0.0...v3.0.1](https://github.com/Unnidentified/byper/compare/v3.0.0...v3.0.1)

## v3.0.0

#### app:
- Restyled the popover as a continuous Liquid Glass borderless panel on macOS 26+ with a solid dark fallback for Reduce Transparency and older macOS ([#12](https://github.com/Unnidentified/byper/pull/12))
- Refined the notch radius, square top-right corner, sunken inner panel, top-bar inset, wider master slider, and fade-out close animation ([#13](https://github.com/Unnidentified/byper/pull/13))

#### repo:
* feat: polish the popover shell and cut 3.0.0 by @Unnidentified in [#13](https://github.com/Unnidentified/byper/pull/13)
* feat: restyle the popover as a Liquid Glass panel by @Unnidentified in [#12](https://github.com/Unnidentified/byper/pull/12)
* refine README for better clarity by @Unnidentified in [102cf8d](https://github.com/Unnidentified/byper/commit/102cf8d)
* remove 'Good Practices' section from README by @Unnidentified in [08d0a60](https://github.com/Unnidentified/byper/commit/08d0a60)
* docs: update the icon notes for the stock colours and smaller digits by @Unnidentified in [#11](https://github.com/Unnidentified/byper/pull/11)
* fix: reduce the battery pill digit height by @Unnidentified in [#10](https://github.com/Unnidentified/byper/pull/10)
* fix: match the stock battery pill colours for charging and low power by @Unnidentified in [#9](https://github.com/Unnidentified/byper/pull/9)
* docs: rewrite the docs and add an agent handoff by @Unnidentified in [#8](https://github.com/Unnidentified/byper/pull/8)
* fix: keep the battery pill digits legible on a light menu bar by @Unnidentified in [#7](https://github.com/Unnidentified/byper/pull/7)
* feat: draw the menu bar battery pill natively by @Unnidentified in [#6](https://github.com/Unnidentified/byper/pull/6)
* clean up formatting in README by @Unnidentified in [bd6fa19](https://github.com/Unnidentified/byper/commit/bd6fa19)
* rename 'features' in README by @Unnidentified in [3001a7b](https://github.com/Unnidentified/byper/commit/3001a7b)
* revise README for better clarity and instructions by @Unnidentified in [bc5d784](https://github.com/Unnidentified/byper/commit/bc5d784)
* Refine README content for clarity and structure by @Unnidentified in [ea305ab](https://github.com/Unnidentified/byper/commit/ea305ab)

> Full Changelog: [v2.4.1...v3.0.0](https://github.com/Unnidentified/byper/compare/v2.4.1...v3.0.0)

## v3.0.0-beta.1

#### app:
- Preview of the Liquid Glass borderless popover with a continuous shell and notch, sunken opaque inner card, and Reduce Transparency solid fallback (originally published as `v2.5.0-test`)

#### repo:
* feat: restyle the popover as a Liquid Glass panel by @Unnidentified in [3e2cb68](https://github.com/Unnidentified/byper/commit/3e2cb68)
* docs: point the handoff at the PR #10 merge by @Unnidentified in [23e836b](https://github.com/Unnidentified/byper/commit/23e836b)
* docs: update the icon notes for the stock colours and smaller digits by @Unnidentified in [fd1d3df](https://github.com/Unnidentified/byper/commit/fd1d3df)
* fix: reduce the battery pill digit height by @Unnidentified in [#10](https://github.com/Unnidentified/byper/pull/10)
* fix: match the stock battery pill colours for charging and low power by @Unnidentified in [#9](https://github.com/Unnidentified/byper/pull/9)
* docs: rewrite the docs and add an agent handoff by @Unnidentified in [#8](https://github.com/Unnidentified/byper/pull/8)
* fix: keep the battery pill digits legible on a light menu bar by @Unnidentified in [#7](https://github.com/Unnidentified/byper/pull/7)
* feat: draw the menu bar battery pill natively by @Unnidentified in [#6](https://github.com/Unnidentified/byper/pull/6)
* clean up formatting in README by @Unnidentified in [bd6fa19](https://github.com/Unnidentified/byper/commit/bd6fa19)
* rename 'features' in README by @Unnidentified in [3001a7b](https://github.com/Unnidentified/byper/commit/3001a7b)
* revise README for better clarity and instructions by @Unnidentified in [bc5d784](https://github.com/Unnidentified/byper/commit/bc5d784)
* Refine README content for clarity and structure by @Unnidentified in [ea305ab](https://github.com/Unnidentified/byper/commit/ea305ab)

> Full Changelog: [v2.4.1...v3.0.0-beta.1](https://github.com/Unnidentified/byper/compare/v2.4.1...v3.0.0-beta.1)

## v2.4.1

#### app:
- Kept menu bar battery pill digits legible on light menu bars and tinted digits with the active mode colour ([c6d8532](https://github.com/Unnidentified/byper/commit/c6d8532), [54249d6](https://github.com/Unnidentified/byper/commit/54249d6))
- Tagged releases on the exact built commit ([3b32da7](https://github.com/Unnidentified/byper/commit/3b32da7))

#### repo:
* fix: tint the battery pill digits with the active mode colour by @Unnidentified in [54249d6](https://github.com/Unnidentified/byper/commit/54249d6)
* fix: keep the battery pill digits legible on a light menu bar by @Unnidentified in [c6d8532](https://github.com/Unnidentified/byper/commit/c6d8532)
* fix: tag releases on the commit that was built by @Unnidentified in [3b32da7](https://github.com/Unnidentified/byper/commit/3b32da7)

> Full Changelog: [v2.4.0...v2.4.1](https://github.com/Unnidentified/byper/compare/v2.4.0...v2.4.1)

## v2.4.0

#### app:
- Replaced PNG battery icon sets with a native 12 pt code-drawn pill featuring proportional digits, D-shaped nub, whole-unit fill steps, and menu bar inversion ([5d8066d](https://github.com/Unnidentified/byper/commit/5d8066d))
- Fixed status item highlight blinking when opening the popover ([9c2f579](https://github.com/Unnidentified/byper/commit/9c2f579))
- Stripped legacy `VANILLA` build guards and added GitHub Actions CI and manual builds ([#3](https://github.com/Unnidentified/byper/pull/3), [#4](https://github.com/Unnidentified/byper/pull/4), [#5](https://github.com/Unnidentified/byper/pull/5))

#### repo:
* chore: bump the default package version to 2.4.0 by @Unnidentified in [8c29cfa](https://github.com/Unnidentified/byper/commit/8c29cfa)
* fix: keep the compile check running on large diffs by @Unnidentified in [f9cccab](https://github.com/Unnidentified/byper/commit/f9cccab)
* fix: stop the menu bar highlight blinking on click by @Unnidentified in [9c2f579](https://github.com/Unnidentified/byper/commit/9c2f579)
* feat: draw the menu bar battery pill natively by @Unnidentified in [5d8066d](https://github.com/Unnidentified/byper/commit/5d8066d)
* ci: make the build manual and gate PRs on tests by @Unnidentified in [#5](https://github.com/Unnidentified/byper/pull/5)
* Refactor README for clarity and formatting by @Unnidentified in [72b5d68](https://github.com/Unnidentified/byper/commit/72b5d68)
* Clarify output of Build workflow in README by @Unnidentified in [a1764e4](https://github.com/Unnidentified/byper/commit/a1764e4)
* rename section 'What do you get?' to 'Features' by @Unnidentified in [b1967c8](https://github.com/Unnidentified/byper/commit/b1967c8)
* fix section titles and improve wording in README by @Unnidentified in [01dec96](https://github.com/Unnidentified/byper/commit/01dec96)
* Clarify toolchain requirements and update section titles by @Unnidentified in [4a3abd2](https://github.com/Unnidentified/byper/commit/4a3abd2)
* refactor: strip VANILLA guards, add CI, rewrite README by @Unnidentified in [#4](https://github.com/Unnidentified/byper/pull/4)
* chore: strip VANILLA guards, add CI, rewrite README by @Unnidentified in [#3](https://github.com/Unnidentified/byper/pull/3)
* Rewrite README in a natural tone by @Unnidentified in [#2](https://github.com/Unnidentified/byper/pull/2)
* remove SIP requirement note from README by @Unnidentified in [6ca6735](https://github.com/Unnidentified/byper/commit/6ca6735)
* Revise README for clarity and detail by @Unnidentified in [62a151a](https://github.com/Unnidentified/byper/commit/62a151a)
* Increase icon size in readme by @Unnidentified in [cde480b](https://github.com/Unnidentified/byper/commit/cde480b)
* Update README.md by @Unnidentified in [ec61d5e](https://github.com/Unnidentified/byper/commit/ec61d5e)
* Delete IDEA.md by @Unnidentified in [35ea291](https://github.com/Unnidentified/byper/commit/35ea291)

> Full Changelog: [v2.3.1...v2.4.0](https://github.com/Unnidentified/byper/compare/v2.3.1...v2.4.0)

## v2.3.1

#### app:
- Fixed unplug-while-bypassing desync: unplugging cancels any in-flight apply, steady-state reconcile walks back to real charger state, and failed engages never leave the bypass icon latched ([fc86fb1](https://github.com/Unnidentified/byper/commit/fc86fb1))

#### repo:
* v2.3.1: fix unplug-while-bypassing desync (UI latched, hardware never engaged) by @Unnidentified in [fc86fb1](https://github.com/Unnidentified/byper/commit/fc86fb1)

> Full Changelog: [v2.3.0...v2.3.1](https://github.com/Unnidentified/byper/compare/v2.3.0...v2.3.1)

## v2.3.0

#### app:
- Made the bypass toggle interruptible during transitions, discarded stale apply completions, cleaned up the lldb lock, and reconciled from hardware truth after an interrupt ([f7ac00f](https://github.com/Unnidentified/byper/commit/f7ac00f))

#### repo:
* v2.3.0: interruptible bypass toggle with hardware-truth reconcile; Gatekeeper xattr docs by @Unnidentified in [f7ac00f](https://github.com/Unnidentified/byper/commit/f7ac00f)
* docs: remove CUSTOM-FILE-ICONS.md and prune from documentation index by @Unnidentified in [dfda65a](https://github.com/Unnidentified/byper/commit/dfda65a)
* chore: remove preview index.html from battery_icons_combined by @Unnidentified in [76af09a](https://github.com/Unnidentified/byper/commit/76af09a)
* Update thermal curve description in README by @Unnidentified in [f8eede3](https://github.com/Unnidentified/byper/commit/f8eede3)
* Update slider description in README by @Unnidentified in [f8245f6](https://github.com/Unnidentified/byper/commit/f8245f6)
* Clarify master slider functionality in README by @Unnidentified in [5660fb3](https://github.com/Unnidentified/byper/commit/5660fb3)
* Update README to clarify feature omissions and notes by @Unnidentified in [503b5b1](https://github.com/Unnidentified/byper/commit/503b5b1)
* Update thermal curve description in README by @Unnidentified in [c66e59a](https://github.com/Unnidentified/byper/commit/c66e59a)
* Update note about omitted features in README by @Unnidentified in [fd7f899](https://github.com/Unnidentified/byper/commit/fd7f899)
* docs: eliminate duplicate top-level install block in favor of unified Installation & Setup section by @Unnidentified in [81a335e](https://github.com/Unnidentified/byper/commit/81a335e)
* docs: reorganize README from components onwards into logical flow by @Unnidentified in [73afa02](https://github.com/Unnidentified/byper/commit/73afa02)

> Full Changelog: [v2.2.9...v2.3.0](https://github.com/Unnidentified/byper/compare/v2.2.9...v2.3.0)

## v2.2.9

#### app:
- Skipped AC bypass resets when unplugged so install, update, and uninstall no longer hang for 45 seconds on battery ([a52ab99](https://github.com/Unnidentified/byper/commit/a52ab99))

#### repo:
* Release 2.2.9: Fix installer and hardware reset hang on battery power by @Unnidentified in [a52ab99](https://github.com/Unnidentified/byper/commit/a52ab99)
* docs: generalize installer package naming to versioned format by @Unnidentified in [97aabb3](https://github.com/Unnidentified/byper/commit/97aabb3)

> Full Changelog: [v2.2.8...v2.2.9](https://github.com/Unnidentified/byper/compare/v2.2.8...v2.2.9)

## v2.2.8

#### app:
- Synced bypass reconnect state, tightened the verify retry curve (1.5s/3.5s/6s/10s), and improved display/caffeinate lifecycle handling ([9a7100b](https://github.com/Unnidentified/byper/commit/9a7100b))

#### repo:
* docs: document 1.5s/3.5s/6s/10s retry curve in ARCHITECTURE.md and harmonize VERSION to 2.2.8 by @Unnidentified in [f94e8b4](https://github.com/Unnidentified/byper/commit/f94e8b4)
* Release 2.2.8: Bypass reconnect sync, tightened verify retry curve, display/caffeinate lifecycle by @Unnidentified in [9a7100b](https://github.com/Unnidentified/byper/commit/9a7100b)
* Docs: byper.org one-line install, SIP-relaxation as documented prerequisite, fix stale references by @Unnidentified in [19fe887](https://github.com/Unnidentified/byper/commit/19fe887)
* Remove stale task-1 planning doc by @Unnidentified in [1b9e0bc](https://github.com/Unnidentified/byper/commit/1b9e0bc)
* README: curl one-liner install section, simplify SIP link text by @Unnidentified in [7120178](https://github.com/Unnidentified/byper/commit/7120178)
* README: revert changelog to bullet style (keep persistence-note wording) by @Unnidentified in [dbc1c66](https://github.com/Unnidentified/byper/commit/dbc1c66)
* README: conversational 2.2.6/2.2.7 changelog entries by @Unnidentified in [d6ddb49](https://github.com/Unnidentified/byper/commit/d6ddb49)

> Full Changelog: [v2.2.7...v2.2.8](https://github.com/Unnidentified/byper/compare/v2.2.7...v2.2.8)

## v2.2.7

#### app:
- Stopped the bypass counter as soon as the engine finishes, added a same-mode guard and hard cap on rapid toggles, lit `On Bypass` immediately while bypassing, sped up per-app LPM switching, and expanded session log exports to 16 columns ([e6c0b7c](https://github.com/Unnidentified/byper/commit/e6c0b7c), [3090e01](https://github.com/Unnidentified/byper/commit/3090e01), [c7de76a](https://github.com/Unnidentified/byper/commit/c7de76a), [da6c1fa](https://github.com/Unnidentified/byper/commit/da6c1fa))

#### repo:
* Installer polish, pill flicker + graph cuts fixed, docs updated by @Unnidentified in [da6c1fa](https://github.com/Unnidentified/byper/commit/da6c1fa)
* Counter lifecycle fix, auto-caffeinate lights row + latches mid-bypass, extended log export by @Unnidentified in [c7de76a](https://github.com/Unnidentified/byper/commit/c7de76a)
* Auto-caffeinate on active bypass, faster LPM switching, 'On Bypass' label by @Unnidentified in [3090e01](https://github.com/Unnidentified/byper/commit/3090e01)
* Version bump 2.2.6 -> 2.2.7 (local-only build, not yet released) by @Unnidentified in [e31b541](https://github.com/Unnidentified/byper/commit/e31b541)
* Fix counter loop on rapid toggles: same-mode guard, failure truth, hard cap by @Unnidentified in [e6c0b7c](https://github.com/Unnidentified/byper/commit/e6c0b7c)
* README: feature set rewritten to match the shipped build by @Unnidentified in [aa3295c](https://github.com/Unnidentified/byper/commit/aa3295c)
* README: refresh changelog wording, drop icon mentions, fix stale CLI hint by @Unnidentified in [bb31412](https://github.com/Unnidentified/byper/commit/bb31412)
* preinstall (upgrade path): reset bypass state to default before files swap by @Unnidentified in [c8213a0](https://github.com/Unnidentified/byper/commit/c8213a0)
* Icon: plug lands when the apply completes, not at intent time by @Unnidentified in [bb7ccc9](https://github.com/Unnidentified/byper/commit/bb7ccc9)
* Icon: show bolt immediately when charging is requested by @Unnidentified in [0539338](https://github.com/Unnidentified/byper/commit/0539338)

> Full Changelog: [v2.2.6...v2.2.7](https://github.com/Unnidentified/byper/compare/v2.2.6...v2.2.7)

## v2.2.6

#### app:
- Derived the status icon strictly from hardware state, fixed the plug-edge race between pollers, enforced manual-over-automation priority for Caffeinate and Powersave, and narrowed the popover from 280 to 244 pt ([9e8b798](https://github.com/Unnidentified/byper/commit/9e8b798), [7134e03](https://github.com/Unnidentified/byper/commit/7134e03))

#### repo:
* 2.2.6: caffeine/powersave priority hardening, hardware-first icon, squared popover by @Unnidentified in [7134e03](https://github.com/Unnidentified/byper/commit/7134e03)
* Icon state: hardware-first derivation, plug-edge race fix, squared popover by @Unnidentified in [9e8b798](https://github.com/Unnidentified/byper/commit/9e8b798)

> Full Changelog: [v2.2.5...v2.2.6](https://github.com/Unnidentified/byper/compare/v2.2.5...v2.2.6)

## v2.2.5

#### app:
- Collapsed the dual variant into a single core build without Presets, Threshold, or Slow Charge, upgraded cleanly over legacy bundle names, and reset hold and Low Power Mode on uninstall ([a2dc839](https://github.com/Unnidentified/byper/commit/a2dc839), [4c08dd5](https://github.com/Unnidentified/byper/commit/4c08dd5))
- Bounded every layer of the apply counter so rapid toggles cannot loop ([367d687](https://github.com/Unnidentified/byper/commit/367d687))

#### repo:
* 2.2.5: vanilla feature set is now the only build; drop all vanilla-variant naming by @Unnidentified in [4c08dd5](https://github.com/Unnidentified/byper/commit/4c08dd5)
* Merge vanilla branch into main: vanilla feature set becomes the product by @Unnidentified in [a2dc839](https://github.com/Unnidentified/byper/commit/a2dc839)
* build_pkg.sh: keep the branded installer in the repo folder, no Desktop copy by @Unnidentified in [43fda30](https://github.com/Unnidentified/byper/commit/43fda30)
* Fix infinite toggle counter: bound every layer of the apply by @Unnidentified in [724bf6d](https://github.com/Unnidentified/byper/commit/724bf6d)
* Self-updater: never run on vanilla builds (a dev full-build in the project folder would silently replace a vanilla install) by @Unnidentified in [0b19f0c](https://github.com/Unnidentified/byper/commit/0b19f0c)
* Fix vanilla install failure and make uninstall reset hardware to stock by @Unnidentified in [7363597](https://github.com/Unnidentified/byper/commit/7363597)
* Docs: remove AI writing tells per deslop pass (em dashes to periods, no bold-first bullets, no comma splices); prose now reads plainly by @Unnidentified in [ef409f4](https://github.com/Unnidentified/byper/commit/ef409f4)
* README: fold user-corrected known-issue details into the warning (lid-closed trigger miss; toggles freeze after Slow Charge re-engage) by @Unnidentified in [a258f15](https://github.com/Unnidentified/byper/commit/a258f15)
* README: reword threshold known-issue more plainly by @Unnidentified in [ac845ff](https://github.com/Unnidentified/byper/commit/ac845ff)
* gitignore: keep pkg/dmg/app-bundle build artifacts out of git (they ship via Releases) by @Unnidentified in [33427e4](https://github.com/Unnidentified/byper/commit/33427e4)

> Full Changelog: [v2.2.5](https://github.com/Unnidentified/byper/commits/v2.2.5)

## v2.2.0-beta.1

#### app:
- Compiled out Presets, Threshold, and Slow Charge from the stable path and started wrapping installer `.pkg` files in icon-branded DMGs ([bdb13c2](https://github.com/Unnidentified/byper/commit/bdb13c2))
- Removed an embedded development credential from `powerui.m` in favour of `BYP_SUDO_PASS` from the environment ([64a2442](https://github.com/Unnidentified/byper/commit/64a2442))
- Pre-release renamed from `v2.2.0 (beta)` to `v2.2.0-beta.1`

#### repo:
* Vanilla variant 2.2.0: bypass + powersave + caffeinate + settings only; compile-time VANILLA flag removes Presets/Threshold/Slow Charge rows and machines; icon applied during pkg build (NSWorkspace) and wrapped in DMG; README warns Threshold only engages while freshly armed and Slow Charge re-enables bypass (unknown issue) by @Unnidentified in [bdb13c2](https://github.com/Unnidentified/byper/commit/bdb13c2)
* Docs: add CUSTOM-FILE-ICONS.md , why Finder custom-icon branding fails with Rez/DeRez and the NSWorkspace one-liner that works by @Unnidentified in [7654446](https://github.com/Unnidentified/byper/commit/7654446)
* PKG: fix Finder custom icon embedding using NSWorkspace and refresh multi-res AppIcon.icns by @Unnidentified in [f021d19](https://github.com/Unnidentified/byper/commit/f021d19)
* PKG: embed app icon as Finder custom icon (wrap data-fork icns in a resource fork first); refresh AppIcon.icns from current artwork by @Unnidentified in [28fcbd1](https://github.com/Unnidentified/byper/commit/28fcbd1)
* README: swap credential history note for a SIP callout linking down to the Prerequisites section by @Unnidentified in [eb1fc76](https://github.com/Unnidentified/byper/commit/eb1fc76)
* Remove embedded dev credential from powerui.m; read BYP_SUDO_PASS from env instead by @Unnidentified in [64a2442](https://github.com/Unnidentified/byper/commit/64a2442)
* Docs: sync with two-choice installer split, real completion paths, SIP asset name; fix stale self-updater/asset fallback paths to current project folder by @Unnidentified in [6d5fd1e](https://github.com/Unnidentified/byper/commit/6d5fd1e)

> Full Changelog: [v2.1.0-beta.1...v2.2.0-beta.1](https://github.com/Unnidentified/byper/compare/v2.1.0-beta.1...v2.2.0-beta.1)

## v2.1.0-beta.1

#### app:
- Initial public beta: direct AC charge bypass, `byper` CLI with live monitor/status/rails/JSON output, menu bar app with bypass/powersave/caffeinate, and installer package with SUID helper and shell completions
- Pre-release renamed from `v2.1.0 (beta)` to `v2.1.0-beta.1`

#### repo:
* Update project description for clarity by @Unnidentified in [dd53edd](https://github.com/Unnidentified/byper/commit/dd53edd)
* Update README to remove 'telemetry' from description by @Unnidentified in [4867fe4](https://github.com/Unnidentified/byper/commit/4867fe4)
* Add README.md for byper utility by @Unnidentified in [ec71c85](https://github.com/Unnidentified/byper/commit/ec71c85)
* Delete README.md by @Unnidentified in [145b5e1](https://github.com/Unnidentified/byper/commit/145b5e1)
* README: header with icon floated left, text right; commit app icon by @Unnidentified in [c5417a7](https://github.com/Unnidentified/byper/commit/c5417a7)
* Revise README title and add project icon by @Unnidentified in [736c992](https://github.com/Unnidentified/byper/commit/736c992)
* Docs: README rewrite + ARCHITECTURE, INSTALL, TROUBLESHOOTING, LIMITATIONS by @Unnidentified in [bf812a7](https://github.com/Unnidentified/byper/commit/bf812a7)
* PKG postinstall: enable DevToolsSecurity + _developer group membership by @Unnidentified in [5e4284a](https://github.com/Unnidentified/byper/commit/5e4284a)

> Full Changelog: [v2.1.0-beta.1](https://github.com/Unnidentified/byper/commits/v2.1.0-beta.1)
