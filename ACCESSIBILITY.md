# Accessibility

byper aims to keep its menu bar indicator and popover readable and usable across macOS accessibility settings.

## Supported Features

- **Reduce Transparency**: On macOS 26+ when Reduce Transparency is enabled (and on older macOS versions), `GlassPopover` switches from the translucent Liquid Glass shell to a solid dark panel so text and controls remain legible.
- **Reduce Motion**: `PopoverPanelController` respects `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`, shortening panel close animations when enabled.
- **High-Contrast Menu Bar Pill**: Percentage digits and the charging bolt use dark ink (`0.91` black) over bright mode fills and a neutral grey track (`0.50` on dark bars, `0.20` on light bars) to meet a minimum 4.5:1 contrast ratio across both light and dark menu bars.
- **VoiceOver and AppKit Labels**: Interactive controls in the popover (`Master Switch`, `Byper`, `Powersave`, `Caffeinate`, `Settings`, app pickers, and condition checkboxes) carry explicit accessibility labels.
- **Keyboard Shortcut**: `Cmd+Opt+B` toggles bypass globally without requiring pointer navigation.

## Reporting Accessibility Issues

If you encounter a contrast issue, missing VoiceOver label, keyboard navigation barrier, or clipping with large text or accessibility settings, please open a bug report using the repository issue templates.
