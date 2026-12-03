# Menu Bar UI and Features

This guide covers how the `byper.app` menu bar icon, notched Liquid Glass popover, and interactive `byper` terminal TUI look and work across light, dark, black, and mixed desktop backgrounds.

## Gallery

| Settings (mixed background) | Expanded rows (darker background) |
|---|---|
| <img src="popover-mixed.png" width="300" alt="The byper popover collapsed over a black background, showing the adaptive orange 81 menu bar pill, notched Liquid Glass shell, master slider, battery temperature graph, charger readout, and four rows"> | <img src="popover-dark.png" width="300" alt="The byper popover over a darker background with Byper, Powersave, and Caffeinate expanded to show Off on exit, Per app, On bypass, On lid close, On charger, and Per app"> |
| **Collapsed (black background)** | **Collapsed (lighter background)** |
| <img src="popover-black.png" width="300" alt="The byper popover over a mixed light and dark background with Settings expanded to show Auto Bypass on Connect, Auto Bypass at Login, Auto Bypass on Display, Logger, and Export"> | <img src="popover-light.png" width="300" alt="The byper popover collapsed over a lighter background, showing light menu bar pill and Liquid Glass contrast adaptation"> |

| Terminal TUI (`byper`) |
|---|
| <img src="tui-monitor.png" width="640" alt="The interactive byper terminal monitor showing 81% battery hold, wall-to-laptop power flow on a 65W adapter, 0 mA battery draw, and keyboard shortcuts"> |

---

## Popover Shell and Readouts

As shown in **Collapsed (black background)** and **Collapsed (lighter background)** above:

- **Menu bar pill**: Draws natively at 12 pt (`25.5 x 12` point design space) to match the system battery icon, including a lightning bolt while charging, intentional mode colours (green charging, copper bypass, gold Low Power Mode, red at 20% or below, monochrome idle), and automatic light/dark adaptation across dark, black, mixed, and light menu bar wallpapers.
- **Top bar**: Shows a notched Liquid Glass shell (`Reduce Transparency` and older macOS releases fall back automatically to a solid dark panel), a top status progress bar (matching the active battery/mode state), the current battery percentage, and a power button to quit `byper.app`.
- **Master slider (left)**: Dragging the vertical slider down progressively dims and disables active controls (`Byper`, `Powersave`, `Caffeinate`, and `Settings`). At the bottom it snapshots the active state; sliding it back to the top restores your previous toggles.
- **Temperature graph**: Displays a 24-point battery temperature curve (`°C`) and an elapsed timer (`0.00s`) while a `PowerUIAgent` bypass switch is in flight.
- **Power readout**: Displays live adapter/battery power negotiation (such as `20V @ 3.24A (65W)`) above `batt-temp`.

## Controls and Expanded Rows

As shown in **Expanded rows (darker background)** above, expanding each row reveals its options, while the compact label underneath each row title summarizes armed flags at a glance:

### Byper (`off.on.exit`)

- **Toggle switch**: Engages or releases hardware charge bypass. While bypass is active, the Mac draws power strictly from the adapter (`0 mA` net battery draw) and holds the battery at its current percentage. It also remembers the bypass state across unplug/replug when automations are configured.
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

As shown in **Settings (mixed background)** above, expanding **Settings** reveals automation and telemetry logging options:

- **Auto Bypass on Connect (`conn`)**: Engages bypass automatically when a charger is connected.
- **Auto Bypass at Login (`login`)**: Engages bypass automatically when `byper.app` launches at login.
- **Auto Bypass on Display (`disp`)**: Engages bypass automatically when an external display attaches.
- **Logger & Export**: Records second-by-second battery power, temperature, and charging history to a CSV file (`byper-session-<timestamp>.csv`) on your Desktop.

## Terminal TUI (`byper`)

As shown in **Terminal TUI (`byper`)** above, running `byper` with no arguments opens a lightweight interactive terminal monitor without the menu bar app:

- **Live status header**: Shows elapsed session time, current state narrative (`wall is running the laptop. battery is resting at 81%.`), and a graphical charge bar.
- **Power flow lines**: Displays wall-to-laptop draw (`W`, adapter wattage, load percentage) alongside wall-to-battery flow (`mA` draw and `valve closed` during bypass hold).
- **Keyboard shortcuts**: Toggle bypass (`[t]`), reveal raw SMC/cell telemetry (`[r]`), export a startup/session CSV log (`[e]`), or quit (`[q]`).

## Shortcuts and App Intents

- **Global hotkey**: `Cmd+Opt+B` toggles bypass from anywhere while `byper.app` is running.
- **App Intents (macOS 13+)**: Exposes bypass on, off, and toggle actions to Shortcuts and Siri.
