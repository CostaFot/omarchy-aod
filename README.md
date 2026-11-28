# Always-On Display

<img src="assets/hero.gif" width="600" alt="the clock, the date, the song playing and a sound wave moving with it, over a dimmed wallpaper">

An [Omarchy](https://omarchy.org) shell plugin that blacks out a monitor, leaves a dim clock and the date on it like a phone's always-on display, and drops its backlight to 1%. Off puts the picture and the brightness back.

Sound keeps playing.

<img src="assets/panel.gif" width="742" alt="the settings panel switching the background, the clock height and the sound wave, the monitor changing beside it">

## Install

```bash
omarchy plugin add https://github.com/CostaFot/omarchy-aod --enable
```

A monitor icon appears in every bar. Click it to black out that bar's monitor, right-click for settings. Esc on the focused screen or a double-click brings it back. Single clicks on the black do nothing, and it stays on through a reboot.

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
omarchy-shell aod set textOpacity 0.5      # also: unset <key>
omarchy-shell aod status
```

## Configuration

The panel writes to the plugin's entry in `~/.config/omarchy/shell.json`. Hand edits there need a shell restart (`omarchy-restart-shell`).

- `background` — `black` or `wallpaper` (black).
- `wallpaperOpacity` — how much of the wallpaper shows (0.4).
- `clockFace` — `digital`, `stacked` (hours over minutes) or `analog` (digital).
- `accent` — the clock in the theme's accent colour (false).
- `textOpacity` — clock and date brightness (0.35).
- `nightMode` — `off`, `night` or `always` (off). Red clock and wallpaper. Night is full tint to sunrise in [Sunset Night Light](https://github.com/matt-shearing/omarchy-nightlight-auto), 22:00–07:00 without it.
- `nightFrom`, `nightTo` — night hours of your own, `HH:MM`.
- `clockX`, `clockY` — clock position, 0 to 1 across and down (0.5, 0.5).
- `driftX`, `driftY` — how far the clock jumps every minute (0, 0).
- `nowPlaying` — cover, title and artist of what's playing (false).
- `soundWave` — bars that move with the sound (false). Real spectrum with `cava` installed, overall loudness without.
- `notificationIcons` — icons of the apps with notifications since the screen went black that you haven't dismissed or clicked (false).
- `edgeLighting` — the edges glow in the app's colour when a notification arrives (false). Stays dark under Do Not Disturb.
- `dimPercent` — backlight while on (1).
- `fallbackPercent` — brightness to restore if the old value got lost (50).

## Limitations

- The backlight needs DDC/CI. Without it the screen still goes black, but an IPS panel glows.
- 1% is as low as Omarchy's brightness helper goes.
- A monitor switched to another input while it's on stays at 1% until it comes back.
- Brave reports one player for all its tabs, so now playing can show the wrong tab.
- Notification icons can't tell whether you saw a toast on another monitor; only a dismiss or a click clears one.
