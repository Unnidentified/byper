# Menu Bar UI and Features

This guide covers how the `byper.app` menu bar icon and popover look, how each control works, and what features are built into the app.

## Collapsed popover

<img src="popover-collapsed.png" width="480" align="left" alt="The byper popover collapsed: the master slider on the left, the battery temperature graph, the power and voltage readout, and the four rows for Byper, Powersave, Caffeinate and Settings">

&nbsp;

### Master slider and top bar

- **Master slider (left)**: Dragging the vertical slider down progressively dims and disables active controls (bypass, powersave, caffeinate and settings). At the bottom it snapshots the active state; sliding it back to the top restores your previous toggles.
- **Top bar**: Shows the current battery percentage, a status progress bar across the upper edge (green when charging, copper on bypass hold, gold in Low Power Mode, red at 20% or below), and a power button to quit `byper.app`.
- **Temperature graph**: Displays a 24-point battery temperature curve (`°C`) and an elapsed timer (`0.00s`) while a `PowerUIAgent` bypass switch is in flight.
- **Power readout**: Displays live system/battery power draw and pack voltage (`W @ V`) above `batt-temp`.

<br clear="left">

&nbsp;

## Expanded rows

<img src="popover-expanded.png" width="480" align="left" alt="The same popover with the Byper, Powersave and Caffeinate rows expanded, showing Off on exit, Per app and the four Caffeinate condition checkboxes">

&nbsp;

Each row expands to expose its options. The compact label underneath each row title summarizes its currently armed flags at a glance.

### Byper (`off.on.exit`)

- **Toggle switch**: Engages or releases hardware charge bypass. While bypass is active, the Mac draws power strictly from the adapter (`0 mA` net battery draw) and holds the battery at its current percentage. Also remembers the bypass state across unplug/replug when automations are configured.
- **Off on exit**: Automatically resumes normal charging when `byper.app` quits.

### Powersave (`p.app`)

- **Toggle switch**: Manually toggles macOS Low Power Mode. Manual control always takes precedence over per-app automation.
- **Per app**: Automatically enables Low Power Mode whenever a chosen application is frontmost, and restores it when switching away.

### Caffeinate (`byp`, `lid`, `ch`, `p.app`)

- **Toggle switch**: Manual always-on override to keep the display and system awake.
- **On bypass (`byp`)**: Holds display and idle sleep while a bypass hold is active.
- **On lid close (`lid`)**: Holds the privileged `SleepDisabled` switch (`pmset -a disablesleep`) while armed so the Mac stays awake when the lid is shut. Cleared cleanly on disarm, quit, launch and uninstall.
- **On charger (`ch`)**: Holds display and idle sleep whenever an AC adapter is attached.
- **Per app (`p.app`)**: Holds display and idle sleep whenever any selected application is frontmost.

### Settings (`conn`, `disp`, `login`)

- **Auto Bypass on Connect (`conn`)**: Engages bypass automatically when a charger is connected.
- **Auto Bypass at Login (`login`)**: Engages bypass automatically when `byper.app` launches at login.
- **Auto Bypass on Display (`disp`)**: Engages bypass automatically when an external display attaches.
- **Logger & Export**: Records second-by-second battery power, temperature and charging history to a CSV file (`byper-session-<timestamp>.csv`) on your Desktop.

## Shortcuts, Intents, and Appearance

- **Menu bar icon**: Draws natively at 12 pt (`25.5 x 12` point design space) to match the system battery icon, including a lightning bolt while charging, intentional mode colours (green charging, copper bypass, gold Low Power Mode, red at 20% or below, monochrome idle), and automatic light/dark adaptation to the menu bar wallpaper.
- **Global hotkey**: `Cmd+Opt+B` toggles bypass from anywhere.
- **App Intents (macOS 13+)**: Exposes bypass on, off and toggle actions to Shortcuts and Siri.
- **Liquid Glass and fallback**: Uses a unified notched Liquid Glass shell on macOS 26+, falling back automatically to a solid dark panel when Reduce Transparency is enabled or on older macOS releases.
