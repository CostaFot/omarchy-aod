import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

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
  readonly property string wallpaperLink: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/current/background"

  // --- State ------------------------------------------------------------
  // Per monitor, keyed by connector name: { active, dimmed, saved }.
  //   active  the overlay is up
  //   dimmed  the backlight was last asked to go down; DDC follows `active`
  //           whenever the two differ, and a failed call is not retried
  //   saved   brightness percent to restore, -1 = unknown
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
    return e ? e : { active: false, dimmed: false, saved: -1 }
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
    update(name, { active: value })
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
  function reconcileBacklight() {
    if (!loaded || ddc.running) return
    for (var name in monitors) {
      var e = monitors[name]
      if (e.dimmed === e.active || !present(name)) continue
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
  }

  Process {
    id: ddc
    property string mode: ""
    property string monitor: ""
    stdout: StdioCollector { id: ddcOut }
    onExited: function (code) {
      if (mode === "dim" && code === 0) {
        var before = parseInt(ddcOut.text.trim().split("\n")[0])
        // Already dim (a state file lost mid-session): keep the old value.
        if (before > root.dimPercent) root.update(monitor, { saved: before })
      } else if (mode === "restore" && code === 0) {
        root.update(monitor, { saved: -1 })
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
              saved: typeof e.saved === "number" ? e.saved : -1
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
          opacity: status === Image.Ready ? root.wallpaperOpacity : 0
          Behavior on opacity {
            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
          }
        }

        Column {
          spacing: Math.round(overlay.width * 0.01)
          opacity: root.textOpacity
          x: Math.max(0, Math.min(overlay.width - width, (root.clockX + root.offsetX) * overlay.width - width / 2))
          y: Math.max(0, Math.min(overlay.height - height, (root.clockY + root.offsetY) * overlay.height - height / 2))

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            color: Color.foreground
            font.family: Style.fontFamily
            font.weight: Font.Light
            font.pixelSize: Math.round(Math.min(overlay.width, overlay.height) * 0.2)
            text: root.now.toLocaleTimeString(Qt.locale(I18n.formatLocale), "HH:mm")
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            color: Color.foreground
            font.family: Style.fontFamily
            font.pixelSize: Math.round(Math.min(overlay.width, overlay.height) * 0.035)
            text: root.now.toLocaleDateString(Qt.locale(I18n.formatLocale), "dddd d MMMM")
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
      return JSON.stringify({ focused: root.focusedName(), monitors: root.monitors, settings: root.settings })
    }
    // The settings the panel edits, by shell.json key: `set textOpacity 0.5`,
    // `set background wallpaper`; `unset` puts the default back.
    function set(key: string, value: string): string {
      var keys = ["background", "wallpaperOpacity", "textOpacity", "clockX", "clockY",
                  "driftX", "driftY", "dimPercent", "fallbackPercent"]
      if (keys.indexOf(key) < 0) return "unknown key; one of: " + keys.join(", ")
      var v = key === "background" ? value : Number(value)
      if (key === "background" && v !== "black" && v !== "wallpaper") return "background is black or wallpaper"
      if (key !== "background" && !isFinite(v)) return key + " takes a number"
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
