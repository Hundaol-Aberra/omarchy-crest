import QtQuick
import QtQuick.Layouts
import Quickshell.Networking
import qs.Ui as Ui
import qs.Commons as Commons
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Hyprland

Rectangle {
  id: bar
  required property var ui
  required property bool leftSide
  readonly property var shell: ui.shell
  readonly property string position: "top"
  readonly property int barSize: ui.restH
  readonly property bool vertical: false
  readonly property color foreground: ui.fg
  readonly property color barForeground: foreground
  readonly property color background: ui.surface
  readonly property color urgent: ui.warn
  readonly property string fontFamily: ui.fontFamily
  readonly property bool foregroundAnimationEnabled: true
  function batteryInk(percent) {
    if (percent < 0) return foreground
    return percent > 65 ? "#9bef24" : percent > 20 ? "#ffad20" : "#ff4141"
  }

  // Reserve space in the button, but center the visible battery independently.
  Component {
    id: batterySpace
    Rectangle { width: UPower.onBattery ? 8 : 15; height: 13; color: "transparent" }
  }
  Component {
    id: roundedBattery
    Item {
      readonly property color ink: bar.batteryInk(bar.ui.batteryPct)
      width: UPower.onBattery ? 8 : 15
      height: 13
      Rectangle { x: 2; width: 4; height: 2; radius: 1; color: parent.ink }
      Rectangle {
        id: casing
        y: 1.5; width: 8; height: 11.5; radius: 2.3
        color: "transparent"
        border.width: 1
        border.color: parent.ink
        Item {
          anchors.bottom: parent.bottom
          width: parent.width
          height: parent.height * Math.max(0, bar.ui.batteryPct) / 100
          clip: true
          Rectangle {
            anchors.bottom: parent.bottom
            width: casing.width; height: casing.height
            radius: casing.radius; color: casing.border.color
          }
        }
      }
      Text {
        visible: !UPower.onBattery
        x: 8; anchors.verticalCenter: parent.verticalCenter
        text: "󱐋"; font.family: bar.ui.iconFont; font.pixelSize: 11
        color: parent.ink
      }
    }
  }

  // Keep the panel's native actions, focus handling and outside-click dismissal.
  // Track the wing independently from the centered calendar.
  readonly property bool detailsOpen: !!activePopout && widgets.model.indexOf(activePopout.moduleName) >= 0
  property real reveal: detailsOpen ? 1 : 0
  Behavior on reveal {
    NumberAnimation { duration: bar.detailsOpen ? 250 : 135; easing.type: Easing.OutCubic }
  }
  readonly property color detailSurface: ui.withAlpha(ui.surface, 0.97)
  function attachDetails(widget, centerNotch) {
    for (var panel of widget.data) {
      if (!panel || !("cardTarget" in panel) || panel.owner !== (centerNotch ? widget.barIdentity : widget)) continue
      var first = panel.contentItem[0]
      var card = first && first.parent && first.parent.parent
      if (!card || !("shown" in card)) {
        console.warn("Notch panel surface unavailable", widget.moduleName)
        return
      }
      panel.gap = Qt.binding(() => Math.round(ui.floatGap))
      panel.margin = 0
      panel.padding = 26
      panel.borderSpec = Commons.Border.none()
      if (centerNotch) {
        panel.centerOnBar = true
        panel.contentWidth = Qt.binding(() => panel.fittedContentWidth(ui.ccW))
        card.x = Qt.binding(() => Math.round((panel.screenW - card.width) / 2))
      } else {
        panel.contentWidth = Qt.binding(() => panel.fittedContentWidth(Math.max(410, bar.width)))
        card.x = Qt.binding(() => Math.round(panel.screenW - card.width - ui.floatGap))
      }
      card.color = Qt.binding(() => bar.detailSurface)
      card.radius = 0
      card.bottomLeftRadius = Qt.binding(() => ui.ccRadius)
      card.bottomRightRadius = Qt.binding(() => ui.ccRadius)
      card.transform = []
      card.clip = true
      card.height = Qt.binding(() => Math.round(panel.drawnHeight * (centerNotch ? centerNotch.calendarReveal : bar.reveal)))
      detailInset.createObject(card)
      first.parent.z = 1
      if (widget.moduleName === "omarchy.network") {
        function addRefresh(node) {
          if (!node) return
          if (node instanceof Ui.ToggleSwitch && node.parent instanceof RowLayout) {
            networkRefresh.createObject(node.parent, {networkPanel: widget})
            return true
          }
          for (var child of node.children) if (addRefresh(child)) return true
          return false
        }
        if (panel.content) {
          panel.loadedContentChanged.connect(function() {
            if (panel.loadedContent) addRefresh(panel.loadedContent)
          })
        }
        addRefresh(panel.loadedContent || first.parent)
      }
      // Some panels populate device rows asynchronously after the first open.
      if (panel.content) {
        panel.loadedContentChanged.connect(function() {
          if (panel.loadedContent) Qt.callLater(() => bar.styleControls(panel.loadedContent))
        })
        if (panel.loadedContent) Qt.callLater(() => bar.styleControls(panel.loadedContent))
      } else {
        Qt.callLater(() => bar.styleControls(first.parent))
      }
      return
    }
  }
  Component {
    id: detailInset
    Rectangle {
      z: 0
      anchors.fill: parent
      anchors.margins: 12
      radius: 18
      color: bar.ui.card
      border.width: 1
      border.color: bar.ui.hairline
    }
  }

  Component {
    id: networkRefresh
    WifiRefresh {
      required property var networkPanel
      ui: bar.ui
      Layout.alignment: Qt.AlignVCenter
      enabled: Networking.wifiEnabled && networkPanel.canToggleWifi && !networkPanel.switchingNetwork
      busy: networkPanel.scanning || scanFeedback.running
      Timer { id: scanFeedback; interval: 2000 }
      onRequested: { scanFeedback.restart(); networkPanel.refresh(true) }
    }
  }

  function styleControls(node) {
    if (!node) return
    if (node instanceof Repeater) {
      node.itemAdded.connect(function(index, item) { Qt.callLater(() => bar.styleControls(item)) })
      return
    }
    if (node instanceof Ui.ToggleSwitch) {
      node.rounded = true
    } else if (node instanceof Ui.PanelSlider) {
      node.trackHeight = 9
      node.trackColor = Qt.binding(() => bar.ui.faint)
      node.fillColor = Qt.binding(() => bar.ui.accent)
      node.knobColor = Qt.binding(() => bar.ui.fg)
    } else if (node instanceof Ui.CursorSurface) {
      node.radius = 12
      node.fill = Qt.binding(() => bar.ui.cardHover)
      node.currentFill = Qt.binding(() => bar.ui.withAlpha(bar.ui.accent, 0.17))
    }
    for (var child of node.children) styleControls(child)
  }
  property var activePopout: null
  property bool tipShown: false
  property int volumePercent: 0
  property bool muted: false
  function showVolume(value, maximum, silent) {
    if (!Number.isFinite(value) || maximum <= 0) return
    volumePercent = Math.max(0, Math.round(100 * value / maximum))
    muted = silent
    volumeHold.restart()
  }
  Timer { id: volumeHold; interval: 1200 }
  // Trigger on AC connection, including when the battery is already full.
  readonly property bool usingBattery: UPower.onBattery
  onUsingBatteryChanged: {
    if (usingBattery) {
      chargeHold.stop()
      chargeFill.stop()
    } else if (!leftSide && ui.batteryPct >= 0) {
      chargeFill.stop()
      chargeProgress = 0
      chargeHold.restart()
      chargeFill.start()
    }
  }
  property real chargeProgress: 0
  SequentialAnimation {
    id: chargeFill
    PauseAnimation { duration: 180 }
    NumberAnimation {
      target: bar; property: "chargeProgress"
      from: 0; to: 1; duration: 850; easing.type: Easing.InOutCubic
    }
  }
  Timer { id: chargeHold; interval: 1650 }

  property var clickTargets: []
  function registerClickTarget(t) { clickTargets = clickTargets.concat([t]) }
  function unregisterClickTarget(t) { clickTargets = clickTargets.filter(x => x !== t) }
  function requestPopout(owner) {
    if (activePopout && activePopout !== owner && activePopout.close) activePopout.close()
    activePopout = owner
  }
  function releasePopout(owner) { if (activePopout === owner) activePopout = null }
  function run(cmd) { Quickshell.execDetached(["bash", "-c", cmd]) }
  function moduleWidgets(name) {
    var out = []
    for (var i = 0; i < widgets.count; ++i) {
      var w = widgets.itemAt(i)
      if (w && w.item && w.modelData === name) out.push(w.item)
    }
    return out
  }
  // The agent panel creates its credential field only during sign-in.
  Component {
    id: credentialEye
    Ui.PanelActionButton {
      required property real submitSpace
      anchors.right: parent.right
      anchors.rightMargin: submitSpace
      anchors.verticalCenter: parent.verticalCenter
      iconText: parent.revealed ? "󰈉" : "󰈈"
      tooltipText: parent.revealed ? "Hide credential" : "Show credential"
      foreground: bar.foreground
      fontFamily: bar.fontFamily
      onVisibleChanged: if (!visible && parent) parent.revealed = false
      onClicked: {
        parent.revealed = !parent.revealed
        parent.forceActiveFocus()
      }
    }
  }
  // Use short local labels.
  function showTooltip(target, text) {}
  function hideTooltip(target) {}
  readonly property var labels: ["Battery", "Audio · Output / Input", "Wi-Fi · Share QR", "Hotspot", "Bluetooth", "AI agents", "Displays"]
  height: barSize
  width: content.width + 24 + Math.max(0,410 - content.width - 24) * reveal
  color: detailsOpen ? detailSurface : background
  topLeftRadius: ui.restRadius * (1 - ui.attachedK)
  topRightRadius: topLeftRadius
  bottomLeftRadius: leftSide ? topLeftRadius : ui.restRadius * (1 - reveal)
  bottomRightRadius: leftSide ? ui.restRadius : topRightRadius * (1 - reveal)

  Row {
    id: content
    anchors.centerIn: parent
    spacing: 4
    Loader {
      active: bar.leftSide
      visible: active
      anchors.verticalCenter: parent.verticalCenter
      width: 26
      height: 22
      sourceComponent: ui.barWidgetRegistry?.widgets["omarchy.menu"]?.component ?? null
      onLoaded: item.bar = bar
    }
    Repeater {
      model: !bar.leftSide ? [] : [1,2,3,4,5].concat(
        Hyprland.workspaces.values
          .filter(w => w.id > 5 && (w.active || w.toplevels.values.length > 0 || w.id === Hyprland.focusedWorkspace?.id))
          .map(w => w.id).sort((a,b) => a-b))
      delegate: Rectangle {
        required property int modelData
        readonly property bool current: Hyprland.focusedWorkspace?.id === modelData
        readonly property bool occupied: Hyprland.workspaces.values.some(w => w.id === modelData && w.toplevels.values.length)
        width: 22
        height: 22
        radius: 11
        color: current ? ui.accent : hit.containsMouse ? ui.hairline : "transparent"
        Text {
          anchors.centerIn: parent
          text: parent.modelData
          font.family: ui.fontFamily
          font.pixelSize: 12
          font.bold: parent.current || parent.occupied
          color: parent.current ? ui.themeBg : parent.occupied ? ui.fg : ui.dim
        }
        MouseArea {
          id: hit
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          hoverEnabled: true
          onClicked: ui.focusWorkspace(parent.modelData)
        }
      }
    }
    Repeater {
      id: widgets
      model: bar.leftSide ? [] : ["omarchy.power", "omarchy.audio", "omarchy.network", "io.github.shivamnarkar47.omarchy-hotspot", "omarchy.bluetooth", "omarchy.agents", "omarchy.monitor"]
      delegate: Row {
        required property string modelData
        required property int index
        id: slotRow
        HoverHandler {
          onHoveredChanged: {
            if (hovered) tip.text = bar.labels[slotRow.index]
            if (tip.text === bar.labels[slotRow.index]) bar.tipShown = hovered
          }
        }
        // Hardware keys update PipeWire directly, bypassing the notch OSD.
        Connections {
          target: slotRow.modelData === "omarchy.audio" ? control.item : null
          function refreshMeter() {
            if (target && target.hasOutput && !ui.barHidden)
              bar.showVolume(target.outputVolume * 100, 100, target.outputMuted)
          }
          function onOutputVolumeChanged() { refreshMeter() }
          function onOutputMutedChanged() { refreshMeter() }
        }
        Connections {
          target: slotRow.modelData === "omarchy.agents" ? control.item : null
          function onPasteFieldItemChanged() {
            var field = target.pasteFieldItem
            if (!field || !field.password) return
            for (var child of field.children)
              if ("submitSpace" in child) return
            var eye = credentialEye.createObject(field, {submitSpace: field.rightPadding})
            if (eye) field.rightPadding = Qt.binding(() => eye.submitSpace + eye.width + 2)
          }
        }
        readonly property alias item: control.item
        spacing: 4
        Component { id: emptyIcon; Item { width: 12; height: 12 } }
        Component {
          id: roundedIcon
          Canvas {
            width: 36; height: 36
            readonly property var device: control.item
            readonly property color ink: slotRow.modelData === "omarchy.bluetooth" && level > 0 ? "#48d878" : bar.foreground
            readonly property int level: !device ? -1
              : slotRow.index === 1 ? (!device.hasOutput || device.outputMuted ? -1 : Math.ceil(device.outputVolume * 3))
              : slotRow.index === 2 ? (device.kind === "wifi" ? Math.max(0, device.signalStrength) : -1)
              : !device.adapter?.enabled ? -1 : device.connectedDevices.length
            onInkChanged: requestPaint()
            onLevelChanged: requestPaint()
            onPaint: {
              var c = getContext("2d")
              c.reset()
              // Match the original glyph bounds without changing the button slots.
              var zoom = slotRow.index === 2 ? 1.18 : 1.12
              c.translate(18, 18)
              c.scale(2 * zoom, 2 * zoom)
              c.translate(-9, slotRow.index === 2 ? -10 : -9)
              c.strokeStyle = ink
              c.fillStyle = ink
              c.lineWidth = 1.9
              c.lineJoin = "round"
              c.lineCap = "round"
              if (slotRow.index === 2) {
                c.beginPath()
                c.save()
                c.translate(9, 0)
                c.scale(1 / 1.17, 1)
                c.translate(-9, 0)
                c.arc(9, 15, 1.5, 0, 2*Math.PI)
                c.fill()
                c.restore()
                for (var i = 0; i < 3; ++i) {
                  c.globalAlpha = level >= [15,40,60][i] ? 1 : 0.28
                  c.beginPath()
                  c.arc(9, 15, 4.4 + i*3.5, -2.27, -0.87)
                  c.stroke()
                }
              } else if (slotRow.index === 1) {
                c.beginPath()
                c.moveTo(2,7); c.lineTo(5,7); c.lineTo(9,3.5)
                c.lineTo(9,14.5); c.lineTo(5,11); c.lineTo(2,11)
                c.closePath(); c.fill(); c.stroke()
                c.beginPath()
                if (level <= 0) {
                  c.moveTo(12,7); c.lineTo(16,11)
                  c.moveTo(16,7); c.lineTo(12,11)
                } else {
                  c.arc(9,9,4,-0.66,0.66)
                  if (level > 1) {
                    c.stroke(); c.beginPath()
                    c.arc(9,9,7.3,-0.73,0.73)
                  }
                }
                c.stroke()
              } else {
                c.globalAlpha = level < 0 ? 0.45 : 1
                c.beginPath()
                c.moveTo(4.5,5); c.lineTo(13.5,12.5); c.lineTo(9,16.5)
                c.lineTo(9,1.5); c.lineTo(13.5,5.5); c.lineTo(4.5,13)
                c.stroke()
                if (level > 0) {
                  c.beginPath(); c.arc(3,9,1.2,0,2*Math.PI); c.fill()
                }
              }
            }
          }
        }
        Loader {
          id: control
          property var batteryButton: null
          Loader {
            active: !!control.batteryButton
            sourceComponent: roundedBattery
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: (control.batteryButton?.labelExtent ?? 0) / 2
            z: 1
          }
          // Keep the high-resolution canvas independent of native icon bounds.
          Loader {
            anchors.centerIn: parent
            z: 1
            active: [1, 2, 4].includes(slotRow.index)
            sourceComponent: roundedIcon
            transform: Scale {
              origin.x: 18
              origin.y: 18
              xScale: (slotRow.index === 2 ? 1.17 : 1) / 3
              yScale: 1 / 3
            }
          }
          Rectangle {
            anchors.centerIn: parent
            width: parent.width; height: bar.barSize - 6; radius: height / 2
            z: -1
            color: bar.ui.cardHover
            opacity: control.item && control.item.opened ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
          }
          readonly property var registry: ui.barWidgetRegistry
          sourceComponent: registry?.widgets[parent.modelData]?.component ?? null
          width: Math.max(26, item?.implicitWidth || 0)
          height: bar.barSize
          onLoaded: {
            item.bar = bar
            item.settings = {showPercentage: true}
            bar.attachDetails(item)
            if ([0, 1, 2, 4].includes(slotRow.index)) {
              for (var child of item.children)
                if ("iconComponent" in child && "labelText" in child) {
                  child.iconComponent = slotRow.index === 0 ? batterySpace : emptyIcon
                  if (slotRow.index === 0) control.batteryButton = child
                }
            }
          }
        }
        LevelMeter {
          ui: bar.ui
          readonly property bool batteryMeter: slotRow.modelData === "omarchy.power"
          expanded: batteryMeter ? chargeHold.running : slotRow.modelData === "omarchy.audio" && volumeHold.running
          percent: batteryMeter ? Math.max(0, bar.ui.batteryPct) : bar.volumePercent
          fillProgress: batteryMeter ? bar.chargeProgress : 1
          fillColor: batteryMeter ? bar.batteryInk(percent) : bar.ui.accent
          muted: !batteryMeter && bar.muted
        }
        Text {
          visible: parent.modelData === "omarchy.network"
          anchors.verticalCenter: parent.verticalCenter
          text: bar.speed
          font.family: ui.fontFamily
          font.pixelSize: 11
          color: ui.fg
          width: 118
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: 9
          horizontalAlignment: Text.AlignHCenter
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: control.item?.toggle()
          }
        }
      }
    }
  }
  Rectangle {
    visible: bar.tipShown && !bar.activePopout
    anchors.top: parent.bottom
    anchors.topMargin: 5
    anchors.horizontalCenter: parent.horizontalCenter
    width: tip.implicitWidth + 24
    height: 28
    radius: 12
    color: ui.themeBg
    Text { id: tip; anchors.centerIn: parent; color: ui.fg; font.family: ui.fontFamily; font.pixelSize: 12 }
  }
  property string speed: "Wi-Fi offline"
  property var previous: null
  function rate(n) {
    return n >= 1000000 ? (n/1000000).toFixed(1)+" MB/s" : Math.round(n/1000)+" KB/s"
  }
  Timer { interval: 1500; repeat: true; triggeredOnStart: true; running: !bar.leftSide; onTriggered: sample.running = true }
  Process {
    id: sample
    command: ["sh","-c","for d in /sys/class/net/*/wireless; do [ \"$d\" != /sys/class/net/ap0/wireless ] || continue; [ -d \"$d\" ] || continue; cd \"$d/..\" || exit; [ \"$(cat operstate)\" = up ] || continue; cat statistics/rx_bytes statistics/tx_bytes; break; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        var a = text.trim().split("\n").map(Number)
        var prev = bar.previous
        var now = Date.now()
        bar.previous = a.length === 2 ? [a[0],a[1],now] : null
        if (!bar.previous) bar.speed = "Wi-Fi offline"
        else if (prev && now > prev[2]) {
          var dt = (now-prev[2])/1000
          bar.speed = "↓"+bar.rate(Math.max(0,a[0]-prev[0])/dt)+" ↑"+bar.rate(Math.max(0,a[1]-prev[1])/dt)
        }
      }
    }
  }
}
