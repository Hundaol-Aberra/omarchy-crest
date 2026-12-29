import QtQuick
import qs.Ui as Ui

Rectangle {
  id: button
  required property var ui
  required property bool busy
  signal requested()
  implicitWidth: 32
  implicitHeight: 32
  radius: 16
  color: hit.containsMouse ? ui.cardHover : ui.card
  opacity: enabled || busy ? 1 : 0.4
  Accessible.role: Accessible.Button
  Accessible.name: busy ? "Scanning for Wi-Fi networks" : "Refresh Wi-Fi networks"
  Accessible.onPressAction: if (enabled && !busy) requested()
  Text {
    anchors.centerIn: parent
    text: String.fromCodePoint(0xF0450)
    font.family: button.ui.iconFont
    font.pixelSize: 18
    color: button.busy || hit.containsMouse ? button.ui.accent : button.ui.fg
    RotationAnimator on rotation {
      running: button.busy
      from: 0; to: 360; duration: 850; loops: Animation.Infinite
    }
  }
  MouseArea {
    id: hit
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: button.busy ? Qt.BusyCursor : Qt.PointingHandCursor
    onClicked: if (!button.busy) button.requested()
  }
  Ui.PanelToolTip {
    visible: hit.containsMouse
    text: button.Accessible.name
    fontFamily: button.ui.fontFamily
  }
}
