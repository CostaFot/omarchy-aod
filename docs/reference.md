# Always-On Display — technical notes

Omarchy shell plugin (Quickshell/QML), id `costafot.aod`. Turns a monitor into
a phone-style always-on display: black layer, dim clock and date, backlight
down over DDC/CI. Built for the Asus on the side (`HDMI-A-1`), works on any.

This file stays out of the repo root on purpose: the marketplace reviewers
treat a root `AGENTS.md`/`CLAUDE.md` in a plugin as an instruction-injection
surface. The local `CLAUDE.md` that points here is git-excluded
(`.git/info/exclude`); don't commit one.

- `Service.qml` — all the logic; runs inside `omarchy-shell` (`keepLoaded`).
- `NotificationFeed.qml` — reads the shell's notification files for the
  unread icons and edge lighting; used by `Service.qml`.
- `BarWidget.qml` — a screen with clock hands in each bar, one even-odd
  `Shape` path through `BarIconButton.iconComponent` (Omarchy's own display
  widget, right next to it, already uses the monitor glyph; an "AOD" text
  label read as "AOO" at caption size); left click toggles the monitor that
  bar is on (`QsWindow.window.screen.name`), right click opens the panel.
- `Panel.qml` — settings popup (`KeyboardPanel`): background, wallpaper,
  clock face, accent colour, clock brightness, red (off / at night / always),
  clock height, drift on/off, now playing, sound wave, unread notification
  icons, edge lighting, backlight while on. Now playing and the sound wave
  work out of the box; their options stay folded until a click on the row
  (label or chevron) unfolds them, and fold again at shell start (Costa: the
  defaults should impress, customisation only after a click). The
  list sits in a `Flickable` that scrolls only when the screen is too short. IPC target
  `costafot.aod` (`open`/`close`/`toggle`) comes from the `Panel` base.
- `i18n/en.json` — tooltip strings.
- Theme colours are always `Commons.Color.*` (`import qs.Commons as Commons`
  next to the plain `import qs.Commons`, as the shell's own `Ui/Button.qml`
  does). From Qt 6.12 a bare `Color` next to `import QtQuick` is QtQuick's own
  type, so `Color.foreground` is `undefined` (checked offscreen on Qt 6.12.1).
  `Style` and `I18n` are not shadowed and stay plain. Marketplace compat flag
  `qt612-unqualified-color` on cc57be3, fixed in 0.1.1 (COS-375).
- Board: Linear project `omarchy-aod` (team COS, label `omarchy`); first issue COS-354.

## Installed as

A symlink, `~/.config/omarchy/plugins/costafot.aod` → this repo, enabled in
`bar.layout.right` of `~/.config/omarchy/shell.json` before `omarchy.monitor`.
Keybind `SUPER + ALT + D` in `~/.config/hypr/bindings.lua` runs
`omarchy-shell aod toggle` (the focused monitor). Symlinked plugins don't
hot-reload reliably on this box: after editing QML, `omarchy restart shell`.

## How it works

- State is per monitor, keyed by connector: `{ active, dimmed, saved, since }`
  (overlay up, backlight last asked to go down, percent to restore, when it
  last came on). Several
  monitors can be on at once.
- One `PanelWindow` per screen (`Variants` over `Quickshell.screens`) on the
  `WlrLayer.Overlay` layer, mapped only while that monitor is active. It takes
  pointer input so clicks never reach the hidden windows, hides the cursor,
  and turns off on double-click.
- Esc turns it off while its monitor has focus. The layer asks for
  `WlrKeyboardFocus.Exclusive` only while `Hyprland.focusedMonitor` is its
  monitor, `None` otherwise, so typing on the other monitors is untouched.
  Super keybinds still work over it (Hyprland handles them first).
- Audio is untouched by design (Costa wants YouTube to keep playing).
  Silence (`salted.silence`) counts every monitor's active workspace as
  focused, so it doesn't mute what's underneath.
- Backlight goes through Omarchy's `omarchy-brightness-display-ddc <connector>
  [N%]` (bus detection and caching are its job), one call at a time, about a
  second each. On: read the current percent, save it, set `dimPercent` (1, the
  helper's floor). Off: restore the saved value, or `fallbackPercent` (50) when
  it is unknown. `reconcileBacklight()` takes the first present monitor whose
  `dimmed` differs from `active`, sets `dimmed` before the call so the next
  look doesn't repeat it, and looks again when the call exits. A failed call
  puts `dimmed` back and is tried again after 5, 10 and 20 s, then left alone
  until the monitor is toggled or the screens change, so a monitor without DDC
  isn't asked forever (marketplace review of 79f62b3: a failed restore used to
  be saved as done and left the screen at 1%). `ddcFailures` in `status`.
- State lives in `~/.local/state/costafot-aod.json`. Monitors keep their own
  brightness through a shell restart or a reboot, so on load the overlays come
  back with the values to restore.
- A monitor that disappears (unplugged, or the HDMI switch moves the Asus to
  the laptop) loses its overlay but stays `dimmed`; DDC can't reach it, so the
  brightness is restored 3 s after it returns. While it is gone it stays at 1%
  for whatever else it shows.
- Settings are inline keys on the plugin's bar entry in `shell.json`
  (`background`, `wallpaperOpacity`, `dimPercent`, `fallbackPercent`,
  `textOpacity`, `clockFace`, `accent`, `nightMode`, `nightFrom`, `nightTo`,
  `clockX`, `clockY`, `driftX`, `driftY`, `nowPlaying`, `trackTime`,
  `trackInfo`, `soundWave`, `waveStyle`, `waveColor`, `wavePeaks`,
  `waveFalloff`, `waveBars`, `waveHeight`, `waveSmoothing`,
  `notificationIcons`, `edgeLighting`), read like Clippy reads its own:
  `shell.shellConfig`, else the 4.0.3 facade's `shell.barConfig` (property
  `configEntry`; `entry(name)` is the per-monitor state, don't reuse the name).
  Writes go through `setSettings()` → `shell.updateEntryInline`, which replaces
  the whole entry, so it refuses when the entry can't be read. Written keys sit
  in `pendingSettings` until the host reads them back, so panel and IPC changes
  apply at once, live on an overlay that is up (no remount). A hand edit of
  shell.json does not reach the service until the shell restarts (checked
  2026-11-28). The panel rounds slider values to two decimals.
- `background: "wallpaper"` draws `~/.local/state/omarchy/current/background`
  under the clock at `wallpaperOpacity`, loaded only while shown and uncached so
  it follows wallpaper changes, decoded at screen size. A video wallpaper fails
  to load and leaves black.
- Red (`nightMode`: `off`, `night`, `always`): one `MultiEffect`
  colorization on the `face` item (wallpaper, clock, cover, wave), wallpaper
  at half opacity while red. Night window: `nightFrom`/`nightTo` if both
  set, else Sunset Night Light's warmest step to the step after (sunrise),
  from `nightlight-auto show --json` every 30 min, else 22:00–07:00. Its
  pause is ignored. Flips on the minute tick, 3 s fade while the screen is
  up, instant at turn-on. `status` reports the window and its source.
- Now playing (`nowPlaying`, off by default): cover, title and artist of the
  first MPRIS player that is playing, static text. The cover loads only from a
  `file://` art URL (browsers hand over a cached copy); an `https://` one, as
  Spotify gives, is dropped so the shell never makes a network request
  (marketplace review of 79f62b3). Brave reports one player
  for the whole browser and gives it to the last tab that played, so an X video
  can replace the YouTube tab there.
- Under it (COS-364): `trackTime` (on by default) draws elapsed and total in
  seven-segment digits (`Segments`, Rectangles, no font) with a progress bar.
  MPRIS doesn't push position changes, so `player.position` is read once a
  second while shown; no length (a live stream) shows elapsed alone.
  `trackInfo` (off) shows the rate and channels of the player's PipeWire
  stream, matched by `application.name` against the MPRIS identity, rate from
  `node.rate` ("1/48000"); the nodes need a `PwObjectTracker` for their
  properties. A browser always says 48 kHz. Bitrate only from MPRIS metadata,
  which browsers don't fill.
- Sound wave (`soundWave`, off by default), running only while a screen is on
  and a player is playing. Defaults (Costa, 2026-11-28: they have to impress
  out of the box): `waveStyle` `bars` with `wavePeaks` caps (hang 0.4 s, then
  fall with gravity, `waveFalloff` × 3 heights/s², state per screen in the
  Canvas), `waveColor` `ramp` (green, yellow, red bottom to top), 48 bars.
  `bars`, `dots`, `fill` and `scope` are painted on a `Canvas` each frame (~5 %
  of a core, fill ~9 %); `wave` is the old Repeater of mirrored pills. The
  width stays that of 48 default bars whatever `waveBars` is.
- Spectrum: with `cava` on PATH (optional; installed here 2026-11-28, Costa's
  OK) the service writes a config to `$XDG_RUNTIME_DIR/costafot-aod-cava.conf`
  and reads cava's raw ASCII frames. No `XDG_RUNTIME_DIR`, no cava (never a
  shared `/tmp` path; marketplace reviewers read shell strings). `wave` asks for stereo (bass in the middle
  already; don't flip the halves), the others for mono (bass left, like
  Winamp). cava 1.0 has no gravity setting; `waveSmoothing` is its
  `noise_reduction`. A running `Process` keeps its old command, so a config
  change stops cava for 400 ms (`cavaRestart`) and starts it again. Without
  cava it falls back to a `PwNodePeakMonitor` on the default sink, scaled
  against the last ~1.5 s of peaks because mastered music barely moves the
  meter (0.57-0.59 on a metal album), drawn as a mirrored history.
- Scope: `pw-record` on the default sink's monitor (`stream.capture.sink`),
  mono 9600 Hz s16, through `od` as 320 numbers a line. `od` is the exec'd
  process; pw-record dies of SIGPIPE when it stops (checked, nothing left
  behind). Gain follows a decaying peak, the window starts at a rising zero
  crossing. cava 1.0's `waveform = 1` raw output only reads 0 or 1000, at any
  sensitivity (checked 2026-11-28). Both cava and pw-record are capture
  streams, so the bar's microphone icon shows "in use" while the wave runs.
- Clock faces (`clockFace`): `digital` (HH:mm, default), `stacked` (hours
  over minutes with a short rule, the bar's vertical clock at full size) and
  `analog` (twelve ticks, hour and minute hands, no seconds hand since the
  screen changes once a minute). The dial is one layer so the hands don't add
  up to a brighter spot where they cross at the text opacity; the hands sweep
  to the new minute only once the screen is fully up. `accent` draws the clock
  in the theme's accent colour, the date and the rest stay in the text colour.
- Notifications: the shell gives plugins nothing about them but Do Not
  Disturb, so `NotificationFeed.qml` watches the daemon's own files,
  `~/.local/state/omarchy/notifications/live.json` (cards on screen) and
  `history.json` (closed cards with `closed_reason`), rewritten within 250 ms
  of a change. Only sender and time are used, never the text. Watched only
  while a screen is on and one of the two settings is.
- Unread icons (`notificationIcons`, off by default): one per app
  (`groupKey`), newest first, at most six, for notifications since that
  monitor came on (`since`) that weren't dismissed, clicked or withdrawn
  (`dismissed`, `activated`, `closed`). Expired and silenced count as unread:
  every toast expires after a few seconds whether anyone saw it or not. The
  icon is found like the daemon's cards find it (icon theme by `appIcon`,
  `source`, `app`, then a desktop entry), plus a match on the entry's `Name`,
  since senders give the visible name ("Brave", "Claude") and
  `heuristicLookup` only tries ids and window classes. No icon: the sender's
  glyph (Omarchy's at U+E900+ in the `omarchy` font), else its first letter.
- Edge lighting (`edgeLighting`, off by default): a card that wasn't in
  `live.json` at the last read (and is under a minute old, so restored cards
  don't count) pulses the edges of every screen that is on, about 4 s.
  Silenced cards go straight to history, so Do Not Disturb keeps it dark; a
  critical one that bypasses DnD still lights it. Colour: the most vivid of
  `ColorQuantizer`'s colours from the app's icon, else the theme accent.
  The quantizer only reads files, not `image://icon/` URLs, so a themed icon
  is first found on disk (hicolor, then any theme). Cached per app while the
  feed runs. Inside `face`, so it turns red at night.
- The clock's centre sits at `clockX`, `clockY` (fractions of the screen, 0.5
  each), clamped inside it. `driftX`, `driftY` (0 by default: IPS doesn't burn
  in) make it jump to a random spot around there every minute. Minute ticks are scheduled from epoch time,
  like the shell's own `WallClock`, not `SystemClock`.

## README assets

`assets/` and `preview.png` are recorded on the Asus (portrait, 1440×2560)
with `gpu-screen-recorder -w HDMI-A-1`, settings driven over IPC, GIFs made
with ffmpeg (palettegen, sierra2_4a; bayer for the red fade, which is heavy).
Never record or screenshot DP-1: it's Costa's working screen. The demo track
is a temporary patch of `trackTitle`/`trackArtist`/`trackArt` in
`Service.qml` (cover cut from the wallpaper), never real album art; the panel
was opened on the Asus through a temporary `IpcHandler` in `BarWidget.qml`.
Revert both and restore the shell.json entry after a shoot. The panel closes
on any outside click, so a take needs nobody touching the mouse.

## IPC

`omarchy-shell aod <cmd>`:

| Command | Acts on |
|---|---|
| `toggle`, `enable`, `disable` | the focused monitor |
| `toggleMonitor <connector>` | a named monitor, e.g. `HDMI-A-1` |
| `disableAll` | every monitor that is on |
| `set <key> <value>`, `unset <key>` | a setting, as the panel writes it |
| `status` | JSON: the focused monitor, the per-monitor state and DDC failures |
