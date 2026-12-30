# Menu Bar UI and Features

This guide covers how the `byper.app` menu bar icon, notched Liquid Glass popover, and interactive `byper` terminal TUI look and work across background tones and macOS transparency settings. The popover screenshots were captured from `3.3.2` (`main`) with the neutral frosted grey glass shell, no windows behind the glass, and the native macOS menu bar selection pill (`tui-monitor.png` is from the unchanged terminal dashboard layout at `78%`).

## Gallery

### Background-free showcase (`#2c2c2c` cutout)

Generated with `scripts/make_release_cutout.py` in the `#2c2c2c` deeper-pill cutout style with layered drop shadows and preserved Display P3 color metadata. See [Showcase screenshots](../releasing.md#showcase-screenshots) for capture conditions and repeatable commands.

| Collapsed popover (`3.3.2`, cutout) |
| :---: |
| <img src="popover-cutout.png" width="340" alt="Background-free cutout of the byper 3.3.2 popover with a #2c2c2c menu bar selection pill, layered drop shadow, orange 29 battery icon, neutral frosted grey Liquid Glass shell, 26 pt master rail with equal 8 pt side gaps and concentric 18 pt knob, minimal 1 pt top-right corner, 15 pt bottom-right corner, and bold power button"> |

Every multi-column row below pairs screenshots of the same app state at identical pixel dimensions (`600 x 620` px) so cells align without blank padding.

### Collapsed popover across backgrounds

| Black background | Darker background |
|---|---|
| <img src="popover-black.png" width="300" alt="The byper 3.3.2 popover collapsed over a black background, showing the native menu bar pill with orange 29 battery icon, neutral frosted grey Liquid Glass shell, master slider, battery temperature graph, charger readout, and four rows"> | <img src="popover-dark.png" width="300" alt="The byper 3.3.2 popover collapsed over a darker forest background, showing the native menu bar selection pill with orange 29 battery icon and neutral frosted grey Liquid Glass shell"> |
| **Mixed background** | **Lighter background** |
| <img src="popover-mixed.png" width="300" alt="The byper 3.3.2 popover collapsed over a mixed light and dark background, showing Liquid Glass refraction across bright and dark areas behind the notched shell"> | <img src="popover-light.png" width="300" alt="The byper 3.3.2 popover collapsed over a light background, showing light menu bar pill adaptation and Liquid Glass contrast"> |

### Liquid Glass and transparency levels

Captured in the same collapsed state on the same mixed background (`jamespopsys/greenland-icerberg.jpeg`) while stepping macOS appearance settings:

| Clear (`NSGlassTintAmount = 0`) | Balanced (`NSGlassTintAmount = 0.5`) |
|---|---|
| <img src="glass-clear.png" width="300" alt="The byper 3.3.2 popover with macOS Liquid Glass set to Clear (NSGlassTintAmount = 0) over the mixed background, showing background refraction through the neutral frosted grey shell rim"> | <img src="glass-balanced.png" width="300" alt="The byper 3.3.2 popover with macOS Liquid Glass set to Balanced (NSGlassTintAmount = 0.5) over the mixed background, showing moderate frosting across the shell rim"> |
| **Tinted (`NSGlassTintAmount = 1`)** | **Reduce Transparency on (solid fallback)** |
| <img src="glass-tinted.png" width="300" alt="The byper 3.3.2 popover with macOS Liquid Glass set to Tinted (NSGlassTintAmount = 1) over the mixed background, showing stronger frosted glass"> | <img src="glass-solid.png" width="300" alt="The byper 3.3.2 popover with macOS Reduce Transparency enabled over the mixed background, falling back to the opaque neutral dark solid shell"> |

### Expanded states and Terminal TUI

| Expanded rows (darker background) |
|---|
| <img src="popover-expanded.png" width="300" alt="The byper 3.3.2 popover with Byper, Powersave, and Caffeinate expanded to show Off on exit, Per app, On bypass, On lid close, On charger, and Per app"> |

| Settings and session logger (mixed background) |
|---|
| <img src="popover-settings.png" width="300" alt="The byper 3.3.2 popover with Settings expanded to show Auto Bypass on Connect, Auto Bypass at Login, Auto Bypass on Display, Logger with Live session CSV subtitle, and full-width Export CSV button"> |

| Terminal TUI (`byper`) |
|---|
| <img src="tui-monitor.png" width="640" alt="The interactive byper terminal monitor showing 78% battery hold, wall-to-laptop power flow on a 65W adapter, 0 mA battery draw, and keyboard shortcuts"> |

---

## Popover Shell and Readouts

As shown in **Collapsed popover across backgrounds** above:

- **Menu bar pill**: Draws natively at 12 pt (`25.5 x 12` point design space) to match the system battery icon, with continuous squircle corners, semibold percentage digits, a lightning bolt while charging, intentional mode colours (green charging, copper bypass, gold Low Power Mode, red at 20% or below, monochrome idle), and automatic light/dark adaptation across dark, black, mixed, and light menu bar wallpapers. The selection highlight capsule comes directly from macOS via an invisible `1x1` `.applicationDefined` `NSPopover` anchor paired with `ByperPopoverPanel` so it clears immediately on close without stealing focus from active windows.
- **Top bar**: Shows a notched Liquid Glass shell (`231 pt` wide; minimal `1` pt top-right corner on both shell and inner card, `15` pt bottom-right corner on both, `26` pt outer / `15` pt inner left corners), a top status progress bar (kept `11 pt` from the left edge to clear the top-left curve, matching the active battery/mode state), the current battery percentage, and a bold height-matched power button `14` pt clear of the percentage to quit `byper.app`.
- **Master slider (left)**: A `26 pt` vertical rail with equal `8 pt` side gaps and a concentric `18 pt` knob (`4 pt` from the cap and sides). Dragging it down progressively dims and disables active controls (`Byper`, `Powersave`, `Caffeinate`, and `Settings`). At the bottom it snapshots the active state; sliding it back to the top restores your previous toggles.
- **Temperature graph**: Displays a 24-point battery temperature curve (`°C`) and an elapsed timer (`0.00s`) while a `PowerUIAgent` bypass switch is in flight.
- **Power readout**: Displays live adapter negotiation (such as `20V @ 3.24A (65W)`) when plugged in, or live battery discharge (`W @ V`) when unplugged, above `batt-temp`.

## Liquid Glass and Fallback Behavior

As shown in **Liquid Glass and transparency levels** above:

- **Clear (`NSGlassTintAmount = 0`)**: Uses `byper`'s neutral frosted grey glass tint (`#333432` at `0.48` opacity) while letting the wallpaper refract through the notched glass rim.
- **Balanced (`NSGlassTintAmount = 0.5`)**: Softens contrast behind the shell rim while preserving live background refraction.
- **Tinted (`NSGlassTintAmount = 1`)**: Stacks macOS's stronger frosting on top of the neutral grey tint for higher edge contrast over busy or bright wallpapers.
- **Reduce Transparency on**: Automatically bypasses Liquid Glass and renders the opaque neutral dark solid shell (`solidShell`, `#333333`). Older macOS releases before macOS 26 also use this solid shell.

## Controls and Expanded Rows

As shown in **Expanded rows (darker background)** above, expanding each row reveals its options, while the compact label underneath each row title summarizes armed flags at a glance:

### Byper (`off.on.exit`)

- **Toggle switch**: Engages or releases hardware charge bypass. While bypass is active and the adapter can meet system demand, the Mac draws power from the adapter (`0 mA` net battery draw) and holds the battery at its current percentage. See [limitations.md](../limitations.md#underpowered-adapters) for behavior on underpowered chargers.
- **Off on exit**: Automatically resumes normal charging when `byper.app` quits.

### Powersave (`p.app`)

- **Toggle switch**: Manually toggles macOS Low Power Mode. Manual control always takes precedence over per-app automation.
- **Per app**: Automatically enables Low Power Mode whenever a chosen application is frontmost, and restores it when switching away.

### Caffeinate (`byp`, `lid`, `ch`, `p.app`)

- **Toggle switch**: Manual always-on override to keep the display and system awake.
- **On bypass (`byp`)**: Holds display and idle sleep while a bypass hold is active.
- **On lid close (`lid`)**: Holds the privileged `SleepDisabled` switch (`pmset -a disablesleep`) while armed so the Mac stays awake when the lid is shut. Cleared cleanly on disarm, quit, launch, and uninstall.
- **On charger (`ch`)**: Holds display and idle sleep whenever an AC adapter is attached.
- **Per app (`p.app`)**: Holds display and idle sleep whenever any selected application is frontmost.

## Settings and Session Logging

As shown in **Settings and session logger (mixed background)** above, expanding **Settings** reveals automation and telemetry logging options:

- **Auto Bypass on Connect (`conn`)**: Engages bypass automatically when a charger is connected.
- **Auto Bypass at Login (`login`)**: Engages bypass automatically when `byper.app` launches at login.
- **Auto Bypass on Display (`disp`)**: Engages bypass automatically when an external display attaches.
- **Logger & Export**: Records second-by-second battery power, temperature, and charging history to a CSV file (`byper-session-<timestamp>.csv`) on your Desktop, stacked above a full-width `Export CSV` button so labels never wrap or clip.

## Terminal TUI (`byper`)

As shown in **Terminal TUI (`byper`)** above, running `byper` with no arguments opens a lightweight interactive terminal monitor without the menu bar app:

- **Live status header**: Shows elapsed session time, current state narrative (`wall is running the laptop. battery is resting at 78%.`), and a graphical charge bar.
- **Power flow lines**: Displays wall-to-laptop draw (`W`, adapter wattage, load percentage) alongside wall-to-battery flow (`mA` draw and `valve closed` during bypass hold).
- **Keyboard shortcuts**: Toggle bypass (`[t]`), reveal raw SMC/cell telemetry (`[r]`), export a startup/session CSV log (`[e]`), or quit (`[q]`).

## Shortcuts and App Intents

- **Global hotkey**: `Cmd+Opt+B` toggles bypass from anywhere while `byper.app` is running.
- **App Intents (macOS 13+)**: Exposes bypass on, off, and toggle actions to Shortcuts and Siri.
