# Always-On Display

<img src="preview.png" width="360" alt="a black monitor with a dim clock and the date">

An [Omarchy](https://omarchy.org) shell plugin that blacks out a monitor, leaves a dim clock and the date on it like a phone's always-on display, and drops its backlight to 1%. Off puts the picture and the brightness back.

Sound keeps playing.

## Install

```bash
omarchy plugin add https://github.com/CostaFot/omarchy-aod --enable
```

A monitor icon appears in every bar. Click it and that bar's monitor goes dark. Esc on the focused screen or a double-click brings it back. Single clicks on the black do nothing, and it stays on through a reboot.

Remove with `omarchy plugin remove costafot.aod`.

To toggle the focused monitor from a key, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + D", "Always-on display", "omarchy-shell aod toggle")
```

## CLI

```bash
omarchy-shell aod toggle                   # focused monitor, also: enable / disable
omarchy-shell aod toggleMonitor HDMI-A-1   # a named monitor
omarchy-shell aod disableAll
omarchy-shell aod status
```

## Configuration

Properties at the top of `Service.qml` (restart the shell to apply, `omarchy-restart-shell`):

- `dimPercent` — backlight while on (1).
- `fallbackPercent` — brightness to restore if the old value got lost (50).
- `textOpacity` — clock and date opacity (0.35).
- `driftX`, `driftY` — how far the clock moves every minute (0.1, 0.18).

## Limitations

- The backlight needs DDC/CI. Without it the screen still goes black, but an IPS panel glows.
- 1% is as low as Omarchy's brightness helper goes.
- A monitor switched to another input while it's on stays at 1% until it comes back.
