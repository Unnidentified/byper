# <img src="https://github.com/Unnidentified/byper/blob/main/assets/icon.png?raw=true" width="85" height="85" align="absmiddle" alt="byper icon" /> byper

[![Build](https://github.com/Unnidentified/byper/actions/workflows/build.yml/badge.svg)](https://github.com/Unnidentified/byper/actions/workflows/build.yml)
[![CI](https://github.com/Unnidentified/byper/actions/workflows/ci.yml/badge.svg)](https://github.com/Unnidentified/byper/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**[pathp](https://github.com/Unnidentified/pathp)** module - charge bypass and a battery toolkit for Apple Silicon Macs (macOS 11+). See [requirements](#requirements) first.

When you enable bypass, your battery is held at whatever level you want. Your computer, from this point forward, will only suck energy from the charger, meaning effective power draw from the battery drops to 0mA. You can choose between using the menu-bar app or the CLI utility from the terminal, which is much lighter on resources.

You don't need to build it locally, you can just click on actions > [build](#building), or grab a release from [Releases](https://github.com/Unnidentified/byper/releases/latest) for the `.pkg` and `.dmg` installers.

<img src="docs/images/menu-bar-icon.png" alt="The byper menu bar icon across charge levels, charging with bolt, bypass and low power mode, on a light and a dark menu bar" width="100%" />

Want to see how the menu bar UI looks, how its controls work, and what features are included? See the [UI and features guide](docs/ui/README.md).

---

### Table of Contents
  
- [Building](#building)
- [CLI Usage](#cli-usage)
- [How bypass works](#how-bypass-works)
- [Requirements](#requirements)
- [How to Install](#how-to-install)
- [How to Uninstall](#how-to-uninstall)
- [Project layout](#project-layout)
- [License](#license)
- [Credits](#credits)

---

### Building

1. Fork the repo.
2. In your forked repo, open the Actions tab and run the Build workflow.
3. Leave `version` empty unless you want a specific label.
4. Tick `release` to publish a GitHub Release.
5. When the run finishes, grab the files from the run page or from Releases.

On the other hand, to build it locally (faster), run:

```bash
make all              
./pkg/build_pkg.sh   
```
---

### CLI Usage

```bash
byper                               # Interactive real-time TUI monitor
byper on                            # Engage charge bypass (plugged in)
byper off                           # Resume standard charging
byper t                             # Toggle bypass state
byper s                                      # One-line status summary
byper p                                      # Hardware power rails (SoC, DRAM, PMIC, cells)
byper json [power]                           # Telemetry snapshot (or rails) formatted as JSON
byper mon [--export]                         # Continuous timestamped stream (--export writes Desktop log)
byper lpm on|off                                   # Low Power Mode
byper caffeinate on|off                            # Manual display and idle sleep hold
byper caffeinate bypass|lid|charger on|off         # Condition-based sleep holds
byper caffeinate app <bundle-id>|off               # Hold sleep while a specific app is frontmost
byper caffeinate status                            # Show caffeinate state and armed conditions
byper lid on|off                                   # Disable or restore system sleep (switch behind lid condition)
byper lid status                                   # Show lid sleep switch state
byper logger [--quiet]                             # Continuous CSV session log on the Desktop
byper auto                                         # Automation settings (plug, login, display, auto LPM)
byper auto run [--quiet] [--force]                       # Run the automations until interrupted
byper auto plug|login|display|off-on-exit on|off         # Toggle one automation
byper auto lpm add|remove|list|clear [bundle-id]         # Per-app Low Power Mode
byper help                                               # Command usage
```

---

### How bypass works

macOS has no public API for "stop charging at the current level". Every surfaced knob (Optimized Charging, charge limits via `pmset`) is managed by PowerUIAgent, a system daemon whose in-memory charging state is neither persisted nor externally controllable.

So byper attaches to it:

1. It locates `PowerUIAgent` by PID via sysctl, no subprocess.
2. Writes a small lldb batch script to `/tmp`, serialized with a lock file.
3. Forks an orphaned worker that runs `lldb -p <pid> --batch` as root, calls the daemon's own smart-charge entry points to enter *Not Charging / hold* mode, then detaches. The parent returns immediately.
4. Confirms the result by polling SMC registers, never by trusting the injection.

The CLI never reads the SMC mode-of-operation value. It confirms a hold from four things at once: the adapter is attached, charging has stopped, the amperage is near zero, and either the not-charging reason carries the `0x01000000` flag or the pack is at 95 percent or above.

Direct SMC writes to the charge-limit keys were tested and are **rejected by the firmware**. `CHBI` writes don't stick, so injection is the only path that works.

Because the attach takes seconds, the UI's verify-poll gates truth and the engine retries on a 1.5s / 3.5s / 6s / 10s curve, capped at 45s. A toggle can therefore lag a tap by up to ~45s. That is expected, not a hang.

---

### Requirements

| Requirement | Why |
|---|---|
| apple silicon (M1-M5) | Builds target `arm64-apple-macos11.0`. Intel would need a universal2 build and untested SMC register maps |
| macOS 11 Big Sur or newer | Oldest release running on Apple Silicon. App Intents need macOS 13+. The Liquid Glass popover needs macOS 26; older systems get the previous dark solid shell |
| SIP debug flag disabled | Bypass attaches to `PowerUIAgent` with lldb, which stock SIP refuses |

Boot to recovery mode on macOS, open terminal and run:

```bash
csrutil enable --without debug
```

This only partially disables SIP. Filesystem, kernel-extension and NVRAM protections (the stuff that matters) stay on; only the debugger policy changes. Without it, `byper on` command fails with "Not allowed to attach" and bypass cannot work on that machine.

---

### How to install

To install:
```bash
curl -fsSL https://byper.org/install | bash
```

Or with Homebrew:
```bash
brew tap Unnidentified/byper https://github.com/Unnidentified/byper
brew install --cask byper
```

Or grab `byper-installer-<version>.pkg` from [Releases](https://github.com/Unnidentified/byper/releases/latest). In each case, your settings survive upgrades, and the installer sets up Command Line Tools if you don't have them and installs the SUID helper.


> Seeing "App is damaged and can't be opened"? That's macOS's gatekeeper being gatekeeper. To fix that issue, paste this in terminal:
> ```bash
> xattr -cr /Applications/byper.app
> ```
> (or for a downloaded package: `xattr -c byper-installer.pkg`).
`byper` must have `SUID` privileges in order to work, you can't just copy the .app to another computer and expect it to work (unless you reinstall it using the .pkg from the releases page).

---

### How to uninstall

- OPTION 1: Run the .pkg and choose `Uninstall` (removes every trace, settings and live running toggles),
- OPTION 2: run `brew uninstall --cask --zap byper`

---

### Project layout

```text
src/                    ## The engine: main.c (dispatcher + TUI), powerui.m (PowerUIAgent
                        bridge), smc.c (SMC registers), battery.c, power.c (rails + cells)
                        
src/app/                ## The SwiftUI menu bar application and helper
pkg/                    ## Package builder scripts
completions/            ## Zsh and Bash shell completion
scripts/                ## Changelog extractor and release tooling
assets/releases/        ## Release showcase screenshots
docs/                   ## Structured up-to-date documentation
docs/images/            ## Menu bar icon showcase
docs/ui/                ## UI screenshots and feature walkthrough
.github/                ## Workflows, issue templates and PR template
```

Installed paths:

| path-> | ////////////////////////////////////////////////////////////////////////////////////////// |
|---|---|
| `/usr/local/bin/byper` | SUID-root CLI (`chown root:wheel`, `chmod 4755`) |
| `/usr/local/bin/byp`, `/usr/local/bin/chbypass` | Symlinks to the same binary |
| `/usr/local/bin/byper-mon.command` (+ `byp-mon.command`) | Standalone monitor, from `install.sh` |
| `/usr/local/share/zsh/site-functions/_byper`, `_byp` | Zsh completions |
| `/usr/local/share/bash-completion/completions/byper`, `byp` | Bash completions |
| `/Applications/byper.app` | Menu bar app |



### Credits
Nikita Prokopov (FiraCode) [github.com/tonsky/FiraCode](https://github.com/tonsky/FiraCode)

### License
> Released under the [MIT License](LICENSE).
