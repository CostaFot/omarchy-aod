import QtQuick
import Quickshell
import Quickshell.Io

// The shell's notifications, as its daemon (omarchy.notifications) keeps them
// in ~/.local/state/omarchy/notifications/: live.json holds the cards on
// screen, history.json the closed ones with when and why they closed. The
// daemon rewrites a file whole within a quarter second of a change. The shell
// hands plugins nothing about notifications but Do Not Disturb, so this reads
// the files, and of each notification only who sent it and when, never what
// it says.
Item {
  id: feed

  // Watch the files only while something shows what's in them.
  property bool enabled: false

  readonly property string dir: Quickshell.env("HOME") + "/.local/state/omarchy/notifications"
  property var live: []
  property var history: []
  // Keys on screen at the last read, so a card arrives once. Null until the
  // first read, which only takes note of what is there already.
  property var seen: null

  // A card that wasn't on screen at the last read. Silenced ones (Do Not
  // Disturb) go straight to history and never come through here.
  signal arrived(var row)

  onEnabledChanged: if (!enabled) { seen = null; live = []; history = [] }

  function parse(text) {
    try {
      var rows = JSON.parse(text)
      if (!Array.isArray(rows)) return []
      return rows.filter(function (r) { return r && typeof r.key === "string" && typeof r.ts === "number" })
    } catch (e) {
      return []
    }
  }

  function readLive(text) {
    var rows = parse(text)
    var keys = ({})
    var now = Date.now() / 1000
    var fresh = []
    for (var i = 0; i < rows.length; i++) {
      keys[rows[i].key] = true
      // A card put back after a shell restart is old news.
      if (seen !== null && !seen[rows[i].key] && now - rows[i].ts < 60) fresh.push(rows[i])
    }
    seen = keys
    live = rows
    for (var f = 0; f < fresh.length; f++) arrived(fresh[f])
  }

  FileView {
    path: feed.enabled ? feed.dir + "/live.json" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: feed.readLive(text())
    onLoadFailed: feed.readLive("")
  }
  FileView {
    path: feed.enabled ? feed.dir + "/history.json" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: feed.history = feed.parse(text())
    onLoadFailed: feed.history = []
  }

  // One per app: the daemon's own grouping key (app:claude, web:host).
  function appId(row) {
    return String(row.groupKey || "") || "app:" + String(row.app || row.source || "").toLowerCase()
  }

  // Senders with a notification since `since` (epoch seconds) that nobody
  // dealt with: still on screen, timed out, or silenced. Dismissed, clicked
  // and withdrawn by the sender count as read. One per app, newest first.
  function unreadSince(since, max) {
    var handled = ["dismissed", "activated", "closed"]
    var rows = live.concat(history).filter(function (r) {
      return r.ts >= since && handled.indexOf(String(r.closed_reason || "")) < 0
    })
    rows.sort(function (a, b) { return b.ts - a.ts })
    var out = []
    var ids = ({})
    for (var i = 0; i < rows.length && out.length < max; i++) {
      var id = appId(rows[i])
      if (ids[id]) continue
      ids[id] = true
      out.push(rows[i])
    }
    return out
  }

  // "Google Chrome" -> google-chrome, how an icon file would spell it.
  function slug(text) {
    return String(text || "").toLowerCase().replace(/[^a-z0-9._-]+/g, "-").replace(/^[-.]+|[-.]+$/g, "")
  }

  // A desktop entry for a sender's name: by id or window class (Quickshell's
  // heuristic), else by the entry's Name. Senders mostly give the name people
  // see ("Brave", "Claude"), which the heuristic doesn't try.
  function entryFor(name) {
    var entry = DesktopEntries.heuristicLookup(name)
    if (entry) return entry
    var want = name.toLowerCase()
    var apps = DesktopEntries.applications.values
    for (var i = 0; i < apps.length; i++)
      if (String(apps[i].name || "").toLowerCase() === want) return apps[i]
    return null
  }

  // The sender's icon: the icon theme by the names the sender gave, then a
  // desktop entry's icon, like the daemon's own cards plus a match on the
  // entry's name. "" when there is none (the overlay draws the sender's glyph
  // or first letter).
  function iconUrl(row) {
    var appIcon = String(row.appIcon || "")
    if (appIcon.indexOf("file://") === 0) return appIcon
    if (appIcon.charAt(0) === "/") return "file://" + appIcon
    var names = [appIcon, String(row.source || ""), String(row.app || "")]
    for (var i = 0; i < names.length; i++) {
      var tries = [names[i], slug(names[i])]
      for (var j = 0; j < tries.length; j++) {
        if (!/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,255}$/.test(tries[j])) continue
        var themed = Quickshell.iconPath(tries[j], true)
        if (themed) return themed
      }
    }
    for (var k = 0; k < names.length; k++) {
      if (!names[k]) continue
      var entry = entryFor(names[k])
      var icon = entry ? String(entry.icon || "") : ""
      if (icon.charAt(0) === "/") return "file://" + icon
      var found = icon ? Quickshell.iconPath(icon, true) : ""
      if (found) return found
    }
    return ""
  }

  // --- The sender's colour, for edge lighting ----------------------------
  // The most vivid of a few colours from its icon, at full brightness; "" for
  // a grey icon or none. ColorQuantizer reads files only, not the icon
  // theme's image://icon/ URLs, so a themed icon is first found on disk.
  property var colors: ({})      // appId -> "#rrggbb" or ""
  property var queue: []         // [{ id, url }]
  property string pending: ""    // the appId being worked out

  function colorFor(row) {
    var id = appId(row)
    return id in colors ? colors[id] : undefined
  }

  function lookUpColor(row) {
    var id = appId(row)
    if (id in colors || id === pending) return
    for (var i = 0; i < queue.length; i++) if (queue[i].id === id) return
    queue = queue.concat([{ id: id, url: iconUrl(row) }])
    nextColor()
  }

  function nextColor() {
    if (pending !== "" || queue.length === 0) return
    var job = queue[0]
    queue = queue.slice(1)
    pending = job.id
    colorTimeout.restart()
    if (job.url.indexOf("file://") === 0) quantize(job.url)
    else if (job.url.indexOf("image://icon/") === 0) {
      iconFile.command = ["bash", "-c", iconFile.script, "aod", job.url.slice(13).split("?")[0]]
      iconFile.running = true
    } else finishColor("")
  }

  function quantize(url) {
    // The same file twice raises no change; its colours are there already.
    if (String(quantizer.source) === url) finishColor(vivid(quantizer.colors))
    else quantizer.source = url
  }

  function finishColor(color) {
    if (pending === "") return
    colorTimeout.stop()
    var next = Object.assign({}, colors)
    next[pending] = color
    pending = ""
    colors = next
    Qt.callLater(nextColor)
  }

  function vivid(list) {
    var best = null
    var score = 0
    for (var i = 0; i < list.length; i++) {
      var c = list[i]
      if (c.hsvSaturation < 0.3 || c.hsvValue < 0.3) continue
      if (c.hsvSaturation * c.hsvValue > score) { score = c.hsvSaturation * c.hsvValue; best = c }
    }
    return best ? String(Qt.hsva(best.hsvHue, Math.max(best.hsvSaturation, 0.5), 1, 1)) : ""
  }

  ColorQuantizer {
    id: quantizer
    depth: 3
    rescaleSize: 48
    // A file that won't load comes back with no colours.
    onColorsChanged: if (feed.pending !== "") feed.finishColor(feed.vivid(colors))
  }

  // The app's own icon first (hicolor), then any theme's.
  Process {
    id: iconFile
    readonly property string script: [
      'shopt -s nullglob; n=$1',
      'for f in {"$HOME"/.local/share,/usr/share,/var/lib/flatpak/exports/share,"$HOME"/.local/share/flatpak/exports/share}/icons/hicolor/{512x512,256x256,128x128,scalable,96x96,64x64,48x48}/apps/"$n".{png,svg} /usr/share/pixmaps/"$n".{png,svg} {"$HOME"/.local/share,/usr/share}/icons/*/{512x512,256x256,128x128,scalable,64x64,48x48}/apps/"$n".{png,svg}; do',
      '  [ -f "$f" ] && { printf "%s\\n" "$f"; exit 0; }',
      'done; exit 1'
    ].join("\n")
    stdout: StdioCollector { id: iconFileOut }
    onExited: function (code) {
      var path = iconFileOut.text.trim()
      if (code === 0 && path) feed.quantize("file://" + path)
      else feed.finishColor("")
    }
  }

  Timer {
    id: colorTimeout
    interval: 3000
    onTriggered: feed.finishColor("")
  }
}
