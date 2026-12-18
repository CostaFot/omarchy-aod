import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings popup, opened by right-clicking the bar icon. Every control writes
// straight to the plugin's shell.json entry through the service, and the
// overlay follows at once, so changes show live on a monitor that is on.
Panel {
  id: root
  moduleName: "costafot.aod"
  ipcTarget: "costafot.aod"

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property var svc: hostWidget ? hostWidget.svc : null

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function num(key, fallback) { return svc ? svc.setting(key, fallback, "number") : fallback }
  // Slider positions come in unsnapped (0.3976...); keep shell.json readable.
  function tidy(value) { return typeof value === "number" ? Math.round(value * 100) / 100 : value }
  function write(key, value) {
    if (!svc) return
    var change = {}
    change[key] = tidy(value)
    svc.setSettings(change)
  }
  function preview(key, value) { if (svc) svc.previewSetting(key, tidy(value)) }

  readonly property bool wallpaper: svc ? svc.wallpaperOn : false
  readonly property string nightMode: svc ? svc.nightMode : "off"
  readonly property bool drifting: svc ? (svc.driftX > 0 || svc.driftY > 0) : false
  readonly property bool nowPlaying: svc ? svc.nowPlayingOn : false
  readonly property bool soundWave: svc ? svc.soundWaveOn : false
  readonly property string waveStyle: svc ? svc.waveStyle : "bars"
  readonly property bool hasPeaks: waveStyle === "bars" || waveStyle === "dots" || waveStyle === "fill"
  // Now playing's and the wave's options, unfolded; folded at shell start.
  property bool nowPlayingOpen: false
  property bool waveOpen: false

  component Label: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Value: Text {
    textFormat: Text.PlainText
    color: Qt.darker(root.fg, 1.4)
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    horizontalAlignment: Text.AlignRight
  }

  // A label with its value on one line and a slider under it.
  component SliderRow: Column {
    id: row
    property string label: ""
    property string valueText: ""
    property string key: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 1
    property real step: 0.05
    property bool integer: false
    width: parent ? parent.width : 0
    spacing: Style.space(4)

    Item {
      width: parent.width
      height: rowLabel.implicitHeight
      Label { id: rowLabel; text: row.label; width: parent.width - rowValue.width - Style.space(8) }
      Value { id: rowValue; anchors.right: parent.right; text: row.valueText }
    }

    PanelSlider {
      width: parent.width
      bar: root.bar
      value: row.value
      minimum: row.minimum
      maximum: row.maximum
      step: row.step
      integer: row.integer
      onMoved: function (v) { root.preview(row.key, v) }
      onReleased: function (v) { root.write(row.key, v) }
    }
  }

  // A label with a switch on the right; flipping it writes `key` away from
  // its default (off unless `defaultOn`), or removes it to go back. With
  // `expandable`, a chevron by the switch, and a click on the label or the
  // chevron unfolds the options under it (only while the switch is on).
  component ToggleRow: Item {
    id: toggleRow
    property string label: ""
    property string key: ""
    property bool checked: false
    property bool defaultOn: false
    property bool expandable: false
    property bool expanded: false
    readonly property bool canExpand: expandable && checked
    signal expandClicked()
    width: parent ? parent.width : 0
    height: Math.max(toggleLabel.implicitHeight, toggleSwitch.implicitHeight)
    Label {
      id: toggleLabel
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - toggleSwitch.width - (toggleRow.canExpand ? chevron.width + Style.space(8) : 0) - Style.space(8)
      text: toggleRow.label
    }
    Text {
      id: chevron
      visible: toggleRow.canExpand
      anchors.right: toggleSwitch.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      color: Qt.darker(root.fg, 1.4)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      text: ""
      rotation: toggleRow.expanded ? 90 : 0
      Behavior on rotation { NumberAnimation { duration: Style.duration(120) } }
    }
    MouseArea {
      visible: toggleRow.canExpand
      anchors.left: parent.left
      anchors.right: toggleSwitch.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      cursorShape: Qt.PointingHandCursor
      onClicked: toggleRow.expandClicked()
    }
    ToggleSwitch {
      id: toggleSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: toggleRow.checked
      foreground: root.fg
      onToggled: root.write(toggleRow.key, toggleRow.checked === toggleRow.defaultOn ? !toggleRow.checked : null)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    // Wide enough for the five wave styles on one row.
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(content.implicitHeight, Style.space(1200))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      clip: true
      onCloseRequested: root.close()
      onTabRequested: function (direction) { root.switchPanel(direction) }

      // Scrolls only on a screen too short for the whole list; otherwise
      // still, so a slider drag is never taken for a flick.
      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
          id: content
          width: parent.width
          spacing: Style.space(14)

          PanelSectionHeader {
            text: strings.t("panel.title")
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: Style.space(6)
            Label { text: strings.t("panel.background"); width: parent.width }
            ButtonGroup {
              value: root.wallpaper ? "wallpaper" : "black"
              options: [
                { value: "black", label: strings.t("panel.black") },
                { value: "wallpaper", label: strings.t("panel.wallpaper") }
              ]
              foreground: root.fg
              fontFamily: root.fontFamily
              onChanged: function (v) { root.write("background", v === "black" ? null : v) }
            }
          }

          // Always there, greyed out on black, so the panel keeps its height.
          SliderRow {
            enabled: root.wallpaper
            opacity: root.wallpaper ? 1 : 0.4
            label: strings.t("panel.wallpaperOpacity")
            key: "wallpaperOpacity"
            value: root.num("wallpaperOpacity", 0.4)
            minimum: 0.1
            valueText: Commons.I18n.formatNumber(Math.round(value * 100)) + "%"
          }

          Column {
            width: parent.width
            spacing: Style.space(6)
            Label { text: strings.t("panel.clockFace"); width: parent.width }
            ButtonGroup {
              value: root.svc ? root.svc.clockFace : "digital"
              options: [
                { value: "digital", label: strings.t("panel.digital") },
                { value: "stacked", label: strings.t("panel.stacked") },
                { value: "analog", label: strings.t("panel.analog") }
              ]
              foreground: root.fg
              fontFamily: root.fontFamily
              onChanged: function (v) { root.write("clockFace", v === "digital" ? null : v) }
            }
          }

          ToggleRow {
            label: strings.t("panel.accent")
            key: "accent"
            checked: root.svc ? root.svc.accentOn : false
          }

          SliderRow {
            label: strings.t("panel.textOpacity")
            key: "textOpacity"
            value: root.num("textOpacity", 0.35)
            minimum: 0.1
            valueText: Commons.I18n.formatNumber(Math.round(value * 100)) + "%"
          }

          // Red like iPhone StandBy's night mode; "At night" shows tonight's hours.
          Column {
            width: parent.width
            spacing: Style.space(6)
            Item {
              width: parent.width
              height: redLabel.implicitHeight
              Label { id: redLabel; text: strings.t("panel.red"); width: parent.width - redHours.width - Style.space(8) }
              Value {
                id: redHours
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.nightMode === "night"
                text: root.svc ? root.svc.nightWindow.from + "–" + root.svc.nightWindow.to : ""
              }
            }
            ButtonGroup {
              value: root.nightMode
              options: [
                { value: "off", label: strings.t("panel.redOff") },
                { value: "night", label: strings.t("panel.redNight") },
                { value: "always", label: strings.t("panel.redAlways") }
              ]
              foreground: root.fg
              fontFamily: root.fontFamily
              onChanged: function (v) { root.write("nightMode", v === "off" ? null : v) }
            }
          }

          SliderRow {
            label: strings.t("panel.clockY")
            key: "clockY"
            value: root.num("clockY", 0.5)
            minimum: 0.1
            maximum: 0.9
            valueText: Math.abs(value - 0.5) < 0.001 ? strings.t("panel.middle")
              : value < 0.5 ? strings.t("panel.higher") : strings.t("panel.lower")
          }

          Item {
            width: parent.width
            height: Math.max(driftLabel.implicitHeight, driftSwitch.implicitHeight)
            Label {
              id: driftLabel
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - driftSwitch.width - Style.space(8)
              text: strings.t("panel.drift")
            }
            ToggleSwitch {
              id: driftSwitch
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              checked: root.drifting
              foreground: root.fg
              onToggled: {
                if (!root.svc) return
                root.svc.setSettings(root.drifting
                  ? { driftX: null, driftY: null }
                  : { driftX: 0.1, driftY: 0.18 })
              }
            }
          }

          // Good as they come; the options stay folded until the row is clicked.
          ToggleRow {
            label: strings.t("panel.nowPlaying")
            key: "nowPlaying"
            checked: root.svc ? root.svc.nowPlayingOn : false
            expandable: true
            expanded: root.nowPlayingOpen
            onExpandClicked: root.nowPlayingOpen = !root.nowPlayingOpen
          }

          ToggleRow {
            visible: root.nowPlaying && root.nowPlayingOpen
            label: strings.t("panel.trackTime")
            key: "trackTime"
            defaultOn: true
            checked: root.svc ? root.svc.trackTimeOn : true
          }

          ToggleRow {
            visible: root.nowPlaying && root.nowPlayingOpen
            label: strings.t("panel.trackInfo")
            key: "trackInfo"
            checked: root.svc ? root.svc.trackInfoOn : false
          }

          ToggleRow {
            label: strings.t("panel.soundWave")
            key: "soundWave"
            checked: root.svc ? root.svc.soundWaveOn : false
            expandable: true
            expanded: root.waveOpen
            onExpandClicked: root.waveOpen = !root.waveOpen
          }

          Column {
            visible: root.soundWave && root.waveOpen
            width: parent.width
            spacing: Style.space(6)
            Label { text: strings.t("panel.waveStyle"); width: parent.width }
            ButtonGroup {
              value: root.waveStyle
              options: [
                { value: "bars", label: strings.t("panel.styleBars") },
                { value: "dots", label: strings.t("panel.styleDots") },
                { value: "fill", label: strings.t("panel.styleFill") },
                { value: "scope", label: strings.t("panel.styleScope") },
                { value: "wave", label: strings.t("panel.styleWave") }
              ]
              foreground: root.fg
              fontFamily: root.fontFamily
              onChanged: function (v) { root.write("waveStyle", v === "bars" ? null : v) }
            }
          }

          Column {
            visible: root.soundWave && root.waveOpen
            width: parent.width
            spacing: Style.space(6)
            Label { text: strings.t("panel.waveColor"); width: parent.width }
            ButtonGroup {
              value: root.svc ? root.svc.waveColor : "ramp"
              options: [
                { value: "ramp", label: strings.t("panel.colorRamp") },
                { value: "text", label: strings.t("panel.colorText") },
                { value: "accent", label: strings.t("panel.colorAccent") }
              ]
              foreground: root.fg
              fontFamily: root.fontFamily
              onChanged: function (v) { root.write("waveColor", v === "ramp" ? null : v) }
            }
          }

          // Caps, the bar count and smoothing don't apply to every look;
          // greyed out there rather than gone, so switching looks doesn't
          // make the list jump.
          ToggleRow {
            visible: root.soundWave && root.waveOpen
            enabled: root.hasPeaks
            opacity: enabled ? 1 : 0.4
            label: strings.t("panel.wavePeaks")
            key: "wavePeaks"
            defaultOn: true
            checked: root.svc ? root.svc.wavePeaksOn : true
          }

          SliderRow {
            visible: root.soundWave && root.waveOpen
            enabled: root.hasPeaks && root.svc && root.svc.wavePeaksOn
            opacity: enabled ? 1 : 0.4
            label: strings.t("panel.waveFalloff")
            key: "waveFalloff"
            value: root.num("waveFalloff", 1)
            minimum: 0.25
            maximum: 3
            step: 0.25
            valueText: Commons.I18n.formatNumber(Math.round(value * 100) / 100) + "×"
          }

          SliderRow {
            visible: root.soundWave && root.waveOpen
            enabled: root.waveStyle !== "scope"
            opacity: enabled ? 1 : 0.4
            label: strings.t("panel.waveBars")
            key: "waveBars"
            value: root.num("waveBars", 48)
            minimum: 16
            maximum: 96
            step: 8
            integer: true
            valueText: Commons.I18n.formatNumber(Math.round(value))
          }

          SliderRow {
            visible: root.soundWave && root.waveOpen
            label: strings.t("panel.waveHeight")
            key: "waveHeight"
            value: root.num("waveHeight", 1)
            minimum: 0.5
            maximum: 3
            step: 0.1
            valueText: Commons.I18n.formatNumber(Math.round(value * 100)) + "%"
          }

          // cava's noise_reduction; nothing to smooth without cava or in the scope.
          SliderRow {
            visible: root.soundWave && root.waveOpen
            enabled: root.waveStyle !== "scope" && root.svc && root.svc.cavaFound
            opacity: enabled ? 1 : 0.4
            label: strings.t("panel.waveSmoothing")
            key: "waveSmoothing"
            value: root.num("waveSmoothing", 77)
            minimum: 0
            maximum: 100
            step: 1
            integer: true
            valueText: Commons.I18n.formatNumber(Math.round(value)) + "%"
          }

          ToggleRow {
            label: strings.t("panel.notificationIcons")
            key: "notificationIcons"
            checked: root.svc ? root.svc.notificationIconsOn : false
          }

          ToggleRow {
            label: strings.t("panel.edgeLighting")
            key: "edgeLighting"
            checked: root.svc ? root.svc.edgeLightingOn : false
          }

          SliderRow {
            label: strings.t("panel.dimPercent")
            key: "dimPercent"
            value: root.num("dimPercent", 1)
            minimum: 1
            maximum: 100
            step: 1
            integer: true
            valueText: Commons.I18n.formatNumber(Math.round(value)) + "%"
          }
        }
      }
    }
  }
}
