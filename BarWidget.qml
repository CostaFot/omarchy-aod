import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "costafot.aod"

  readonly property var svc: bar && bar.shell ? bar.shell.serviceFor("costafot.aod") : null
  readonly property bool aodActive: svc ? svc.active : false
  readonly property bool available: svc ? svc.available : false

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
    opacity: root.available || root.aodActive ? 1 : 0.45
    tooltipText: root.aodActive
      ? strings.t("tooltip.on")
      : root.available
        ? strings.t("tooltip.off").arg(root.svc.monitorName)
        : strings.t("tooltip.unavailable").arg(root.svc ? root.svc.monitorName : "")
    onPressed: function () {
      if (root.svc) root.svc.toggle()
    }
  }
}
