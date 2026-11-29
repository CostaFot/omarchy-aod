# Always-On Display

<img src="assets/hero.gif" width="720" alt="the time, the date, the song playing with its progress bar, and a green-to-yellow spectrum analyser moving with the music, over a dimmed wallpaper">

An [Omarchy](https://omarchy.org) shell plugin that blacks out a monitor, leaves a dim clock and the date on it like a phone's always-on display, and drops its backlight to 1%. Off puts the picture and the brightness back.

Sound keeps playing.

## Install

```bash
omarchy plugin add https://github.com/CostaFot/omarchy-aod --enable
```

An icon of a screen with a clock appears in every bar. Click it to black out that bar's monitor, right-click for settings. Esc on the focused screen or a double-click brings it back. Single clicks on the black do nothing, and it stays on through a reboot.

To toggle the focused monitor from a key, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + D", "Always-on display", "omarchy-shell aod toggle")
```

The spectrum analyser uses `cava` when it's installed (it's in the Arch repos), and overall loudness without it.

Remove with `omarchy plugin remove costafot.aod`.

## Features

Out of the box it's the clock and the date on black. The rest is in the panel.

### Black or wallpaper

<img src="assets/backgrounds.jpg" width="816" alt="the same portrait monitor twice: the clock over a dimmed wallpaper, and the clock on black">

Plain black, or the wallpaper dimmed under the clock. It follows wallpaper changes.

### Three clocks

<img src="assets/faces.png" width="800" alt="digital, stacked and analog clock faces, each with the date under it">

Digital, stacked (the bar's vertical clock at full size) or analog, in the text colour or the theme's accent. Put it anywhere on the screen, or have it jump around a little every minute.

### Now playing and the sound wave

<img src="assets/waves.gif" width="688" alt="cover, title, artist and progress of the song playing, over a spectrum analyser cycling through bars, dots, fill, scope and wave">

Cover, title, artist and progress of whatever's playing, with a spectrum analyser under it: bars with caps that hang and then fall, dots, fill, scope (the waveform) or wave. Green to red, or the text or accent colour.

### Notifications

<img src="assets/notifications.gif" width="360" alt="a portrait monitor in always-on mode whose edges glow purple, green, then blue as the Discord, WhatsApp and Messages icons appear under the date">

An icon for every app with a notification you haven't dismissed or clicked since the screen went black, and the edges glow in the app's colour when one arrives. Only who sent it, never the text. Do Not Disturb keeps the edges dark.

### Red at night

<img src="assets/red.gif" width="480" alt="the clock, wallpaper, cover and spectrum analyser fading to red and back">

Everything on the screen goes red at night, or all the time. Night is [Sunset Night Light](https://github.com/matt-shearing/omarchy-nightlight-auto)'s full tint to sunrise, 22:00–07:00 without it, or hours of your own.

### Settings

<img src="assets/panel.gif" width="800" alt="the settings panel next to a screen that's on, switching the background and the clock face, which change on the screen as they're picked">

Right-click the icon. Changes show on a screen that's on as you make them. Now playing and the sound wave keep their options folded: click their row.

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
- `trackTime` — elapsed and total time under it, with a progress bar (true).
- `trackInfo` — sample rate and channels of the stream (false).
- `soundWave` — a spectrum analyser that moves with the sound (false). Real spectrum with `cava` installed, overall loudness without.
- `waveStyle` — `bars`, `dots`, `fill`, `scope` (the waveform) or `wave` (mirrored, fading out) (bars).
- `waveColor` — `ramp` (green to red), `text` or `accent` (ramp).
- `wavePeaks` — caps that hang over the bars, then fall (true).
- `waveFalloff` — how fast the caps fall, as a multiple (1).
- `waveBars` — number of bars, 8 to 128 (48).
- `waveHeight` — height, as a multiple of the default (1).
- `waveSmoothing` — cava's noise reduction, 0 fast and jumpy to 100 slow (77).
- `notificationIcons` — icons of the apps with notifications since the screen went black that you haven't dismissed or clicked (false).
- `edgeLighting` — the edges glow in the app's colour when a notification arrives (false). Stays dark under Do Not Disturb.
- `dimPercent` — backlight while on (1).
- `fallbackPercent` — brightness to restore if the old value got lost (50).

## Limitations

- The backlight needs DDC/CI. Without it the screen still goes black, but an IPS panel glows.
- 1% is as low as Omarchy's brightness helper goes.
- A monitor switched to another input while it's on stays at 1% until it comes back.
- Brave reports one player for all its tabs, so now playing can show the wrong tab.
- The sample rate is what the player hands PipeWire, not the file's: a browser says 48 kHz for everything. No bitrate unless the player puts one in its metadata, and browsers don't.
- The sound wave reads the speakers through a recording stream, so the bar's microphone icon shows as in use while it runs.
- Notification icons can't tell whether you saw a toast on another monitor; only a dismiss or a click clears one.
