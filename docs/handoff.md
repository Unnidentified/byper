# Handoff

You are reading the briefing for whoever works on byper next. It is written for
a person or a model with no prior context. Read it top to bottom before you
touch a file. It tells you what the project is, how to get it running, how to
change it without breaking it, and what is already known to be wrong.

Everything here describes `main` as it stands today. If a claim in this file
turns out to be false, fix the file in the same PR that proves it wrong.

## What byper is

A charge-bypass tool for Apple Silicon Macs. It holds the battery at whatever
level it is at and runs the machine from the charger, so net battery draw is
0 mA. It also carries a battery toolkit: power rail telemetry, Low Power Mode
control, caffeinate, automations and a session logger.

Two programs, one engine:

| Program | Language | Role |
|---|---|---|
| `byper` | C and Objective-C | Owns the power logic, the SMC reads and the bypass injection. Installed SUID root. |
| `byper.app` | Swift and SwiftUI | Menu bar app. Shells out to the CLI and parses its JSON for the power logic, and reads `AppleSmartBattery` from IOKit in process for the fast path behind the menu bar pill. |

The split is deliberate. The privileged code stays small and testable from a
terminal, and the app can be rewritten without going near the engine.

## Get running

You need an Apple Silicon Mac. The build targets `arm64-apple-macos11.0` and
will not produce a working binary anywhere else.

```bash
git clone https://github.com/Unnidentified/byper.git
cd byper
make all                  # bin/byper, bin/byper-mon.command, byper.app
./pkg/build_pkg.sh        # byper-installer.pkg and byper-installer.dmg
```

`make all` is the whole build. There is no package manager, no lockfile and no
generated project. `BYPER_VERSION=3.0.1 ./pkg/build_pkg.sh` overrides the
version stamped into the package.

To run the app you just built, without installing it:

```bash
./byper.app/Contents/MacOS/byper
```

Do not copy the build into `/Applications` while you are iterating. The
installed copy and the dev copy fight over the status item and the Cmd+Opt+B
hotkey, and you will spend an hour debugging a stale binary.

There is no unit test suite. The test gate is the CI compile job, which builds,
checks the artifacts, verifies the signature and runs `./bin/byper --help`. Run
the same thing locally before you push:

```bash
make clean && make all
test -x bin/byper && test -x byper.app/Contents/MacOS/byper
codesign --verify --deep --strict byper.app
./bin/byper --help | grep -q Usage:
```

Anything that touches the bypass engine needs a real machine with a charger
attached. There is no way to fake it. If you cannot test it on hardware, say so
in the PR instead of claiming it works.

### Syncing with pathp

`Unnidentified/pathp` vendors `byper` under `Vendor/byper/`. Every time `byper` code is updated in `pathp`, apply the exact same change to this repository first (or in lockstep), land it on `main` via a PR, publish or tag the release (or cumulative `-rc` pre-release), and re-sync `pathp` using `./scripts/sync-byper.sh <tag>` so `Vendor/byper/` never drifts from upstream.

## How to work on this repo

### Forking and upstreaming

Fork the repo, work on your fork, open a PR against `main`. Feature work and
fixes go through a PR, and CI has to be green before it merges.

Before committing or pushing a PR, make a quick check to see if the author has made changes to any of the releases's descriptions, /docs, or the README itself.

The maintainer does occasionally push a one-line README fix straight to `main`.
Do not read that as the pattern. Anything that touches `src/`, `pkg/` or the
workflows goes through a PR.

If you are working from a clone with push access, the same rules apply: branch,
push the branch, open a PR, let CI run, then merge.

### Branches

Short lived, named `type/short-description`, where type is one of `feat`, `fix`,
`docs`, `chore`, `ci`, `refactor`, `test`. Examples: `fix/pill-digit-height`,
`docs/handoff-rewrite`, `feat/auto-lpm-per-app`.

Open a separate GitHub issue for each distinct fix or feature item first, and close it from its PR description with `Fixes #N` so future releases stay linked to resolved issues.

One concern per branch. If you find an unrelated bug while working, open a
separate PR for it. A PR that fixes a bug and reformats a file cannot be
reviewed.

### Commits

Format is `type: description`, lowercase, no scope, no trailing period, and no
pull request reference.

```
fix: keep the pill readable on a bright menu bar
docs: rewrite the handoff for a new contributor
```

GitHub appends the reference when it squash merges, so the commit on `main`
reads `fix: keep the pill readable on a bright menu bar (#41)`. The title must
not carry it. GitHub appends unconditionally, so a title that already ends with
`(#41)` lands on `main` as `(#41) (#41)`. That is where the doubled references
in the history came from.

Let commit and PR title lengths vary naturally with the change (do not trim or
pad titles to identical length). Most land in the 30 to 55 character range
before ` (#N)`, going slightly past that only when needed, with the hard rule
that the blue ` (#N)` stays visible in the repo file list and commit list at
normal desktop width.

Keep PR descriptions short and plain, a few lines, with no section headers. State
what changed and what macOS version and architecture you tested on, or what was
not manually tested. Attach before and after screenshots for visual changes.

Never `feat(popover): ...`. Never a `Generated by ...` trailer. Never an em dash
or an en dash, in a commit message, a comment, a doc or a UI string. Use a
comma, a colon or parentheses instead.

Squash merge only, with head branches auto-deleted. The PR title becomes the
commit on `main`, so write the PR title in the same format, without the
reference. CI fails a PR whose title does not match the shape, or whose title
already ends with `(#123)`.

In docs, use `1.`, `2.`, `3.` only for ordered steps a person follows
(restarting at 1 per list); use bullets for everything else.

### Before you open a PR

1. `make clean && make all` passes with no new warnings.
2. You ran the app and looked at what you changed. For anything visual, attach a
   before and after screenshot to the PR. A UI claim without a screenshot is not
   reviewable.
3. Your diff contains only what the PR says it contains. No drive-by renames, no
   reformatting, no dead code left behind.
4. You did not bump the version. Version bumps are their own commit, made when
   cutting a release. See [releasing.md](releasing.md).
5. You did not commit a `.pkg`, a `.dmg`, a build artifact or a screenshot that
   belongs in a release asset.

### Reviewing

CI must be green. The `compile` job is skipped when a PR touches no source, so
a docs-only PR only needs `checks`.

Read the diff itself. The description can be wrong. If a change touches
`src/powerui.m`, `src/smc.c` or the install path, ask what hardware it was
tested on.

### Things that will get a PR rejected

- Reintroducing the `VANILLA` build guards. They were removed on purpose.
- Writing to SMC charge keys. The firmware rejects them.
- Signalling `powerd`.
- Persisting a manual charge limit below 100.
- Making the Build workflow run on push. It is manual by design.
- Adding a dependency. The project has none and wants none.
- Documenting Threshold or Slow Charge as live features. They are disabled.

## Code map

| Path | Role |
|---|---|
| `src/main.c` | CLI dispatcher, TUI, JSON output, status, rails, export |
| `src/powerui.m` | PowerUIAgent lookup, lldb scripts, hold enable and disable, verify polls |
| `src/smc.c` | AppleSMC user client, key reads |
| `src/battery.c` | IOKit power source parsing |
| `src/power.c` | Rail telemetry |
| `src/prefs.c` | The `com.gefaass.byper` settings domain, shared with the app |
| `src/session.c` | CSV session logger, same file name and columns as the app |
| `src/automation.c` | Platform probes, caffeinate, the lid sleep switch, the automation runner |
| `src/app/ByperHostController.swift` | Status item, popover lifecycle, hotkey, appearance KVO, GUI lockfile, teardown |
| `src/app/AppDelegate.swift` | Standalone app wrapper around `ByperHostController` and intents bridge |
| `src/app/BatteryMonitor.swift` | Observable state, polling, automations, presets, logger |
| `src/app/BatteryDropdownView.swift` | Popover content |
| `src/app/GlassPopover.swift` | Glass shell, notched outline, sunken card, popover controller, core tuning |
| `src/app/PopoverTuning+Outline.swift` | Notch and corner constants |
| `src/app/PopoverTuning+Depth.swift` | Card depth constants |
| `src/app/PopoverTuning+TopBar.swift` | Top bar and progress tail constants |
| `src/app/BatteryPillIcon.swift` | Menu bar icon, drawn natively |
| `src/app/CLIEngineBridge.swift` | Runs the CLI, decodes JSON, Low Power Mode calls |
| `src/app/ByperIntents.swift` | App Intents, macOS 13 and later |
| `src/app/install_helper.c` | Root helper for the admin dialog install |
| `pkg/` | Package builder, preinstall, postinstall, uninstaller |
| `completions/` | Zsh and Bash completions |
| `scripts/` | Changelog extractor and `#2c2c2c` release cutout tooling |
| `docs/` | This folder and `docs/ui/` UI walkthrough |

The Makefile lists Swift sources explicitly in `SWIFT_SRC`. A new `.swift` file
is invisible to the build until you add it there. That is the single most common
"why is my change not doing anything" mistake in this repo.

## The bypass engine

This is the part you must not break. Read it before changing anything in
`src/powerui.m`.

macOS has no public API for "stop charging at the current level". The charging
state lives in `PowerUIAgent`, a system daemon, in memory. It is not persisted
and not externally controllable.

So byper attaches to it:

1. Find `PowerUIAgent` by PID with `sysctl`. No subprocess.
2. Write an lldb batch script to `/tmp/byp_cmd_<pid>_<time>.lldb`, serialized
   with a lock file.
3. Fork an orphaned worker that runs `lldb -p <pid> --batch -s <script>` as
   root. The parent returns immediately.
4. Poll the hardware until it reports the hold. Never trust the lldb exit code.

The enable script calls `PowerUISmartChargeManager`:

```objc
id $m = (id)[PowerUISmartChargeManager manager];
(void)[$m setOverrideAllSignals:1];
(void)[$m setReachedTargetSoC:1];
(void)[$m setBecameOBCEligible:1];
(void)[$m setDisabledUntilDate:nil];
(void)[$m setMclTargetSoC:<soc>];
(void)[$m setSavedMCLTargetSoC:<soc>];
(void)[$m engageManualChargeLimit];
(void)[$m handleNewBatteryLevel:<soc> whileExternalConnected:1 fullyCharged:0];
```

The disable script calls `clearAllChargeLimits`, `clearManualChargeLimit`,
`clearMCLOverride`, `disableMCL`, `setReachedTargetSoC:0`,
`setOverrideAllSignals:0`, `setBecameOBCEligible:0`, `setDisabledUntilDate:nil`,
`enableCharging`, and `handleNewBatteryLevel:whileExternalConnected:fullyCharged:`.

Both paths post `com.apple.powerui.smartchargestatuschanged` and
`com.apple.powerui.mclstatuschanged`, kick the kernel battery manager, and poll.
The retry curve is 1.5s, 3.5s, 6s, 10s, then every 15s, capped at 45s.

Direct SMC writes to the charge-limit keys do not work on Apple Silicon. `CHBI`
writes are rejected by the firmware. Do not try to replace the injection with an
SMC write. It has been tried.

### The truth table

| State | AC | IsCharging | NCR | Amps |
|---|---|---|---|---|
| hold | attached | no | `0x01000000` | abs < 100 mA |
| charging | attached | yes | 0 | positive |
| idle or full | attached | no | 0 | abs <= 100 mA, SoC >= 95% |
| on battery | detached | no | any | negative |

Parse amperage as a signed 16 or 32 bit integer. Raw registry dumps can wrap
negative values as unsigned two's complement.

## The app

`ByperHostController.swift` owns the status item, popover lifecycle, global
hotkey, appearance observer, GUI lockfile, and termination cleanup.
`AppDelegate.swift` wraps it for standalone runs and wires
`ByperIntentsBridge.monitorProvider`. `BatteryMonitor.swift` is the observable
state hub. `BatteryDropdownView.swift` is the popover content.
`CLIEngineBridge.swift` runs the CLI and decodes JSON.

Polling:

- 2s while the popover is open.
- 4s in the background.
- 1s auto Low Power Mode reconcile.
- The first poll is delayed 300ms so the status item does not blink on open.
- Timers go on `RunLoop.main` in `.common` mode, so they keep firing while a
  menu tracks the cursor or the screen sleeps. `Timer.scheduledTimer` uses
  `.default` and stalls. Do not use it here.

The global hotkey is Cmd+Opt+B, registered through Carbon. App Intents expose
bypass on, off and toggle on macOS 13 and later.

### The popover

On macOS 26 and later the shell and its notch are one continuous Liquid Glass
shape with a neutral frosted grey tint (`#333432`), hosted in a borderless
non-activating `NSPanel` (`ByperPopoverPanel`). An invisible `1x1`
`.applicationDefined` `NSPopover` anchored under the status item lets AppKit
draw the menu bar selection pill while clearing immediately on close, fading
smoothly (`0.14` s, `0` s with Reduce Motion), and keeping active app windows
focused. The notch is spliced into the same path as the body, so the two read as
one piece. Two separate glass views would show a seam.

The popover panel is `hasShadow = false` on purpose. AppKit derives the window
shadow from the alpha channel, and a partly transparent shell makes it fall back
to a rectangular mask, which paints a hard square behind the rounded corners.
`invalidateShadow()` does not fix it. The glass supplies its own depth.

The inner card is opaque and sits on the glass as a sunken panel (`CardRoundedRect`
with minimal `1` top-right corner matched to the shell and `15` on the other three
corners; outer shell uses `15` on bottom-right and `26` on the left): a dark rim
above, a light rim below, and an inner shadow clipped to the card. It is not
part of the glass and must not be given a `.glassEffect`.

Reduce Transparency, or a system older than macOS 26, falls back to the opaque
neutral dark solid shell (`solidShell`, `#333333`).

Every tunable lives in `PopoverTuning` and its three extensions. Change the
constant there so the value stays in one place. The current values:

| Constant | Value |
|---|---|
| `railWidth` | 26 |
| `railGap` | 8 (left inset of the rail and spacing between rail and card) |
| `railKnobSize` | 18 (`railWidth - 8`, concentric with the rail cap) |
| `shellWidth` | 231 (derived: `244 - (contentPadding - railGap) - (12 - railGap) - (32 - railWidth)`) |
| `cornerRadius` | 26 (card 15 plus the 11 pt gutter, so the arcs share a centre) |
| `topRightCornerRadius` | 1, continuous |
| `bottomRightCornerRadius` | 15, continuous (matches `cardCornerRadius`) |
| `notchBaseWidth` | 23 |
| `notchCaretHeight` | 10.5 |
| `notchShoulderFillet` | 4 |
| `notchTipRadius` | 2 |
| `topBarTopInset` | 8 |
| `tailLength` / `tailDrop` / `tailFadeLength` | 26 / 4 / 24 |
| `cardCornerRadius` | 15 |
| `innerShadowOpacity` / `Radius` / `OffsetY` | 0.45 / 6 / 3 |
| `rimShadowOpacity` / `rimLightOpacity` | 0.40 / 0.30 |
| `fadeOutDuration` | 0.14, or 0 with Reduce Motion |
| `shellStyle` | `.clear`, neutral frosted grey (`#333432`) at 0.48. `.dark` is 0.62 |

### The menu bar icon

`BatteryPillIcon.swift` draws the icon natively. There are no PNGs and there
should not be any again.

- Design space 25.5 x 12, drawn at 12pt (51 x 24 px at 2x).
- Body 23 x 12, continuous squircle corner radius 3.88.
- Nub: x 24 to 25.5, y 4 to 8 (3 x 8 px at 2x), a superellipse on the right
  (exponent 1.64, 0.06 shoulder), flat left, 1 pt clear of the body.
- Font: SF Pro Semibold at 10.4 pt with -0.50 tracking (scaled down
  proportionally with the bolt when 3 digits plus bolt exceed 85 percent of
  body width), centred vertically on cap height.
- Charging state draws a vector lightning bolt (5 x 8 pt, 1 pt after the
  digits), centred together with the digits inside the body.
- Fill edge `round(23.0 * level / 100)` points, so it lands on the same column
  as the system battery.
- Track opacity 0.425 on a light idle bar, 0.20 on a light coloured bar, and
  0.50 on a dark bar (idle and coloured). Nub 0.58.
- Base ink black at 0.91 alpha, paper white at 0.946 alpha.
- Mode colours: charging `#30D158`, bypass `#DC8038`, low power `#FFD60A`, low
  battery `#FF453A`.
- The track and nub use the menu bar ink. The mode colour only fills the
  charge.
- The coloured pills draw digits (and the charging bolt) in dark ink across
  both the charge and the track. The idle pill knocks the number out at 0.85.

The drawing handler reads `NSAppearance.currentDrawing()` to decide light or
dark. `ByperHostController` observes `button.window.effectiveAppearance` (falling back
to `button.effectiveAppearance` if `window` is nil), filters to `.vibrantDark`
and `.vibrantLight`, and calls `refreshIcon()` when the value changes. That is
the wallpaper signal. `NSApp.effectiveAppearance` follows the system mode, not
the menu bar, so it is the wrong signal.

## What is live, and what is not

Live:

- Bypass toggle, with "Off on exit".
- Powersave (Low Power Mode), manual plus per-app auto-LPM.
- Caffeinate, manual plus the four conditions: on bypass, on lid close, on
  charger, per app. "On lid close" also holds the privileged `SleepDisabled`
  switch, because the idle-sleep assertions do not survive a lid close.
- Settings: Auto Bypass on Connect, at Login, on Display; Logger; Export.
- The master slider on the left. It fades and disables the rows as it descends.
  Full off snapshots the state, full on restores it.
- The logger writes `byper-session-<timestamp>.csv` to the Desktop.
- Global hotkey Cmd+Opt+B.
- App Intents for bypass on, off and toggle.

The CLI covers the same feature set except the app UI concerns: the global
hotkey, App Intents and the master slider. `byper caffeinate`, `byper logger`
and `byper auto` read and write the same settings domain as the app. See
[architecture.md](architecture.md) for the commands, the keys and how the
automations are driven.

## Hard constraints

- SUID is load-bearing. A non-SUID CLI cannot attach to `PowerUIAgent`, so
  `byper on` prints `[FAIL] bypass hold not confirmed` and exits 1. After any
  reinstall or copy, re-apply `chown root:wheel` and `chmod 4755`.
- Never write SMC charge keys. They are read-only on Apple Silicon.
- Never signal `powerd`.
- The lid switch is `pmset -a disablesleep`, the only thing that overrides a lid
  close. It is a global setting and it is not owned by a process, so it has to
  be cleared on disarm, on quit, on the next launch and on both uninstall paths.
  Never clear a flag byper did not set: `byp_lid_sleep_owned` is the record of
  who set it. The uninstall scripts run as root with no `SUDO_USER`, so the CLI
  resolves the settings owner to the console user; see `prefs_resolve` in
  `src/prefs.c`.
- Never persist a manual charge limit below 100.
- No em dashes or en dashes anywhere.
- No emoji in UI or CLI output.
- No dependencies. The build is `make` and the system toolchain.
- The Build workflow stays manual. CI only tests; it never publishes.

## Current state

- `main` is at `3.3.2` with host-window focus preservation (`#101`), the neutral frosted grey Liquid Glass shell (`#103`), smooth fade-out (`#108`), immediate pill dismissal (`#110`), and refreshed `docs/ui` showcase (`#112`).
- The latest stable release is `3.3.2`. Assets: `byper-installer-3.3.2.pkg`, `byper-installer-3.3.2.dmg`, and lowercase `sha256sums.txt`. Releases starting at `3.2.5` use plain dotted tags with no `v` prefix, lowercase `sha256sums.txt`, monotonic integer `CFBundleVersion`, and release notes extracted from [changelog.md](changelog.md) by `scripts/extract-changelog.py`. Historical releases through `v3.2.4` retain their `v`-prefixed tags.
- `v3.1.0` and the three `v3.1.0-beta.N` releases are pre-releases. A pre-release never becomes Latest, so the stable line moved on to `3.1.1`, `3.2.1`, `3.2.3` (`3.2.2` was withdrawn and skipped), `v3.2.4`, `3.2.5`, `3.2.6`, `3.3.0`, `3.3.1`, and `3.3.2`. `v3.2.0` was withdrawn to `v3.2.0-beta.1`.
- `src/app/Info.plist` (`CFBundleShortVersionString`) and the `BYPER_VERSION` default in `pkg/build_pkg.sh` are both `3.3.2`, and `CFBundleVersion` is `28`. Bump them together when cutting a release; the CLI reads `CFBundleShortVersionString` at build time.
- `Casks/byper.rb` is `3.3.2` and carries the `byper-installer-3.3.2.pkg` sha256. It tracks stable releases using plain dotted download tags (no `v` prefix for `3.2.5` and newer).
- CI is `.github/workflows/ci.yml`: `changes` (diff filter), `checks` (PR title, shell syntax and shellcheck, plist, cask, version sources, Makefile sources, CLI help, JSON fields, changelog extractor syntax, dashes, emoji, no installer artifacts, no `VANILLA`, workflow YAML, docs links and anchors), `compile` (`make all` on `macos-latest`), and `security` (Clang static analyzer on `arm64`, ASan/UBSan on `macos-15-intel`).
- Build is `.github/workflows/build.yml`, manual, with `version`, `release`, and `prerelease` inputs. It verifies the package and lowercase `sha256sums.txt` and extracts release notes from [changelog.md](changelog.md). It is not triggered by pushes.

## Known issues

Things worth knowing before you touch this area. Some are traps in the code,
some are API notes, and none of them are urgent.

- `pkg/Distribution.xml` has a hardcoded `2.3.1` in its title. `build_pkg.sh`
  replaces it with `TITLE` using Python HTML-escaped substitution (so `&` or
  `|` cannot corrupt the XML, and a missing `<title>` tag fails loudly). Do not
  edit the title by hand.
- The status item button's `effectiveAppearance` fires a storm of `Aqua`,
  `DarkAqua` and `Vibrant*` values on click. `ByperHostController` observes
  `button.window.effectiveAppearance` instead, filters to the vibrant pair, and
  guards against repeats so it does not re-render on click. Do not widen that
  filter.
- The stock menu bar battery can lag the app by one level in screenshots. Check
  the stock digits before comparing anything.
- `NSAppearance.current` is deprecated. Use `NSAppearance.currentDrawing()`.
  There are no uses of the deprecated form today.
- `NSWorkspace.desktopImageDidChangeNotification` does not exist in this SDK.
  The wallpaper signal is the status item window's `effectiveAppearance` (with
  the button as fallback). There are no uses of the notification today.
- `pmset` exits 0 when it refuses for lack of root. `pmset -a disablesleep 1`
  prints `'pmset' must be run as root...` and returns 0, while an unknown
  setting returns 1. Never branch on the exit code: read `SleepDisabled` back
  from `IOPMrootDomain`, which needs no root.

## Where to look

| Symptom | Start here |
|---|---|
| Bypass not landing | `src/powerui.m`, `spawn_hold_enable_script`, `powerui_enable_hold` |
| Lid close still sleeps | `src/automation.c`, `automation_set_sleep_disabled`, then `byper lid status` |
| CLI JSON fields | `src/main.c`, `print_status` |
| App polling | `BatteryMonitor.startActivePolling`, `refreshIOKitOnly` |
| Menu bar icon | `BatteryPillIcon.swift` |
| Popover layout | `BatteryDropdownView.swift` |
| Popover chrome | `GlassPopover.swift`, then the `PopoverTuning` extensions |
| Package | `pkg/build_pkg.sh`, `pkg/preinstall`, `pkg/postinstall`, `pkg/uninstall-postinstall` |
| CI | `.github/workflows/ci.yml` |
| Build and release | `.github/workflows/build.yml`, [releasing.md](releasing.md) |

## The other docs

- [architecture.md](architecture.md): how the pieces fit, for someone reading
  the code for the first time.
- [ui/README.md](ui/README.md): menu bar popover screenshots and feature guide.
- [changelog.md](changelog.md): release notes source extracted by `scripts/extract-changelog.py`.
- [install.md](install.md): install, uninstall, the SUID bit.
- [limitations.md](limitations.md): what byper cannot do, and why.
- [troubleshooting.md](troubleshooting.md): symptom to fix.
- [releasing.md](releasing.md): versioning, branches, cutting a release, and
  the `#2c2c2c` showcase cutout workflow.
