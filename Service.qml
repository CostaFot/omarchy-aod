import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Always-on display for any monitor. On demand it covers a screen with a
// black layer showing a dim clock and date, and turns that monitor's
// backlight down over DDC/CI. Off removes the layer and puts the brightness
// back. Whatever plays underneath keeps playing; only the picture goes.
//
// The bar icon acts on the monitor its bar is on; IPC without a monitor
// name (the keybind) acts on the focused one. Several can be on at once.
Item {
  id: root

  property var shell: null

  // --- Configuration ---------------------------------------------------
  // Inline keys on our bar entry in shell.json, read the way Clippy reads
  // its own: the full config where the host injects it, else the plugin
  // facade's `barConfig` (omarchy 4.0.3+), which the shell reassigns on
  // every config write, so these bindings follow hand edits.
  readonly property var hostConfig: {
    if (!shell) return null
    if (shell.shellConfig) return shell.shellConfig
    return shell.barConfig ? ({ bar: shell.barConfig }) : null
  }
  readonly property var configEntry: {
    var layout = hostConfig && hostConfig.bar ? hostConfig.bar.layout : null
    var sections = ["left", "centerBegin", "center", "centerEnd", "right"]
    for (var s = 0; layout && s < sections.length; s++) {
      var arr = layout[sections[s]]
      if (!Array.isArray(arr)) continue
      for (var i = 0; i < arr.length; i++)
        if (arr[i] && arr[i].id === "costafot.aod") return arr[i]
    }
    return null
  }
  // Written (or dragged) but not yet read back from the host, which can lag
  // a write by a refresh (Clippy hit this); merged over the entry and dropped
  // once the host agrees, so the panel's changes show at once.
  property var pendingSettings: ({})
  readonly property var settings: {
    var out = ({})
    var base = configEntry || ({})
    for (var k in base) out[k] = base[k]
    for (var p in pendingSettings) {
      if (pendingSettings[p] === undefined) delete out[p]
      else out[p] = pendingSettings[p]
    }
    return out
  }
  onConfigEntryChanged: {
    if (!configEntry) return
    var next = ({})
    var dropped = false
    for (var k in pendingSettings) {
      var want = pendingSettings[k]
      if (want === undefined ? configEntry[k] === undefined : configEntry[k] === want) { dropped = true; continue }
      next[k] = want
    }
    if (dropped) pendingSettings = next
  }
  function setting(key, fallback, type) {
    var v = settings[key]
    return typeof v === type ? v : fallback
  }
  // Shows a value without writing it (a slider mid-drag).
  function previewSetting(key, value) {
    var next = Object.assign({}, pendingSettings)
    next[key] = value
    pendingSettings = next
  }
  // Writes keys to our shell.json entry; null removes one (back to default).
  // The host replaces the entry with what it is handed, so an entry we can't
  // read is never written: every key we didn't see would be lost.
  function setSettings(changes) {
    if (!shell || typeof shell.updateEntryInline !== "function" || !configEntry) return false
    var next = { id: "costafot.aod" }
    for (var k in settings) if (k !== "id") next[k] = settings[k]
    var pending = Object.assign({}, pendingSettings)
    for (var c in changes) {
      if (changes[c] === null || changes[c] === undefined) { delete next[c]; pending[c] = undefined }
      else { next[c] = changes[c]; pending[c] = changes[c] }
    }
    pendingSettings = pending
    shell.updateEntryInline("costafot.aod", next)
    return true
  }

  // Backlight while on, in percent (Omarchy's DDC helper clamps to 1..100).
  readonly property int dimPercent: setting("dimPercent", 1, "number")
  // Restored when the brightness from before is unknown (state file lost).
  readonly property int fallbackPercent: setting("fallbackPercent", 50, "number")
  // Clock and date opacity.
  readonly property real textOpacity: setting("textOpacity", 0.35, "number")
  // The clock: "digital" (HH:mm), "stacked" (hours over minutes, like the
  // bar's vertical clock) or "analog". `accent` draws it in the theme's
  // accent colour; the date and the rest stay in the text colour.
  readonly property string clockFace: {
    var v = setting("clockFace", "digital", "string")
    return v === "stacked" || v === "analog" ? v : "digital"
  }
  readonly property bool accentOn: setting("accent", false, "boolean")
  // Where the clock's centre sits, as a fraction of the screen (0.5 = middle).
  readonly property real clockX: setting("clockX", 0.5, "number")
  readonly property real clockY: setting("clockY", 0.5, "number")
  // How far the clock wanders from there each minute, as a fraction of the
  // screen. Off by default: the phone trick against burn-in, which an IPS
  // panel doesn't need.
  readonly property real driftX: setting("driftX", 0, "number")
  readonly property real driftY: setting("driftY", 0, "number")
  // "black", or "wallpaper": the current Omarchy wallpaper, dimmed, behind
  // the clock (what the iPhone's always-on display does).
  readonly property bool wallpaperOn: setting("background", "black", "string") === "wallpaper"
  readonly property real wallpaperOpacity: setting("wallpaperOpacity", 0.4, "number")
  // Under the date: what's playing (title, artist, cover), and a sound wave
  // that moves with whatever comes out of the speakers.
  readonly property bool nowPlayingOn: setting("nowPlaying", false, "boolean")
  readonly property bool soundWaveOn: setting("soundWave", false, "boolean")
  // Under now playing, Winamp 2 style: elapsed and total time in
  // seven-segment digits with a thin progress bar (on unless turned off),
  // and the stream's sample rate and channels.
  readonly property bool trackTimeOn: setting("trackTime", true, "boolean")
  readonly property bool trackInfoOn: setting("trackInfo", false, "boolean")
  // The wave's look, by default Winamp's analyser: bars with falling caps,
  // green to red. `waveStyle`: "bars", "dots" (a spectrum from the bottom,
  // bass on the left), "fill" (the area under it), "scope" (the waveform
  // itself) or "wave" (mirrored pills fading out, the quiet one).
  // `waveColor`: "ramp" (green, yellow, red going up), "text" or "accent".
  // `wavePeaks`: caps that hang over the bars and fall, `waveFalloff` times
  // as fast as the default.
  readonly property string waveStyle: {
    var v = setting("waveStyle", "bars", "string")
    return ["wave", "dots", "fill", "scope"].indexOf(v) >= 0 ? v : "bars"
  }
  readonly property string waveColor: {
    var v = setting("waveColor", "ramp", "string")
    return v === "text" || v === "accent" ? v : "ramp"
  }
  readonly property bool wavePeaksOn: setting("wavePeaks", true, "boolean")
  readonly property real waveFalloff: Math.max(0.1, Math.min(5, setting("waveFalloff", 1, "number")))
  // Bar count (even, for cava's stereo halves), height as a multiple of the
  // default, and cava's noise_reduction (0 fast and jumpy, 100 slow).
  readonly property int waveBars: Math.max(8, Math.min(128, Math.round(setting("waveBars", 48, "number") / 2) * 2))
  readonly property real waveHeight: Math.max(0.25, Math.min(4, setting("waveHeight", 1, "number")))
  readonly property int waveSmoothing: Math.max(0, Math.min(100, Math.round(setting("waveSmoothing", 77, "number"))))
  // Notifications: icons of the apps with unread ones under the date (Pixel),
  // and the screen's edges glowing in the app's colour when one lands
  // (Samsung's edge lighting).
  readonly property bool notificationIconsOn: setting("notificationIcons", false, "boolean")
  readonly property bool edgeLightingOn: setting("edgeLighting", false, "boolean")
  readonly property string wallpaperLink: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/current/background"
  // Red at night, like iPhone StandBy: "off", "night" or "always". Night is
  // `nightFrom` to `nightTo` ("HH:MM") when both are set, else Sunset Night
  // Light's schedule when it is installed, else 22:00 to 07:00.
  readonly property string nightMode: {
    var v = setting("nightMode", "off", "string")
    return v === "night" || v === "always" ? v : "off"
  }
  readonly property string nightFrom: setting("nightFrom", "", "string")
  readonly property string nightTo: setting("nightTo", "", "string")
  readonly property color nightColor: "#ff2015"

  // --- State ------------------------------------------------------------
  // Per monitor, keyed by connector name: { active, dimmed, saved, since }.
  //   active  the overlay is up
  //   dimmed  the backlight is down, as far as DDC last said; it follows
  //           `active` whenever the two differ
  //   saved   brightness percent to restore, -1 = unknown
  //   since   when the overlay last came on (epoch seconds): notifications
  //           from then on count as unread on it
  // Reassigned on every change so bindings see it.
  property var monitors: ({})
  property bool loaded: false

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/costafot-aod.json"

  readonly property bool anyActive: {
    for (var name in monitors)
      if (monitors[name].active) return true
    return false
  }

  function entry(name) {
    var e = monitors[name]
    return e ? e : { active: false, dimmed: false, saved: -1, since: 0 }
  }

  function isActive(name) {
    var e = monitors[name]
    return !!(e && e.active)
  }

  function update(name, patch) {
    var next = Object.assign({}, monitors)
    var e = Object.assign({}, entry(name), patch)
    if (!e.active && !e.dimmed && e.saved < 0) delete next[name]
    else next[name] = e
    monitors = next
  }

  function present(name) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++)
      if (screens[i].name === name) return true
    return false
  }

  function focusedName() {
    return Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
  }

  function setActive(name, value) {
    if (!name || (value && !present(name))) return false
    if (isActive(name) === value) return value
    setFailure(name, null)
    update(name, value ? { active: true, since: Date.now() / 1000 } : { active: false })
    persist()
    reconcileBacklight()
    return value
  }

  // No name: the focused monitor.
  function toggle(name) {
    var target = name || focusedName()
    return setActive(target, !isActive(target))
  }

  function disableAll() {
    for (var name in monitors)
      if (monitors[name].active) setActive(name, false)
  }

  function persist() {
    if (!loaded) return
    stateFile.setText(JSON.stringify({ monitors: root.monitors }) + "\n")
  }

  // --- Backlight ---------------------------------------------------------
  // One DDC call at a time, each about a second: take the first present
  // monitor whose backlight doesn't match its overlay, then look again.
  // `dimmed` changes before the call so the next look doesn't repeat it, and
  // goes back if the call fails. A failed monitor is tried again after 5, 10
  // and 20 s, then left alone until it is toggled or comes back (a monitor
  // without DDC would otherwise be asked forever).
  readonly property int ddcRetries: 3
  // Per monitor, not persisted: { count, at } (failed calls in a row, epoch
  // ms of the next try).
  property var ddcFailures: ({})

  function setFailure(name, f) {
    var next = Object.assign({}, ddcFailures)
    if (f) next[name] = f
    else delete next[name]
    ddcFailures = next
  }

  function reconcileBacklight() {
    if (!loaded || ddc.running) return
    var now = Date.now()
    var wait = -1
    for (var name in monitors) {
      var e = monitors[name]
      if (e.dimmed === e.active || !present(name)) continue
      var f = ddcFailures[name]
      if (f && f.count > ddcRetries) continue
      if (f && f.at > now) {
        if (wait < 0 || f.at - now < wait) wait = f.at - now
        continue
      }
      update(name, { dimmed: e.active })
      ddc.monitor = name
      if (e.active) {
        ddc.mode = "dim"
        ddc.command = ["bash", "-c",
          'b=$(omarchy-brightness-display-ddc "$1") || exit 1; echo "$b"; omarchy-brightness-display-ddc "$1" "$2%" >/dev/null',
          "aod", name, String(dimPercent)]
      } else {
        var target = e.saved > dimPercent ? e.saved : fallbackPercent
        ddc.mode = "restore"
        ddc.command = ["omarchy-brightness-display-ddc", name, target + "%"]
      }
      ddc.running = true
      return
    }
    if (wait >= 0) {
      ddcRetry.interval = wait + 50
      ddcRetry.restart()
    }
  }

  Timer {
    id: ddcRetry
    onTriggered: root.reconcileBacklight()
  }

  Process {
    id: ddc
    property string mode: ""
    property string monitor: ""
    stdout: StdioCollector { id: ddcOut }
    onExited: function (code) {
      if (mode === "dim") {
        // The read can succeed when the write fails: that is still the value
        // to restore. Already dim (a state file lost mid-session, or a write
        // that worked but failed): keep the old one.
        var before = parseInt(ddcOut.text.trim().split("\n")[0])
        if (before > root.dimPercent) root.update(monitor, { saved: before })
      }
      if (code === 0) {
        if (mode === "restore") root.update(monitor, { saved: -1 })
        root.setFailure(monitor, null)
      } else {
        root.update(monitor, { dimmed: mode === "restore" })
        var count = (root.ddcFailures[monitor] ? root.ddcFailures[monitor].count : 0) + 1
        root.setFailure(monitor, { count: count, at: Date.now() + 5000 * Math.pow(2, count - 1) })
        if (count > root.ddcRetries)
          console.warn("costafot.aod: DDC " + mode + " failed " + count + " times on " + monitor + ", giving up until it is toggled")
      }
      mode = ""
      root.persist()
      Qt.callLater(root.reconcileBacklight)
    }
  }

  // A monitor that goes away (unplugged, or switched to another input) drops
  // its overlay but stays marked dimmed: DDC can't reach it while it's gone,
  // so its brightness is put back a few seconds after it returns.
  function screensChanged() {
    if (!loaded) return
    // A monitor that comes back gets its retries again.
    ddcFailures = ({})
    var changed = false
    for (var name in monitors) {
      if (monitors[name].active && !present(name)) {
        update(name, { active: false })
        changed = true
      }
    }
    if (changed) persist()
    settleTimer.restart()
  }
  Connections {
    target: Quickshell
    function onScreensChanged() { root.screensChanged() }
  }
  Timer {
    id: settleTimer
    interval: 3000
    onTriggered: root.reconcileBacklight()
  }

  // State survives a shell restart and a reboot: monitors keep their own
  // brightness, so after either the backlight is still down and the overlay
  // has to come back with the value to restore.
  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      // Only the first load: our own writes must not be read back.
      if (root.loaded) return
      try {
        var s = JSON.parse(text())
        var next = {}
        if (s && s.monitors && typeof s.monitors === "object") {
          for (var name in s.monitors) {
            var e = s.monitors[name]
            next[name] = {
              active: e.active === true,
              dimmed: e.dimmed === true,
              saved: typeof e.saved === "number" ? e.saved : -1,
              // A state file from before `since` existed: from now.
              since: typeof e.since === "number" ? e.since : Date.now() / 1000
            }
          }
        }
        root.monitors = next
      } catch (err) {}
      root.loaded = true
      root.screensChanged()
    }
    onLoadFailed: {
      if (root.loaded) return
      root.loaded = true
    }
  }

  // --- Now playing -----------------------------------------------------------
  // The first player that is playing. Brave reports one player for the whole
  // browser and hands it to the last tab that played, so this can name an X
  // video over the YouTube tab; nothing to be done about that from here.
  readonly property var player: {
    var players = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < players.length; i++)
      if (players[i].isPlaying) return players[i]
    return null
  }
  readonly property string trackTitle: player ? (player.trackTitle || "") : ""
  readonly property string trackArtist: player ? (player.trackArtist || "") : ""
  // Local files only: browsers hand over a cached file:// copy, but some
  // players (Spotify) give an https:// URL, and the shell must not fetch it.
  readonly property string trackArt: {
    var url = player ? (player.trackArtUrl || "") : ""
    return url.indexOf("file://") === 0 ? url : ""
  }

  // Elapsed and total, in seconds, for the time readout. MPRIS doesn't push
  // the position as it moves, but reading it gives the current one, so it
  // is read once a second while shown. 0 length: a live stream, no bar.
  property real trackPosition: 0
  readonly property real trackLength: player && player.lengthSupported ? Math.max(0, player.length) : 0
  function readPosition() {
    trackPosition = player && player.positionSupported ? Math.max(0, player.position) : 0
  }
  onPlayerChanged: readPosition()
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.anyActive && root.nowPlayingOn && root.trackTimeOn && root.player !== null
    onTriggered: root.readPosition()
  }
  // "3:07", or "1:02:03" past the hour.
  function clockText(seconds) {
    var s = Math.max(0, Math.floor(seconds))
    var h = Math.floor(s / 3600)
    var m = Math.floor(s / 60) % 60
    var tail = (s % 60 < 10 ? ":0" : ":") + s % 60
    return h > 0 ? h + (m < 10 ? ":0" : ":") + m + tail : m + tail
  }

  // The player's PipeWire stream, found by application name (Brave's says
  // "Brave", as its MPRIS identity does), for the rate in node.rate
  // ("1/48000") and the channel count. PipeWire never sees the file's
  // bitrate; a player that puts one in its metadata gets it shown.
  readonly property bool trackInfoWanted: anyActive && nowPlayingOn && trackInfoOn && player !== null
  readonly property var playbackStreams: {
    if (!trackInfoWanted) return []
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    return nodes.filter(function (n) { return n && n.isStream && n.isSink })
  }
  PwObjectTracker { objects: root.playbackStreams }
  readonly property string trackFormat: {
    if (!trackInfoWanted) return ""
    var parts = []
    var meta = player.metadata || ({})
    for (var key in meta) {
      var rate = Number(meta[key])
      if (/bitrate/i.test(key) && rate > 0) {
        parts.push(Math.round(rate >= 10000 ? rate / 1000 : rate) + " kbps")
        break
      }
    }
    var want = String(player.identity || "").toLowerCase()
    for (var i = 0; want && i < playbackStreams.length; i++) {
      var node = playbackStreams[i]
      var props = node.properties || ({})
      var app = String(props["application.name"] || "").toLowerCase()
      if (!app || (want.indexOf(app) < 0 && app.indexOf(want) < 0)) continue
      var m = /^1\/(\d+)$/.exec(String(props["node.rate"] || ""))
      var hz = m ? Number(m[1]) : Number(props["audio.rate"] || 0)
      if (hz > 0) parts.push((hz / 1000).toFixed(1).replace(/\.0$/, "") + " kHz")
      var channels = node.audio ? node.audio.channels.length : Number(props["audio.channels"] || 0)
      if (channels > 0) parts.push(channels === 1 ? "mono" : channels === 2 ? "stereo" : channels + " ch")
      break
    }
    return parts.join(" · ")
  }

  // The sound wave: `bars` (0..1, display order) for the spectrum looks,
  // `scope` (-1..1) for the oscilloscope. Runs only while a screen is on
  // and something plays.
  //
  // With cava installed: a real spectrum. cava reads PipeWire, does the FFT
  // and streams one line of bar heights per frame. In stereo it already
  // mirrors the channels with the bass in the middle (flipping it put the
  // treble there instead, checked 2026-11-28); the bottom-up looks ask for
  // mono, bass to treble left to right, like Winamp's analyser.
  //
  // Without it: loudness from a PipeWire peak meter, kept as a short history
  // drawn mirrored, newest in the middle, so each beat spreads outwards. The
  // meter hardly moves on mastered music (a metal album sat at 0.57-0.59), so
  // each sample is scaled against the lowest and highest of the last ~1.5 s.
  readonly property bool waveRunning: anyActive && soundWaveOn && player !== null
  readonly property bool spectrumRunning: waveRunning && waveStyle !== "scope"
  property var bars: []
  property var scope: []
  onWaveRunningChanged: if (!waveRunning) { bars = []; scope = []; scopeLevel = 0; rawPeaks = []; history = [] }

  property bool cavaFound: false
  Process {
    running: true
    // cava's config goes in $XDG_RUNTIME_DIR, never a shared /tmp path; without it, the meter.
    command: ["sh", "-c", "[ -n \"$XDG_RUNTIME_DIR\" ] && command -v cava"]
    onExited: function (code) { root.cavaFound = code === 0 }
  }

  readonly property string cavaConfig: [
    "[general]", "framerate = 30", "bars = " + waveBars, "autosens = 1",
    "[input]", "method = pipewire", "source = auto",
    "[output]", "method = raw", "raw_target = /dev/stdout", "data_format = ascii",
    "ascii_max_range = 1000", "bar_delimiter = 59", "frame_delimiter = 10",
    "channels = " + (waveStyle === "wave" ? "stereo" : "mono"), "mono_option = average",
    "[smoothing]", "noise_reduction = " + waveSmoothing, ""
  ].join("\n")
  // A running Process keeps the command it started with, so a new config
  // stops cava for a moment and starts it again. The pause also saves a
  // restart for every step of a slider drag.
  onCavaConfigChanged: cavaRestart.restart()
  Timer { id: cavaRestart; interval: 400 }

  Process {
    id: cava
    running: root.spectrumRunning && root.cavaFound && !cavaRestart.running
    command: ["bash", "-c",
      '[ -n "$XDG_RUNTIME_DIR" ] || exit 1; f="$XDG_RUNTIME_DIR/costafot-aod-cava.conf"; printf "%s" "$1" > "$f"; exec cava -p "$f"',
      "aod", root.cavaConfig]
    stdout: SplitParser {
      onRead: function (line) {
        var raw = line.split(";")
        if (raw.length < root.waveBars) return
        var out = new Array(root.waveBars)
        for (var i = 0; i < root.waveBars; i++)
          out[i] = Math.max(0, Math.min(1, Number(raw[i]) / 1000))
        root.bars = out
      }
    }
  }

  property var rawPeaks: []
  property var history: []
  PwObjectTracker {
    objects: root.spectrumRunning && !root.cavaFound && Pipewire.defaultAudioSink ? [Pipewire.defaultAudioSink] : []
  }
  PwNodePeakMonitor {
    id: peakMonitor
    node: Pipewire.defaultAudioSink
    enabled: root.spectrumRunning && !root.cavaFound
  }
  Timer {
    interval: 33
    repeat: true
    running: root.spectrumRunning && !root.cavaFound
    onTriggered: {
      var peak = Math.max(0, Math.min(1, peakMonitor.peak))
      var raw = root.rawPeaks.slice(0, 44)
      raw.unshift(peak)
      root.rawPeaks = raw
      var lo = Math.min.apply(null, raw)
      var hi = Math.max.apply(null, raw)
      var level = peak < 0.005 ? 0 : 0.15 + 0.85 * (peak - lo) / Math.max(hi - lo, 0.03)
      var half = root.waveBars / 2
      var hist = root.history.slice(0, half - 1)
      hist.unshift(level)
      root.history = hist
      var out = new Array(root.waveBars)
      for (var i = 0; i < root.waveBars; i++) {
        var age = i < half ? half - 1 - i : i - half
        out[i] = age < hist.length ? hist[age] : 0
      }
      root.bars = out
    }
  }

  // The scope: samples of what the speakers play (the default sink's
  // monitor, mono, 9600 Hz, 16-bit) from pw-record, written out by od as
  // 320 numbers a line, 30 lines a second. cava 1.0 has a waveform mode,
  // but its raw output only ever reads 0 or 1000 (checked 2026-11-28).
  // od is what runs; pw-record dies on the broken pipe when it is stopped.
  property real scopeLevel: 0
  Process {
    id: scopeReader
    running: root.waveRunning && root.waveStyle === "scope"
    command: ["bash", "-c",
      'exec stdbuf -oL od -An -v -td2 -w640 < <(exec pw-record -P "{ stream.capture.sink = true node.name = costafot-aod-scope }" --rate 9600 --channels 1 --format s16 --raw --latency 20ms -)']
    stdout: SplitParser {
      onRead: function (line) { root.readScope(line) }
    }
  }
  function readScope(line) {
    var parts = line.trim().split(/\s+/)
    var n = parts.length
    if (n < 96) return
    var s = new Array(n)
    var peak = 0
    for (var i = 0; i < n; i++) {
      s[i] = Number(parts[i]) / 32768
      peak = Math.max(peak, Math.abs(s[i]))
    }
    // Scaled to the loudest of the last second or so, as the meter fallback
    // is: a quiet passage still fills the height, silence stays flat.
    scopeLevel = Math.max(peak, scopeLevel * 0.97)
    var gain = 0.9 / Math.max(scopeLevel, 0.03)
    // From the first rising zero crossing, so a held note stands still
    // instead of sliding along. 192 samples, 20 ms.
    var start = 0
    for (var j = 1; j < n / 3; j++)
      if (s[j - 1] < 0 && s[j] >= 0) { start = j; break }
    var len = Math.floor(n * 0.6)
    var out = new Array(len)
    for (var k = 0; k < len; k++) out[k] = Math.max(-1, Math.min(1, s[start + k] * gain))
    scope = out
  }

  // Winamp's analyser colours, bottom to top, and the same ramp for one
  // level (the wave look colours each pill by its height).
  readonly property color rampLow: "#2fbf1a"
  readonly property color rampMid: "#e0d010"
  readonly property color rampHigh: "#ef3110"
  function rampColor(t) {
    t = Math.max(0, Math.min(1, t))
    var low = t < 0.55
    var a = low ? rampLow : rampMid
    var b = low ? rampMid : rampHigh
    var f = low ? t / 0.55 : (t - 0.55) / 0.45
    return Qt.rgba(a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, 1)
  }

  // Seven-segment patterns for the time readout: bit 0 the top segment,
  // then clockwise round the edge, bit 6 the middle.
  readonly property var segmentPatterns: ({
    "0": 0x3f, "1": 0x06, "2": 0x5b, "3": 0x4f, "4": 0x66,
    "5": 0x6d, "6": 0x7d, "7": 0x07, "8": 0x7f, "9": 0x6f, "-": 0x40
  })

  // --- Notifications ---------------------------------------------------------
  // Read from the shell's notification files (NotificationFeed.qml), only
  // while a screen is on and one of the two is wanted.
  NotificationFeed {
    id: notes
    enabled: root.anyActive && (root.notificationIconsOn || root.edgeLightingOn)
    onArrived: function (row) {
      if (!root.edgeLightingOn) return
      var known = notes.colorFor(row)
      root.glowFor = notes.appId(row)
      root.glowColor = known ? known : Commons.Color.accent
      // Worked out in well under the fade-in; the glow takes the colour
      // when it comes.
      if (known === undefined) notes.lookUpColor(row)
      root.glowed()
    }
    onColorsChanged: if (root.glowFor !== "" && colors[root.glowFor]) root.glowColor = colors[root.glowFor]
  }
  // The colour of the glow: the app's, else the theme's accent.
  property color glowColor: Commons.Color.accent
  property string glowFor: ""
  signal glowed()

  // Up to six apps with unread notifications on a monitor that is on.
  function unreadFor(name) {
    var e = monitors[name]
    return e && e.active && notificationIconsOn ? notes.unreadSince(e.since || 0, 6) : []
  }

  // --- Night ---------------------------------------------------------------
  // With Sunset Night Light (contra.nightlight) installed, night starts at the
  // warmest step of its ramp, the `full_tint_by` hour when the evening is
  // meant to be winding down, and ends at the step after it, sunrise. Read
  // from its CLI every half hour; the times move about a minute a day. Its
  // pause doesn't count: that's about the screen's colours while working.
  property var nightSchedule: null
  function parseNightSchedule(text) {
    try {
      var steps = JSON.parse(text).steps
      var warmest = -1
      for (var i = 0; i < steps.length; i++) {
        var t = steps[i].temperature
        if (typeof t === "number" && (warmest < 0 || t < steps[warmest].temperature)) warmest = i
      }
      if (warmest < 0 || steps.length < 2) return null
      return { from: steps[warmest].time, to: steps[(warmest + 1) % steps.length].time }
    } catch (err) {
      return null
    }
  }
  Process {
    id: nightlightShow
    command: ["sh", "-c", "command -v nightlight-auto >/dev/null || exit 1; exec nightlight-auto show --json"]
    stdout: StdioCollector { id: nightlightOut }
    onExited: function (code) {
      root.nightSchedule = code === 0 ? root.parseNightSchedule(nightlightOut.text) : null
    }
  }
  Timer {
    interval: 30 * 60 * 1000
    repeat: true
    triggeredOnStart: true
    running: root.nightMode === "night"
    onTriggered: if (!nightlightShow.running) nightlightShow.running = true
  }

  // "HH:MM" to minutes since midnight, -1 when it isn't one.
  function clockMinutes(hhmm) {
    var m = /^(\d{1,2}):(\d{2})$/.exec(hhmm || "")
    if (!m || Number(m[1]) > 23 || Number(m[2]) > 59) return -1
    return Number(m[1]) * 60 + Number(m[2])
  }
  readonly property var nightWindow: {
    if (clockMinutes(nightFrom) >= 0 && clockMinutes(nightTo) >= 0)
      return { from: nightFrom, to: nightTo, source: "settings" }
    if (nightSchedule)
      return { from: nightSchedule.from, to: nightSchedule.to, source: "nightlight" }
    return { from: "22:00", to: "07:00", source: "default" }
  }
  // Follows `now`, so it flips on the minute tick while a screen is on.
  readonly property bool redNow: {
    if (nightMode === "always") return true
    if (nightMode !== "night") return false
    var m = now.getHours() * 60 + now.getMinutes()
    var from = clockMinutes(nightWindow.from)
    var to = clockMinutes(nightWindow.to)
    return from <= to ? m >= from && m < to : m >= from || m < to
  }

  // --- Overlay -------------------------------------------------------------
  // Minute tick from epoch time (see the shell's WallClock for why not
  // SystemClock: wall-time scheduling misfires in the repeated DST hour).
  property date now: new Date()
  function tick() {
    now = new Date()
    drift()
    minuteTick.interval = 60000 - (Date.now() % 60000) + 50
    minuteTick.restart()
  }
  onAnyActiveChanged: if (anyActive) tick(); else minuteTick.stop()
  Timer {
    id: minuteTick
    repeat: false
    onTriggered: root.tick()
  }

  // A hand of the analog clock: fills the dial and turns about its centre.
  component Hand: Item {
    id: hand
    property real length: 0
    property real thickness: 0
    property real angle: 0
    property color ink: Commons.Color.foreground
    // Off while the screen fades in, so it doesn't sweep from the time it
    // last showed.
    property bool animate: false
    anchors.fill: parent
    rotation: angle
    Behavior on rotation {
      enabled: hand.animate
      RotationAnimation { duration: Style.duration(400); direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic }
    }
    Rectangle {
      width: hand.thickness
      // A short tail past the centre, as on a real watch.
      height: hand.length + hand.thickness * 1.5
      x: (hand.width - width) / 2
      y: hand.height / 2 - hand.length
      radius: width / 2
      antialiasing: true
      color: hand.ink
    }
  }

  // Digits drawn as seven segments, like an old player's time display (no
  // font needed). Takes digits, ":" and "-".
  component Segments: Row {
    id: digits
    property string text: ""
    property real size: 20
    property color ink: Commons.Color.foreground
    readonly property real stroke: Math.max(1, Math.round(size * 0.11))
    readonly property real gap: Math.max(0.5, stroke * 0.25)
    spacing: Math.round(size * 0.14)

    Repeater {
      model: digits.text.length

      Item {
        id: glyph
        required property int index
        readonly property string ch: digits.text.charAt(index)
        readonly property bool colon: ch === ":"
        readonly property int pattern: root.segmentPatterns[ch] || 0
        width: colon ? digits.stroke : Math.round(digits.size * 0.52)
        height: digits.size

        Repeater {
          model: glyph.colon ? 2 : 0
          Rectangle {
            required property int index
            width: digits.stroke
            height: width
            y: digits.size * (index === 0 ? 0.3 : 0.7) - height / 2
            radius: width / 4
            color: digits.ink
          }
        }

        // a (top), b, c (right), d (bottom), e, f (left), g (middle).
        Repeater {
          model: glyph.colon ? 0 : 7
          Rectangle {
            required property int index
            readonly property bool across: index === 0 || index === 3 || index === 6
            readonly property real t: digits.stroke
            readonly property real g: digits.gap
            readonly property real h: digits.size
            x: across ? t / 2 + g : (index === 1 || index === 2 ? glyph.width - t : 0)
            y: index === 0 ? 0
              : index === 3 ? h - t
              : index === 6 ? (h - t) / 2
              : index === 1 || index === 5 ? t / 2 + g
              : h / 2 + g
            width: across ? glyph.width - t - 2 * g : t
            height: across ? t : h / 2 - t / 2 - 2 * g
            radius: t / 3
            antialiasing: true
            color: digits.ink
            visible: ((glyph.pattern >> index) & 1) === 1
          }
        }
      }
    }
  }

  // Clock position, as offsets from the centre in fractions of the screen.
  property real offsetX: 0
  property real offsetY: 0
  function drift() {
    offsetX = (Math.random() * 2 - 1) * driftX
    offsetY = (Math.random() * 2 - 1) * driftY
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: overlay
      required property var modelData
      readonly property bool shown: root.isActive(modelData.name)
      readonly property bool focusedHere: !!Hyprland.focusedMonitor && Hyprland.focusedMonitor.name === modelData.name

      screen: modelData
      visible: shown || veil.opacity > 0
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore

      WlrLayershell.namespace: "costafot-aod"
      WlrLayershell.layer: WlrLayer.Overlay
      // The keyboard only while this monitor has focus (the cursor is on it),
      // for Esc; otherwise typing goes to the windows on the other monitors.
      WlrLayershell.keyboardFocus: shown && focusedHere ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      Rectangle {
        id: veil
        anchors.fill: parent
        color: "black"
        opacity: overlay.shown ? 1 : 0
        focus: true
        Keys.onPressed: function (event) {
          if (event.key === Qt.Key_Escape) {
            root.setActive(overlay.modelData.name, false)
            event.accepted = true
          }
        }
        Behavior on opacity {
          NumberAnimation {
            duration: overlay.shown ? Style.duration(180) : Style.duration(120)
            easing.type: Easing.OutCubic
          }
        }

        // Everything drawn: wallpaper, clock, cover and wave. At night it all
        // goes through one red filter (colorization keeps the brightness,
        // swaps the colour), so the cover and wallpaper turn red with the
        // text. Fades over a few seconds when night starts with the screen
        // up; at once when the screen comes on already at night.
        Item {
          id: face
          anchors.fill: parent
          property real red: root.redNow ? 1 : 0
          Behavior on red {
            enabled: veil.opacity >= 1
            NumberAnimation { duration: Style.duration(3000); easing.type: Easing.InOutQuad }
          }
          layer.enabled: red > 0
          layer.effect: MultiEffect {
            colorization: face.red
            colorizationColor: root.nightColor
          }

          // Loaded only while shown, uncached, so each turn-on picks up the
          // wallpaper of the moment. Decoded at screen size: stock wallpapers
          // run to 10k px wide. A video wallpaper fails to load and leaves black.
          Image {
            anchors.fill: parent
            source: overlay.shown && root.wallpaperOn ? "file://" + root.wallpaperLink : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.ceil(overlay.width * overlay.screen.devicePixelRatio),
                                Math.ceil(overlay.height * overlay.screen.devicePixelRatio))
            asynchronous: true
            cache: false
            // Half as bright once red: in one hue the clock only stands out
            // by brightness, and it barely did over a red wallpaper.
            opacity: status === Image.Ready ? root.wallpaperOpacity * (1 - 0.5 * face.red) : 0
            Behavior on opacity {
              NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
            }
          }

          Column {
            id: stack
            readonly property real unit: Math.min(overlay.width, overlay.height)
            readonly property color ink: root.accentOn ? Commons.Color.accent : Commons.Color.foreground
            spacing: Math.round(overlay.width * 0.01)
            opacity: root.textOpacity
            x: Math.max(0, Math.min(overlay.width - width, (root.clockX + root.offsetX) * overlay.width - width / 2))
            y: Math.max(0, Math.min(overlay.height - height, (root.clockY + root.offsetY) * overlay.height - height / 2))

            Text {
              visible: root.clockFace === "digital"
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              color: stack.ink
              font.family: Style.fontFamily
              font.weight: Font.Light
              font.pixelSize: Math.round(stack.unit * 0.2)
              text: root.now.toLocaleTimeString(Qt.locale(I18n.formatLocale), "HH:mm")
            }

            // Hours over minutes with a short rule between, the bar's
            // vertical clock ("HH — mm") at full size. Digits have no
            // descenders, so the lines overlap their empty font leading.
            Column {
              id: stacked
              readonly property real size: Math.round(stack.unit * 0.18)
              visible: root.clockFace === "stacked"
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: -Math.round(size * 0.12)

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                color: stack.ink
                font.family: Style.fontFamily
                font.weight: Font.Light
                font.pixelSize: stacked.size
                text: root.now.toLocaleTimeString(Qt.locale(I18n.formatLocale), "HH")
              }
              Item {
                width: parent.width
                height: Math.round(stacked.size * 0.2)
                Rectangle {
                  anchors.centerIn: parent
                  width: Math.round(stacked.size * 0.4)
                  height: Math.max(2, Math.round(stacked.size * 0.035))
                  radius: height / 2
                  color: stack.ink
                }
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                color: stack.ink
                font.family: Style.fontFamily
                font.weight: Font.Light
                font.pixelSize: stacked.size
                text: root.now.toLocaleTimeString(Qt.locale(I18n.formatLocale), "mm")
              }
            }

            // Twelve ticks, an hour and a minute hand, no seconds: the screen
            // only changes once a minute. Drawn as one layer so the hands
            // don't add up to a brighter spot where they cross at the text
            // opacity.
            Item {
              id: dial
              readonly property real r: width / 2
              readonly property real minutes: root.now.getHours() % 12 * 60 + root.now.getMinutes()
              visible: root.clockFace === "analog"
              anchors.horizontalCenter: parent.horizontalCenter
              width: Math.round(stack.unit * 0.42)
              height: width
              layer.enabled: visible
              layer.smooth: true

              Repeater {
                model: 12
                Item {
                  required property int index
                  readonly property bool quarter: index % 3 === 0
                  anchors.fill: parent
                  rotation: index * 30
                  Rectangle {
                    width: Math.max(2, Math.round(dial.width * (parent.quarter ? 0.018 : 0.01)))
                    height: Math.round(dial.width * (parent.quarter ? 0.07 : 0.04))
                    x: (parent.width - width) / 2
                    y: 0
                    radius: width / 2
                    antialiasing: true
                    color: stack.ink
                    opacity: parent.quarter ? 1 : 0.6
                  }
                }
              }

              Hand {
                length: dial.r * 0.5
                thickness: Math.max(3, Math.round(dial.width * 0.035))
                angle: dial.minutes / 2
                ink: stack.ink
                animate: veil.opacity >= 1
              }
              Hand {
                length: dial.r * 0.82
                thickness: Math.max(2, Math.round(dial.width * 0.022))
                angle: root.now.getMinutes() * 6
                ink: stack.ink
                animate: veil.opacity >= 1
              }
              Rectangle {
                anchors.centerIn: parent
                width: Math.max(6, Math.round(dial.width * 0.055))
                height: width
                radius: width / 2
                antialiasing: true
                color: stack.ink
              }
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              color: Commons.Color.foreground
              font.family: Style.fontFamily
              font.pixelSize: Math.round(Math.min(overlay.width, overlay.height) * 0.035)
              // The dial has no font leading under it to keep the date off.
              topPadding: root.clockFace === "analog" ? Math.round(stack.unit * 0.03) : 0
              text: root.now.toLocaleDateString(Qt.locale(I18n.formatLocale), "dddd d MMMM")
            }

            // Apps with notifications since the screen came on that nobody
            // has dismissed or clicked, newest first: the icon the shell's
            // cards would show, else the sender's glyph or first letter.
            Row {
              id: unread
              readonly property real size: Math.round(stack.unit * 0.045)
              readonly property var apps: root.unreadFor(overlay.modelData.name)
              visible: apps.length > 0
              anchors.horizontalCenter: parent.horizontalCenter
              topPadding: Math.round(size * 0.5)
              spacing: Math.round(size * 0.5)

              Repeater {
                model: unread.apps

                Item {
                  id: appIcon
                  required property var modelData
                  readonly property string glyph: String(modelData.glyph || "")
                  width: unread.size
                  height: width

                  Image {
                    id: iconImage
                    anchors.fill: parent
                    source: notes.iconUrl(appIcon.modelData)
                    sourceSize: Qt.size(width * 2, height * 2)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    visible: status === Image.Ready
                  }

                  Rectangle {
                    anchors.fill: parent
                    visible: iconImage.status !== Image.Ready
                    radius: width / 2
                    color: "transparent"
                    border.width: appIcon.glyph ? 0 : Math.max(1, Math.round(width * 0.06))
                    border.color: Commons.Color.foreground

                    Text {
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      color: Commons.Color.foreground
                      // Omarchy's own marks sit at U+E900 and up, in its icon
                      // font; below that the glyph is a Nerd Font one.
                      font.family: appIcon.glyph && appIcon.glyph.codePointAt(0) >= 0xe900 && appIcon.glyph.codePointAt(0) <= 0xe9ff
                        ? "omarchy" : Style.fontFamily
                      font.weight: Font.DemiBold
                      font.pixelSize: Math.round(appIcon.width * (appIcon.glyph ? 0.8 : 0.5))
                      text: appIcon.glyph || String(appIcon.modelData.source || appIcon.modelData.app || "?").charAt(0).toUpperCase()
                    }
                  }
                }
              }
            }

            // Now playing: cover and two lines, static (no scrolling text).
            Row {
              id: nowPlaying
              readonly property real unit: Math.min(overlay.width, overlay.height) * 0.035
              // Wide enough for the progress bar to read as one.
              readonly property real textWidth: Math.min(Math.max(titleText.implicitWidth, artistText.implicitWidth,
                                                                  root.trackTimeOn ? unit * 10 : 0), overlay.width * 0.6)
              visible: root.nowPlayingOn && root.trackTitle !== ""
              anchors.horizontalCenter: parent.horizontalCenter
              topPadding: unit * 1.2
              spacing: unit * 0.6

              Image {
                id: cover
                width: nowPlaying.unit * 2.4
                height: width
                visible: status === Image.Ready
                source: nowPlaying.visible ? root.trackArt : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(width * 2, height * 2)
                asynchronous: true
                cache: false
              }

              Column {
                anchors.verticalCenter: cover.visible ? cover.verticalCenter : undefined
                spacing: nowPlaying.unit * 0.15

                Text {
                  id: titleText
                  width: nowPlaying.textWidth
                  textFormat: Text.PlainText
                  color: Commons.Color.foreground
                  font.family: Style.fontFamily
                  font.pixelSize: Math.round(nowPlaying.unit * 0.85)
                  elide: Text.ElideRight
                  text: root.trackTitle
                }
                Text {
                  id: artistText
                  width: nowPlaying.textWidth
                  visible: text !== ""
                  textFormat: Text.PlainText
                  color: Commons.Color.foreground
                  opacity: 0.7
                  font.family: Style.fontFamily
                  font.pixelSize: Math.round(nowPlaying.unit * 0.7)
                  elide: Text.ElideRight
                  text: root.trackArtist
                }

                // Elapsed, a thin progress bar, the total. A live stream
                // (no length) shows the elapsed time alone.
                Row {
                  id: trackTime
                  readonly property real digit: Math.round(nowPlaying.unit * 0.55)
                  readonly property bool known: root.trackLength > 0
                  visible: root.trackTimeOn
                  width: nowPlaying.textWidth
                  topPadding: Math.round(nowPlaying.unit * 0.2)
                  spacing: Math.round(nowPlaying.unit * 0.4)

                  Segments { id: elapsed; size: trackTime.digit; text: root.clockText(root.trackPosition) }
                  Item {
                    visible: trackTime.known
                    width: Math.max(0, trackTime.width - elapsed.width - total.width - trackTime.spacing * 2)
                    height: trackTime.digit
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width
                      height: Math.max(2, Math.round(nowPlaying.unit * 0.08))
                      radius: height / 2
                      color: Commons.Color.foreground
                      opacity: 0.25
                    }
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width * Math.min(1, root.trackPosition / Math.max(root.trackLength, 1))
                      height: Math.max(2, Math.round(nowPlaying.unit * 0.08))
                      radius: height / 2
                      color: Commons.Color.foreground
                    }
                  }
                  Segments { id: total; visible: trackTime.known; size: trackTime.digit; text: root.clockText(root.trackLength) }
                }

                Text {
                  width: nowPlaying.textWidth
                  visible: root.trackInfoOn && text !== ""
                  textFormat: Text.PlainText
                  color: Commons.Color.foreground
                  opacity: 0.7
                  font.family: Style.fontFamily
                  font.pixelSize: Math.round(nowPlaying.unit * 0.55)
                  font.letterSpacing: nowPlaying.unit * 0.04
                  elide: Text.ElideRight
                  text: root.trackFormat
                }
              }
            }

            // Sound wave, in one of five looks (`waveStyle`). The same width
            // whatever the bar count: 48 bars of the default width.
            Item {
              id: wave
              readonly property real unit: Math.min(overlay.width, overlay.height) * 0.035
              readonly property int count: root.waveBars
              readonly property real barWidth: Math.max(1, Math.round(unit * 0.16 * 48 / count))
              readonly property color ink: root.waveColor === "accent" ? Commons.Color.accent : Commons.Color.foreground
              visible: root.soundWaveOn && root.player !== null
              anchors.horizontalCenter: parent.horizontalCenter
              width: (count * 2 - 1) * barWidth
              height: Math.round(unit * 2 * root.waveHeight)

              // Wave: mirrored pills fading towards the edges; with the
              // ramp each takes the colour of its height.
              Row {
                visible: root.waveStyle === "wave"
                anchors.fill: parent
                spacing: wave.barWidth

                Repeater {
                  model: root.waveStyle === "wave" ? wave.count : 0

                  Rectangle {
                    required property int index
                    readonly property real level: index < root.bars.length ? root.bars[index] : 0
                    readonly property real fromMiddle: Math.abs(index + 0.5 - wave.count / 2) / (wave.count / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: wave.barWidth
                    height: Math.max(wave.barWidth, level * wave.height)
                    radius: width / 2
                    color: root.waveColor === "ramp" ? root.rampColor(level) : wave.ink
                    opacity: 1 - 0.7 * fromMiddle
                  }
                }
              }

              // Bars, dots, fill and scope, painted on every frame. Peak
              // caps are kept here, per screen: where each one is, how fast
              // it falls, and until when it hangs before it starts to.
              Canvas {
                id: spectrum
                anchors.fill: parent
                visible: root.waveStyle !== "wave"
                property var peaks: []
                property var speed: []
                property var holdUntil: []
                property real last: 0

                onVisibleChanged: if (visible) requestPaint()
                Connections {
                  target: root
                  function onBarsChanged() { if (spectrum.visible && root.waveStyle !== "scope") spectrum.requestPaint() }
                  function onScopeChanged() { if (spectrum.visible && root.waveStyle === "scope") spectrum.requestPaint() }
                }

                // Rises with the bar, hangs 0.4 s, then falls faster and
                // faster, as Winamp's did.
                function fall(levels, n) {
                  var now = Date.now()
                  var dt = last > 0 ? Math.min(0.1, (now - last) / 1000) : 0
                  last = now
                  var p = peaks.length === n ? peaks : new Array(n).fill(0)
                  var v = speed.length === n ? speed : new Array(n).fill(0)
                  var hold = holdUntil.length === n ? holdUntil : new Array(n).fill(0)
                  var g = 3 * root.waveFalloff
                  for (var i = 0; i < n; i++) {
                    var level = levels[i] || 0
                    if (level >= p[i]) { p[i] = level; v[i] = 0; hold[i] = now + 400 }
                    else if (now > hold[i]) { v[i] += g * dt; p[i] = Math.max(level, p[i] - v[i] * dt) }
                  }
                  peaks = p
                  speed = v
                  holdUntil = hold
                  return p
                }

                // Bottom to top for the spectrum; for the scope, green in
                // the middle and red at both extremes.
                function ramp(ctx, scope) {
                  var grad = ctx.createLinearGradient(0, height, 0, 0)
                  if (scope) {
                    grad.addColorStop(0, root.rampHigh)
                    grad.addColorStop(0.25, root.rampMid)
                    grad.addColorStop(0.5, root.rampLow)
                    grad.addColorStop(0.75, root.rampMid)
                    grad.addColorStop(1, root.rampHigh)
                  } else {
                    grad.addColorStop(0, root.rampLow)
                    grad.addColorStop(0.55, root.rampMid)
                    grad.addColorStop(1, root.rampHigh)
                  }
                  return grad
                }

                // A smooth line through the tops of the bars.
                function curve(ctx, levels, n, pitch, top) {
                  var bw = wave.barWidth
                  ctx.moveTo(0, height - levels[0] * top)
                  for (var i = 0; i < n - 1; i++) {
                    var x = i * pitch + bw / 2
                    var y = height - levels[i] * top
                    var nx = (i + 1) * pitch + bw / 2
                    var ny = height - levels[i + 1] * top
                    ctx.quadraticCurveTo(x, y, (x + nx) / 2, (y + ny) / 2)
                  }
                  ctx.lineTo(width, height - levels[n - 1] * top)
                }

                onPaint: {
                  var ctx = getContext("2d")
                  ctx.reset()
                  ctx.clearRect(0, 0, width, height)
                  var style = root.waveStyle
                  var ramped = root.waveColor === "ramp"
                  var paint = ramped ? ramp(ctx, style === "scope") : String(wave.ink)
                  // Winamp's caps were a light grey over the coloured bars.
                  var capPaint = ramped ? String(Commons.Color.foreground) : paint
                  var bw = wave.barWidth
                  var pitch = bw * 2
                  ctx.fillStyle = paint
                  ctx.strokeStyle = paint
                  ctx.lineJoin = "round"
                  ctx.lineCap = "round"

                  if (style === "scope") {
                    var s = root.scope
                    var line = Math.max(1.5, bw * 0.45)
                    var half = height / 2 - line
                    ctx.lineWidth = line
                    ctx.beginPath()
                    if (s.length < 2) {
                      ctx.moveTo(0, height / 2)
                      ctx.lineTo(width, height / 2)
                    } else {
                      for (var k = 0; k < s.length; k++) {
                        var sx = k / (s.length - 1) * width
                        var sy = height / 2 - s[k] * half
                        if (k === 0) ctx.moveTo(sx, sy)
                        else ctx.lineTo(sx, sy)
                      }
                    }
                    ctx.stroke()
                    return
                  }

                  var levels = root.bars
                  var n = Math.min(levels.length, wave.count)
                  if (n < 2) return
                  var peaksOn = root.wavePeaksOn
                  var tops = peaksOn ? fall(levels, n) : []
                  var cap = Math.max(1, Math.round(bw * 0.4))
                  // Room above the tallest bar for its cap, and for fill's lines.
                  var top = style === "fill" ? height - 2 : peaksOn && style === "bars" ? height - cap - 1 : height

                  if (style === "bars") {
                    for (var i = 0; i < n; i++) {
                      var bh = Math.round(levels[i] * top)
                      if (bh > 0) ctx.fillRect(i * pitch, height - bh, bw, bh)
                    }
                    if (peaksOn) {
                      ctx.fillStyle = capPaint
                      for (var j = 0; j < n; j++) {
                        var ph = Math.round(tops[j] * top)
                        if (ph > 0) ctx.fillRect(j * pitch, height - ph - cap - 1, bw, cap)
                      }
                    }
                  } else if (style === "dots") {
                    // Square cells with half a cell between, like an LED meter.
                    var gap = Math.max(1, Math.round(bw * 0.5))
                    var row = bw + gap
                    var rows = Math.max(3, Math.floor((height + gap) / row))
                    for (var c = 0; c < n; c++) {
                      var lit = Math.round(levels[c] * rows)
                      for (var r = 0; r < lit; r++) ctx.fillRect(c * pitch, height - r * row - bw, bw, bw)
                      if (!peaksOn) continue
                      var pr = Math.round(tops[c] * rows) - 1
                      if (pr >= lit) {
                        ctx.fillStyle = capPaint
                        ctx.fillRect(c * pitch, height - pr * row - bw, bw, bw)
                        ctx.fillStyle = paint
                      }
                    }
                  } else {
                    // Fill: the area under the curve, half bright, under a
                    // full-bright edge; the caps as a thin line above it.
                    ctx.beginPath()
                    curve(ctx, levels, n, pitch, top)
                    ctx.lineTo(width, height)
                    ctx.lineTo(0, height)
                    ctx.closePath()
                    ctx.globalAlpha = 0.5
                    ctx.fill()
                    ctx.globalAlpha = 1
                    ctx.lineWidth = Math.max(1.5, bw * 0.4)
                    ctx.beginPath()
                    curve(ctx, levels, n, pitch, top)
                    ctx.stroke()
                    if (peaksOn) {
                      ctx.strokeStyle = capPaint
                      ctx.lineWidth = Math.max(1, bw * 0.25)
                      ctx.beginPath()
                      curve(ctx, tops, n, pitch, top)
                      ctx.stroke()
                    }
                  }
                }
              }
            }
          }

          // Edge lighting: when a notification lands, the edges glow in the
          // app's colour, pulse once and fade, about four seconds, and the
          // screen stays as it was. A wide border blurred into a soft band,
          // half of it past the screen's edge, under a thin sharp line.
          Item {
            id: glow
            anchors.fill: parent
            opacity: 0
            visible: opacity > 0
            property color tint: root.glowColor
            Behavior on tint { ColorAnimation { duration: Style.duration(200) } }

            Rectangle {
              anchors.fill: parent
              color: "transparent"
              border.width: Math.round(stack.unit * 0.03)
              border.color: glow.tint
              layer.enabled: glow.visible
              layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1
                blurMax: 64
              }
            }
            Rectangle {
              anchors.fill: parent
              color: "transparent"
              border.width: Math.max(2, Math.round(stack.unit * 0.003))
              border.color: Qt.lighter(glow.tint, 1.3)
              opacity: 0.8
            }

            SequentialAnimation {
              id: pulse
              NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 350; easing.type: Easing.OutCubic }
              NumberAnimation { target: glow; property: "opacity"; to: 0.35; duration: 700; easing.type: Easing.InOutSine }
              NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 700; easing.type: Easing.InOutSine }
              PauseAnimation { duration: 700 }
              NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 1400; easing.type: Easing.InCubic }
            }
            Connections {
              target: root
              function onGlowed() { if (overlay.shown) pulse.restart() }
            }
          }
        }

        // Swallows clicks so nothing underneath is touched by accident; the
        // cursor hides while it is over the black. Double-click turns it off.
        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.BlankCursor
          onDoubleClicked: root.setActive(overlay.modelData.name, false)
        }
      }
    }
  }

  IpcHandler {
    target: "aod"

    function status(): string {
      var unread = ({})
      for (var name in root.monitors)
        if (root.monitors[name].active)
          unread[name] = root.unreadFor(name).map(function (row) { return notes.appId(row) })
      return JSON.stringify({ focused: root.focusedName(), monitors: root.monitors, ddcFailures: root.ddcFailures,
                              settings: root.settings, cava: root.cavaFound,
                              wave: { style: root.waveStyle, bars: root.waveBars, cava: cava.running, scope: scopeReader.running },
                              track: { position: root.trackPosition, length: root.trackLength, format: root.trackFormat },
                              night: { mode: root.nightMode, from: root.nightWindow.from, to: root.nightWindow.to,
                                       source: root.nightWindow.source, red: root.redNow },
                              notifications: { watching: notes.enabled, unread: unread, colors: notes.colors } })
    }
    // The settings the panel edits, by shell.json key: `set textOpacity 0.5`,
    // `set background wallpaper`; `unset` puts the default back.
    function set(key: string, value: string): string {
      var numbers = ["wallpaperOpacity", "textOpacity", "clockX", "clockY",
                     "driftX", "driftY", "dimPercent", "fallbackPercent",
                     "waveBars", "waveHeight", "waveFalloff", "waveSmoothing"]
      var flags = ["nowPlaying", "soundWave", "accent", "notificationIcons", "edgeLighting",
                   "trackTime", "trackInfo", "wavePeaks"]
      var choices = {
        background: ["black", "wallpaper"],
        clockFace: ["digital", "stacked", "analog"],
        nightMode: ["off", "night", "always"],
        waveStyle: ["wave", "bars", "dots", "fill", "scope"],
        waveColor: ["text", "accent", "ramp"]
      }
      var v
      if (choices[key]) {
        var options = choices[key]
        if (options.indexOf(value) < 0)
          return key + " is " + options.slice(0, -1).join(", ") + " or " + options[options.length - 1]
        v = value
      } else if (key === "nightFrom" || key === "nightTo") {
        if (root.clockMinutes(value) < 0) return key + " takes a time, HH:MM"
        v = value
      } else if (flags.indexOf(key) >= 0) {
        if (value !== "true" && value !== "false") return key + " is true or false"
        v = value === "true"
      } else if (numbers.indexOf(key) >= 0) {
        v = Number(value)
        if (!isFinite(v)) return key + " takes a number"
      } else {
        return "unknown key; one of: " + Object.keys(choices).concat(["nightFrom", "nightTo"], flags, numbers).join(", ")
      }
      var change = {}
      change[key] = v
      return root.setSettings(change) ? key + " = " + value : "can't write shell.json"
    }
    function unset(key: string): string {
      var change = {}
      change[key] = null
      return root.setSettings(change) ? key + " back to default" : "can't write shell.json"
    }
    // The focused monitor.
    function toggle(): string { return root.toggle("") ? "on" : "off" }
    function enable(): string { return root.setActive(root.focusedName(), true) ? "on" : "unavailable" }
    function disable(): string { root.setActive(root.focusedName(), false); return "off" }
    // A named monitor (connector, e.g. HDMI-A-1).
    function toggleMonitor(name: string): string { return root.toggle(name) ? "on" : "off" }
    function disableAll(): string { root.disableAll(); return "off" }
  }
}
