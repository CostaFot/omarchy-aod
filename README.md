# Always-On Display for Omarchy

<img src="preview.png" width="360" alt="the second monitor black, with a dim clock and the date">

Turns a monitor into an always-on display, like the one on a phone. Black screen, a dim clock and the date, backlight turned down. Toggle it off and everything is back where you left it.

Made for the monitor on the side with YouTube on it, for when it stops being on the side and starts being the thing you're watching.

```bash
omarchy plugin add https://github.com/CostaFot/omarchy-aod --enable
```

## Using it

* Click the monitor icon in the bar and the monitor that bar is on goes dark. Every monitor gets its own, and more than one can be on at once
* Press Esc while that screen has focus, or double-click it, to turn it off. Single clicks do nothing, so nothing underneath gets clicked by accident
* The cursor hides while it's over the black
* It stays on through a shell restart or a reboot, until you turn it off

For a keybind that toggles the focused monitor, add this to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + D", "Always-on display (focused monitor)", "omarchy-shell aod toggle")
```

## CLI

```bash
omarchy-shell aod toggle                    # the focused monitor, same for enable / disable
omarchy-shell aod toggleMonitor HDMI-A-1    # a named one
omarchy-shell aod disableAll
omarchy-shell aod status
```

## Configuration

Properties at the top of `Service.qml`:

| Property | Default | What it does |
|---|---|---|
| `dimPercent` | `1` | backlight while it's on |
| `fallbackPercent` | `50` | brightness to go back to if the old one got lost |
| `textOpacity` | `0.35` | how bright the clock and date are |
| `driftX`, `driftY` | `0.1`, `0.18` | how far the clock moves every minute, so it doesn't sit on the same pixels for hours |

## Limitations

* Sound keeps playing, only the picture goes. Pause the video yourself if you want quiet too
* The backlight part needs a monitor that does DDC/CI. Without it you still get the black screen, it just glows a bit on IPS panels
* 1% is as low as Omarchy's brightness helper goes
* If the monitor gets switched to another input while it's on, it stays dimmed there until it's back on this machine
