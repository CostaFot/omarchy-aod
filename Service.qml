import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Always-on display for a second monitor. On demand it covers one screen with
// a black layer showing a dim clock and date, and turns that monitor's
// backlight down over DDC/CI. Off removes the layer and puts the brightness
// back. Whatever plays underneath keeps playing; only the picture goes.
Item {
  id: root

  property var shell: null

  // --- Configuration ---------------------------------------------------
  // Hyprland connector of the monitor to cover.
  property string monitorName: "HDMI-A-1"
  // Backlight while on, in percent (Omarchy's DDC helper clamps to 1..100).
  property int dimPercent: 1
  // Restored when the brightness from before is unknown (state file lost).
  property int fallbackPercent: 50
  // Clock and date opacity over the black.
  property real textOpacity: 0.35
  // How far the clock wanders each minute, as a fraction of the screen.
  property real driftX: 0.1
  property real driftY: 0.18

  // --- State ------------------------------------------------------------
  property bool active: false
  // Brightness (percent) to restore on off; -1 = unknown.
  property int savedBrightness: -1
  // Last state the backlight was asked to follow, so a failed DDC call is
  // not retried in a loop. Reset by every toggle.
  property var ddcTarget: null
  property bool loaded: false

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/costafot-aod.json"

  readonly property var targetScreen: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++)
      if (screens[i].name === root.monitorName) return screens[i]
    return null
  }
  readonly property bool available: targetScreen !== null

  function setActive(value) {
    if (value && !available) return false
    if (active === value) return active
    active = value
    persist()
    reconcileBacklight()
    return active
  }

  function toggle() { return setActive(!active) }

  function persist() {
    if (!loaded) return
    stateFile.setText(JSON.stringify({ active: root.active, savedBrightness: root.savedBrightness }) + "\n")
  }

  // --- Backlight ---------------------------------------------------------
  function reconcileBacklight() {
    if (!loaded || ddc.running || ddcTarget === active) return
    ddcTarget = active
    if (active) {
      ddc.mode = "dim"
      ddc.command = ["bash", "-c",
        'b=$(omarchy-brightness-display-ddc "$1") || exit 1; echo "$b"; omarchy-brightness-display-ddc "$1" "$2%" >/dev/null',
        "aod", monitorName, String(dimPercent)]
    } else {
      var target = savedBrightness > dimPercent ? savedBrightness : fallbackPercent
      ddc.mode = "restore"
      ddc.command = ["omarchy-brightness-display-ddc", monitorName, target + "%"]
    }
    ddc.running = true
  }

  Process {
    id: ddc
    property string mode: ""
    stdout: StdioCollector { id: ddcOut }
    onExited: function (code) {
      if (mode === "dim" && code === 0) {
        var before = parseInt(ddcOut.text.trim().split("\n")[0])
        // Already dim (a state file lost mid-session): keep the old value.
        if (before > root.dimPercent) root.savedBrightness = before
      } else if (mode === "restore" && code === 0) {
        root.savedBrightness = -1
      }
      mode = ""
      root.persist()
      Qt.callLater(root.reconcileBacklight)
    }
  }

  // State survives a shell restart and a reboot: the monitor keeps its own
  // brightness, so after either the backlight is still down and the overlay
  // has to come back with the value to restore.
  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      // Only the first load: our own writes must not reset ddcTarget.
      if (root.loaded) return
      try {
        var s = JSON.parse(text())
        root.savedBrightness = typeof s.savedBrightness === "number" ? s.savedBrightness : -1
        root.active = s.active === true
      } catch (e) {}
      root.ddcTarget = root.active
      root.loaded = true
    }
    onLoadFailed: {
      if (root.loaded) return
      root.ddcTarget = false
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
  onActiveChanged: if (active) tick(); else minuteTick.stop()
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

  PanelWindow {
    id: overlay

    screen: root.targetScreen
    visible: root.targetScreen !== null && (root.active || veil.opacity > 0)
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "costafot-aod"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
      id: veil
      anchors.fill: parent
      color: "black"
      opacity: root.active ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: root.active ? Style.duration(180) : Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }

      Column {
        id: face
        spacing: Math.round(overlay.width * 0.01)
        opacity: root.textOpacity
        x: (overlay.width - width) / 2 + root.offsetX * overlay.width
        y: (overlay.height - height) / 2 + root.offsetY * overlay.height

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
        onDoubleClicked: root.setActive(false)
      }
    }
  }

  // Monitor unplugged or switched to another input: drop the mode, and put
  // the brightness back once it returns (DDC can't reach it while it's gone).
  onAvailableChanged: {
    if (!loaded) return
    if (!available && active) setActive(false)
    else if (available && !active && savedBrightness > dimPercent) restoreRetry.restart()
  }
  Timer {
    id: restoreRetry
    interval: 3000
    onTriggered: {
      if (root.active || root.savedBrightness <= root.dimPercent) return
      root.ddcTarget = null
      root.reconcileBacklight()
    }
  }

  IpcHandler {
    target: "aod"

    function status(): string {
      return JSON.stringify({
        active: root.active,
        monitor: root.monitorName,
        available: root.available,
        savedBrightness: root.savedBrightness
      })
    }
    function enable(): string { return root.setActive(true) ? "on" : "unavailable" }
    function disable(): string { root.setActive(false); return "off" }
    function toggle(): string { return root.toggle() ? "on" : "off" }
  }
}
