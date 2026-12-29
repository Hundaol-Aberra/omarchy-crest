import QtQuick

Item {
  required property var ui
  required property bool expanded
  required property int percent
  property real fillProgress: 1
  property color fillColor: ui.accent
  property bool muted: false
  width: expanded ? 146 : 0
  height: ui.restH
  visible: width > 0
  clip: true
  opacity: Math.min(1, width / 100)
  Behavior on width {
    NumberAnimation { duration: 175; easing.type: Easing.InOutCubic }
  }
  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: 94; height: 6; radius: 3
    color: ui.faint
    Rectangle {
      height: parent.height
      radius: parent.radius
      width: parent.width * fillProgress * (muted ? 0 : Math.min(1, percent / 100))
      color: fillColor
      Behavior on width { enabled: fillProgress === 1; NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }
    }
  }
  Text {
    x: 99; width: 44
    anchors.verticalCenter: parent.verticalCenter
    horizontalAlignment: Text.AlignHCenter
    text: muted && percent > 0 ? "Muted" : percent + "%"
    font.family: ui.fontFamily
    font.pixelSize: 12
    font.weight: Font.DemiBold
    color: ui.fg
  }
}
