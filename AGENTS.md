# Always-On Display — technical notes

Omarchy shell plugin (Quickshell/QML), id `costafot.aod`. Turns the second
monitor (the Asus XG27ACSR on `HDMI-A-1`) into a phone-style always-on
display: black layer, dim clock and date, backlight down over DDC/CI.

- `Service.qml` — all the logic; runs inside `omarchy-shell` (`keepLoaded`).
- `BarWidget.qml` — monitor icon in the bar, highlighted while on; click toggles.
- `i18n/en.json` — tooltip strings.
- Board: Linear project `omarchy-aod` (team COS, label `omarchy`); first issue COS-354.

## Installed as

A symlink, `~/.config/omarchy/plugins/costafot.aod` → this repo, enabled in
`bar.layout.right` of `~/.config/omarchy/shell.json` before `omarchy.monitor`.
Keybind `SUPER + ALT + D` in `~/.config/hypr/bindings.lua` runs
`omarchy-shell aod toggle`. Symlinked plugins don't hot-reload reliably on this
box: after editing QML, `omarchy-restart-shell`.

## How it works

- The overlay is one `PanelWindow` on the `WlrLayer.Overlay` layer, on the
  screen whose `name` equals `monitorName`. It takes pointer input so clicks
  never reach the hidden windows, hides the cursor over it, and turns off on
  double-click. No keyboard focus: keys still go to whatever was focused.
- Audio is untouched by design (Costa wants YouTube to keep playing).
  Silence (`salted.silence`) counts the Asus workspace as active either way,
  so it doesn't mute it.
- Backlight goes through Omarchy's `omarchy-brightness-display-ddc <connector>
  [N%]` (bus detection and caching are its job). On: read the current percent,
  save it, set `dimPercent` (1, the helper's floor). Off: restore the saved
  value, or `fallbackPercent` (50) when it is unknown. Each DDC call takes
  about a second. `ddcTarget` remembers the last state asked for, so a failed
  call is not retried in a loop; every toggle sets it again.
- State (`active`, `savedBrightness`) lives in
  `~/.local/state/costafot-aod.json`. The monitor keeps its own brightness
  through a shell restart or a reboot, so on load the overlay comes back if it
  was on, with the value to restore.
- The clock jumps to a random spot near the centre every minute (`driftX`,
  `driftY`) to spread the glow. Minute ticks are scheduled from epoch time,
  like the shell's own `WallClock`, not `SystemClock`.
- If the monitor disappears (unplugged, or the HDMI switch moves it to the
  laptop) the mode turns off; DDC can't reach it then, so the brightness is
  restored 3 s after it comes back. While it is gone the Asus stays at 1% for
  whatever else it shows.

## IPC

`omarchy-shell aod status|enable|disable|toggle`. `status` is JSON:
`active`, `monitor`, `available`, `savedBrightness`.
