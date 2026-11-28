import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Acts on the monitor this bar is on.
BarWidget {
  id: root
  moduleName: "costafot.aod"

  readonly property var svc: bar && bar.shell ? bar.shell.serviceFor("costafot.aod") : null
  readonly property var win: root.QsWindow.window
  readonly property string screenName: win && win.screen ? win.screen.name : ""
  readonly property bool aodActive: svc && screenName !== "" ? svc.isActive(screenName) : false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  visible: svc !== null
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰍹"
    active: root.aodActive
    tooltipText: root.aodActive ? strings.t("tooltip.on") : strings.t("tooltip.off")
    onPressed: function () {
      var w = root.QsWindow.window
      var name = w && w.screen ? w.screen.name : ""
      if (root.svc && name !== "") root.svc.toggle(name)
    }
  }
}
