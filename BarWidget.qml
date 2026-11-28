import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Left click: black out the monitor this bar is on. Right click: settings.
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

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰍹"
    active: root.aodActive || root.opened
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
