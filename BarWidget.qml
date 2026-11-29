import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.Commons as Commons
import qs.Ui

// A screen with clock hands in the bar. Left click: black out the monitor this
// bar is on. Right click: settings.
BarWidget {
  id: root
  moduleName: "costafot.aod"

  readonly property var svc: bar && bar.shell ? bar.shell.serviceFor("costafot.aod") : null
  readonly property var win: root.QsWindow.window
  readonly property string screenName: win && win.screen ? win.screen.name : ""
  readonly property bool aodActive: svc && screenName !== "" ? svc.isActive(screenName) : false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Panel shape contract for shell.summon/hide/toggle routing ---------
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false
  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function togglePanel() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.anchorItem = button
    target.hostWidget = root
  }
  onBarChanged: injectPanel()

  Loader {
    id: panelLoader
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  visible: svc !== null
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Not the monitor glyph: Omarchy's own display widget uses it, right next to
  // this one. An outlined screen and two hands at three o'clock, one even-odd
  // path on a 24-unit grid; the bar scales it to its icon size. No solid state
  // for "on": the overlay covers this bar while its monitor is on.
  readonly property string iconPath:
    "M4.75 4H19.25A2.75 2.75 0 0 1 22 6.75V15.25A2.75 2.75 0 0 1 19.25 18H4.75A2.75 2.75 0 0 1 2 15.25V6.75A2.75 2.75 0 0 1 4.75 4Z"
    + "M4.75 6.2H19.25A0.55 0.55 0 0 1 19.8 6.75V15.25A0.55 0.55 0 0 1 19.25 15.8H4.75A0.55 0.55 0 0 1 4.2 15.25V6.75A0.55 0.55 0 0 1 4.75 6.2Z"
    + "M10.4 8.6A1.1 1.1 0 0 1 12.6 8.6V10.5H14.6A1.1 1.1 0 0 1 14.6 12.7H11.5A1.1 1.1 0 0 1 10.4 11.6Z"

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.aodActive || root.opened
    iconComponent: Component {
      Shape {
        width: 24
        height: 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          fillRule: ShapePath.OddEvenFill
          fillColor: button.active && button.useActiveColor ? button.activeColor : button.foreground
          strokeColor: "transparent"
          strokeWidth: 0
          PathSvg {
            path: root.iconPath
          }
        }
      }
    }
    tooltipText: root.opened ? "" : root.aodActive ? strings.t("tooltip.on") : strings.t("tooltip.off")
    onPressed: function (b) {
      if (b === Qt.RightButton) { root.togglePanel(); return }
      if (b !== Qt.LeftButton) return
      var w = root.QsWindow.window
      var name = w && w.screen ? w.screen.name : ""
      if (root.svc && name !== "") root.svc.toggle(name)
    }
  }
}
