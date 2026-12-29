import "NotificationFilter.js" as NotificationFilter
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import Quickshell.Bluetooth
import QtQuick
import qs.Commons as Commons
// Omarchy's OSD icon/value logic, so every `omarchy-osd` caller renders the same.
import "file:///usr/share/omarchy/shell/plugins/osd/OsdModel.js" as OsdModel

// Dynamic-island top notch. One translucent, blurred shape hanging from the
// top edge, coloured from the current Omarchy theme:
//   rest  — small pill: workspaces · time · Bluetooth · Wi-Fi · battery (only while connected)
//   peek  — on hover it grows: app, time + date, now playing, battery
//   launch — SUPER+SPACE apps / SUPER+ALT+SPACE menu unfold out of it (Launcher.qml).
//   info   — SUPER+U Insights: look-only metrics under the header (Insights.qml).
//   open  — click: the control centre unfolds out of it (ControlCenter.qml).
//   osd   — volume / brightness / mic / … (`omarchy-osd`): pill widens to a meter.
//   notify — a new notification: banner under the header (Omarchy's service,
//           cloned as kashif.notifications, keeps running but draws no toasts).
//           Click the header row or anywhere outside to close.
// Content sits at its FINAL position inside a clip, and its visibility is
// derived from how open the shape actually is, so layers can never overlap.
// Blur comes from a Hyprland layer rule on the "kashif-notch" namespace.
// The launcher comes in a later step.
Item {
  id: root

  // Host-injected (declared so the shell can hand them over).
  property string omarchyPath: ""
  property var barConfig: ({})
  property var shell: null
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null

  // ── Design tokens (theme-driven) ────────────────────────────
  readonly property color themeBg: Commons.Color.background
  readonly property color themeFg: Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color warn: Commons.Color.urgent

  function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  // Surface is a darker cut of the theme background so it reads as "hardware".
  readonly property color surface: withAlpha(Qt.darker(themeBg, 1.45), 0.78)
  readonly property color card: withAlpha(themeFg, 0.07)
  readonly property color cardHover: withAlpha(themeFg, 0.12)
  readonly property color hairline: withAlpha(themeFg, 0.08)
  readonly property color fg: Qt.lighter(themeFg, 1.12)
  readonly property color dim: withAlpha(themeFg, 0.62)
  readonly property color faint: withAlpha(themeFg, 0.2)

  // SF Pro (Text for UI sizes, Display for the big clock), else Inter, else Noto Sans.
  readonly property string fontFamily: Qt.fontFamilies().indexOf("SF Pro Text") >= 0 ? "SF Pro Text" : Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "Noto Sans"
  readonly property string displayFamily: Qt.fontFamilies().indexOf("SF Pro Display") >= 0 ? "SF Pro Display" : fontFamily
  readonly property string iconFont: "JetBrainsMono Nerd Font"

  property int backlightPercent: -1
  signal brightnessChangedByUser(int percent)
  Process {
    running: true
    command: ["/usr/bin/python", root.home + "/.config/omarchy/plugins/kashif.notch/backlight.py"]
    stdout: SplitParser {
      onRead: function(line) {
        var level = Number(line)
        if (!Number.isFinite(level)) return
        if (root.backlightPercent >= 0) root.brightnessChangedByUser(level)
        root.backlightPercent = level
      }
    }
  }
  readonly property int restW: 380
  readonly property int restH: 32
  readonly property int peekW: 580
  readonly property int peekH: 132
  property var transfer: ({active: false, percent: -1, size: 0})
  property var spectrum: []
  Process {
    id: analyzer
    running: root.playing && !root.barHidden && !retrySpectrum.running
    command: ["/usr/bin/python", root.home + "/.config/omarchy/plugins/kashif.notch/spectrum.py"]
    stdout: SplitParser {
      onRead: function(line) { root.spectrum = line.trim().split(" ").map(Number) }
    }
    onExited: {
      root.spectrum = []
      if (root.playing && !root.barHidden) retrySpectrum.restart()
    }
  }
  Timer {
    id: retrySpectrum
    interval: 3000
  }
  readonly property bool playing: !!(player && player.isPlaying)
  readonly property string downloadText: transfer.percent >= 0 ? transfer.percent + "%"
    : transfer.size >= 1073741824 ? (transfer.size / 1073741824).toFixed(1) + " GB"
    : transfer.size >= 1048576 ? (transfer.size / 1048576).toFixed(1) + " MB"
    : transfer.size ? Math.ceil(transfer.size / 1024) + " KB" : "…"
  property real taskExtra: transfer.active ? 174 : playing ? 120 : recording ? 88 : 0
  Behavior on taskExtra { NumberAnimation { duration: 200; easing.type: Easing.InOutCubic } }
  Process {
    running: true
    command: ["/usr/bin/python", root.home + "/.config/omarchy/plugins/kashif.notch/downloads.py"]
    stdout: SplitParser {
      onRead: function(line) {
        try { root.transfer = JSON.parse(line) } catch (_) {}
      }
    }
    onExited: root.transfer = ({active: false, percent: -1, size: 0})
  }
  readonly property int restRadius: 16
  readonly property int peekRadius: 24
  readonly property int earR: 10         // concave corners that melt the notch into the screen edge
  readonly property int ccW: peekW   // same width as the hover state: pulling down only grows it downward
  readonly property int ccMaxH: 600   // window room; the panel itself sizes to its content
  readonly property int ccRadius: 28
  // Rounded screen corners: window radius (17) + screen-edge gap (6), so the
  // display's curve is concentric with the windows'.
  readonly property int screenCornerR: 23
  readonly property int morphMs: 360    // same curve and duration both ways

  // ── Shared state ────────────────────────────────────────────

  // Hide/show with Omarchy's own toggle (SUPER+SHIFT+SPACE → `omarchy toggle bar`),
  // same contract as the stock bar: presence of the bar-off flag = hidden.
  property bool barHidden: false
  readonly property string home: Quickshell.env("HOME")
  readonly property string omarchyRoot: omarchyPath || Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  Process {
    id: barHiddenProbe
    running: true
    command: ["bash", "-c", "[[ -f $HOME/.local/state/omarchy/toggles/bar-off ]] && echo yes || echo no"]
    stdout: SplitParser { onRead: function(line) { root.barHidden = String(line).trim() === "yes" } }
  }
  // Watch the directory: FileView can't observe a flag file that doesn't exist yet.
  FileView {
    path: root.home + "/.local/state/omarchy/toggles"
    watchChanges: true
    printErrors: false
    onFileChanged: barHiddenProbe.running = true
  }
  // 0 = shown, 1 = fully tucked above the screen edge. Two transitions so hiding
  // and showing each get their own curve.
  Item {
    id: slider
    property real v: 0
    states: State { name: "hidden"; when: root.barHidden; PropertyChanges { slider.v: 1 } }
    transitions: [
      Transition { to: "hidden"; NumberAnimation { property: "v"; duration: 300; easing.type: Easing.InCubic } },
      Transition { from: "hidden"; NumberAnimation { property: "v"; duration: 420; easing.type: Easing.OutQuint } }
    ]
  }

  // `omarchy-shell notch open wifi|bt` (SUPER+SHIFT+W / SUPER+SHIFT+B in
  // hypr/bindings.lua) opens the control centre straight on that page, on the
  // focused monitor. Pressing it again while that page is showing closes it.
  signal pageRequested(string page)
  // Esc anywhere: close the side panel and every notch (panels, launcher, banners)
  // on all monitors. Hyprland sends it via a non-consuming global shortcut
  // (hypr/bindings.lua), so the focused app still gets its Esc.
  signal closeAllRequested()
  function closeAll() { sidePanel.open = false; root.closeAllRequested() }
  GlobalShortcut {
    name: "closeAll"
    description: "Close notch panels, side panel and notification banners"
    onPressed: root.closeAll()
  }
  IpcHandler {
    target: "notch"
    function open(page: string): void { root.pageRequested(page) }
    // SUPER+A: right-edge panel with Insights + notifications (SidePanel.qml).
    function side(): void { sidePanel.toggle() }
    function closeAll(): void { root.closeAll() }
    // Notch style, like a theme: notch | wide-notch | pill | wide-pill.
    // CTRL+SUPER+ALT+SPACE cycles; setStyle picks one directly.
    function cycleStyle(): void { root.setStyle(root.styles[(root.styles.indexOf(root.style) + 1) % root.styles.length], true) }
    function setStyle(name: string): string { return root.setStyle(name, true) ? "ok" : "unknown style: " + name }
    function getStyle(): string { return root.style }
    // Flip one axis, keep the other.
    function toggleWide(): void { root.setStyle((root.wide ? "" : "wide-") + (root.detached ? "pill" : "notch"), true) }
    function toggleDetached(): void { root.setStyle((root.wide ? "wide-" : "") + (root.detached ? "notch" : "pill"), true) }
  }

  // ── Notch style, remembered across restarts in a state file. ──
  //   notch      — attached to the top edge, compact (with curved "ears")
  //   wide-notch — attached, control-centre width: now playing, Wi-Fi name, battery %
  //   pill       — floating Dynamic-Island pill below the edge, compact
  //   wide-pill  — floating, wide
  readonly property var styles: ["notch", "wide-notch", "pill", "wide-pill"]
  readonly property var styleNames: ({ "notch": "Notch", "wide-notch": "Wide notch", "pill": "Pill", "wide-pill": "Wide pill" })
  property string style: "notch"
  readonly property string styleFile: home + "/.local/state/kashif-notch/style"
  property bool styleLoaded: false
  readonly property bool wide: style.indexOf("wide") === 0
  // Detached pill: floats floatGap below the edge, all four corners round, no ears.
  readonly property bool detached: style.indexOf("pill") >= 0
  function setStyle(name, announce) {
    if (styles.indexOf(name) < 0) return false
    style = name
    Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && printf %s \"$2\" > \"$1\"", "sh", styleFile, name])
    if (announce) osdRequested({ icon: "display", message: styleNames[name], duration: 1100 })
    return true
  }
  Process {
    running: true
    // Older setups only had the "wide" flag file: read that as wide-notch.
    command: ["sh", "-c", "cat \"$1\" 2>/dev/null || { [ -e \"$2\" ] && echo wide-notch; } || echo notch",
              "sh", root.styleFile, root.home + "/.local/state/kashif-notch/wide"]
    stdout: SplitParser { onRead: function(line) { var n = String(line).trim(); if (root.styles.indexOf(n) >= 0) root.style = n; root.styleLoaded = true } }
  }
  property real floatGap: detached ? 6 : 0
  Behavior on floatGap { NumberAnimation { duration: 320; easing.type: Easing.OutQuint } }
  readonly property real attachedK: 1 - floatGap / 6   // 1 = attached look, 0 = floating

  // ── OSD: every `omarchy-osd` call (volume, brightness, mic, keyboard light…)
  // lands here; Omarchy's own OSD plugin is disabled in shell.json.
  signal osdRequested(var p)
  IpcHandler {
    target: "osd"
    function show(payloadJson: string): string {
      try { root.osdRequested(JSON.parse(payloadJson)) } catch (e) { return "error" }
      return "ok"
    }
    function close(): string { return "ok" }
    function state(): string { return "closed" }
    function ping(): string { return "ok" }
  }

  // ── Notifications: Omarchy's service mirrors each on-screen popup to a JSON
  // file; the notch shows a banner for each new one (Focus/DND respected,
  // since silenced notifications never become popups).
  readonly property string popupDir: home + "/.local/state/omarchy/notifications"
  property var popups: []          // on-screen popups, newest first
  property var seenPopups: ({})    // keys already announced
  property bool popupsPrimed: false
  signal noteArrived(var note)
  function popupKey(n) { return n.timestamp + "-" + n.originalId }
  Process {
    id: popupProbe
    command: ["sh", "-c", "awk 1 \"$HOME\"/.local/state/omarchy/notifications/*.json 2>/dev/null || true"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = []
        text.split("\n").forEach(function(line) {
          line = line.trim()
          if (!line) return
          try { var n = JSON.parse(line); if (NotificationFilter.shouldShow(n)) out.push(n) } catch (e) {}
        })
        out.sort(function(a, b) { return b.timestamp - a.timestamp })
        root.popups = out
        var seen = root.seenPopups
        for (var i = out.length - 1; i >= 0; i--) {
          var key = root.popupKey(out[i])
          if (seen[key]) continue
          seen[key] = true
          // Don't replay popups that were already up when the shell started.
          if (root.popupsPrimed) root.noteArrived(out[i])
        }
        root.seenPopups = seen
        root.popupsPrimed = true
      }
    }
  }
  // Debounced: the service writes/removes files in quick bursts.
  Timer { id: popupDebounce; interval: 120; onTriggered: if (popupProbe.running) restart(); else popupProbe.running = true }
  FileView {
    path: root.popupDir
    watchChanges: true
    printErrors: false
    onFileChanged: popupDebounce.restart()
  }
  Component.onCompleted: popupProbe.running = true
  function handleBanner(n, action) {
    if (!n) return
    Quickshell.execDetached(["omarchy-shell", "notifications", "handleBanner", popupKey(n), action])
  }

  // `omarchy-toggle-bar` nudges this target in case the directory watch went quiet.
  IpcHandler {
    target: "omarchy.bar"
    function syncHidden(): void { barHiddenProbe.running = true }
  }

  SystemClock { id: clock; precision: SystemClock.Minutes }

  property bool mediaDismissed: false
  property var hiddenPlayer: null
  readonly property bool hiddenPlaying: !!hiddenPlayer?.isPlaying
  onHiddenPlayingChanged: if (!hiddenPlaying) hiddenPlayer = null
  onPlayingChanged: if (playing) mediaDismissed = false
  readonly property var player: {
    var ps = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < ps.length; i++) if (ps[i] !== hiddenPlayer && ps[i].isPlaying) return ps[i]
    if (mediaDismissed) return null
    for (var j = 0; j < ps.length; j++) if (ps[j].trackTitle) return ps[j]
    return null
  }

  readonly property var battery: UPower.displayDevice
  readonly property int batteryPct: battery && battery.isPresent ? Math.round(battery.percentage * 100) : -1
  readonly property bool charging: battery && (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.FullyCharged)

  // Wi-Fi: radio on/off, and signal 0..100 (-1 when not connected).
  property bool wifiOn: false
  property int wifi: -1
  property string ssid: ""
  Process {
    id: wifiProbe
    // Line 1: radio state. Line 2: "<signal>:<ssid>" of the connected network (SSID may contain "\:").
    command: ["sh", "-c", "nmcli -t radio wifi; nmcli -t -f IN-USE,SIGNAL,SSID dev wifi list --rescan no 2>/dev/null | awk '/^\\*:/{print substr($0, 3); exit}'"]
    stdout: StdioCollector {
      onStreamFinished: {
        var l = text.trim().split("\n")
        root.wifiOn = l[0] === "enabled"
        var net = root.wifiOn && l.length > 1 ? l[1] : ""
        var i = net.indexOf(":")
        root.wifi = i > 0 ? parseInt(net.slice(0, i)) : -1
        root.ssid = i > 0 ? net.slice(i + 1).replace(/\\:/g, ":") : ""
      }
    }
  }
  Timer { interval: 10000; running: true; repeat: true; triggeredOnStart: true; onTriggered: wifiProbe.running = true }
  // Re-probe as soon as NetworkManager reports a change (toggle, connect, drop).
  Process {
    running: true
    command: ["nmcli", "monitor"]
    stdout: SplitParser { onRead: wifiKick.restart() }
  }
  Timer { id: wifiKick; interval: 300; onTriggered: wifiProbe.running = true }

  readonly property bool btConnected: {
    var ds = Bluetooth.devices ? Bluetooth.devices.values : []
    for (var i = 0; i < ds.length; i++) if (ds[i].connected) return true
    return false
  }

  readonly property var activeEntry: {
    var t = ToplevelManager.activeToplevel
    return t ? DesktopEntries.heuristicLookup(t.appId) : null
  }
  readonly property string activeName: {
    var t = ToplevelManager.activeToplevel
    if (!t) return "Desktop"
    if (activeEntry && activeEntry.name) return activeEntry.name
    var parts = String(t.appId || "").split(".")
    var s = parts[parts.length - 1] || "Desktop"
    return s.charAt(0).toUpperCase() + s.slice(1)
  }

  function focusWorkspace(id) {
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = \"" + id + "\" })"])
  }

  function clamp01(v) { return Math.max(0, Math.min(1, v)) }
  function lerp(a, b, t) { return a + (b - a) * t }

  SidePanel { id: sidePanel; ui: root }

  // ── One notch per monitor ───────────────────────────────────
  Variants {
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: Math.max(root.peekH, root.ccMaxH) + 12 + root.floatGap
        color: "transparent"
        surfaceFormat.opaque: false
        // Give the space back only once the notch is fully gone; reclaim it as soon
        // as it starts coming back, so it drops into an already-open slot.
        exclusionMode: slider.v >= 0.999 ? ExclusionMode.Ignore : ExclusionMode.Normal
        exclusiveZone: root.restH + root.floatGap
        WlrLayershell.namespace: "kashif-notch"
        WlrLayershell.layer: WlrLayer.Top
        // Keyboard only on demand while open, so Esc can close it once you've
        // interacted with the panel; apps keep their keyboard otherwise.
        // The launcher needs the keyboard at once (Exclusive: Esc / launching closes
        // it); the control centre only on demand.
        WlrLayershell.keyboardFocus: notch.mode === "launch" ? WlrKeyboardFocus.Exclusive
                                   : notch.mode === "open" || notch.mode === "info" ? WlrKeyboardFocus.OnDemand
                                   : WlrKeyboardFocus.None

        // While the control centre is open, three invisible strips (left of, right of
        // and below the panel) catch outside clicks and Esc and close it. Nothing
        // covers the panel itself, so its controls get their clicks. Sized from the
        // panel's final size, not the animating one, so they don't resize per frame.
        // Never give these (or anything) Exclusive keyboard focus: Hyprland then
        // routes every click on screen to that one layer, which froze the panel.
        ScrimStrip {
          notchItem: notch
          screen: win.modelData
          anchors { top: true; bottom: true; left: true }
          implicitWidth: (win.modelData.width - root.ccW) / 2
        }
        ScrimStrip {
          notchItem: notch
          screen: win.modelData
          anchors { top: true; bottom: true; right: true }
          implicitWidth: (win.modelData.width - root.ccW) / 2
        }
        ScrimStrip {
          notchItem: notch
          screen: win.modelData
          anchors { bottom: true; left: true }
          margins.left: (win.modelData.width - root.ccW) / 2
          implicitWidth: root.ccW
          implicitHeight: win.modelData.height - notch.panelHeight - root.floatGap
        }

        Connections {
          target: root
          function onCloseAllRequested() { if (notch.mode !== "rest") notch.mode = "rest" }
          function onPageRequested(page) {
            if (Hyprland.focusedMonitor && Hyprland.focusedMonitor.name !== win.modelData.name) return
            // "launch" = apps (SUPER+SPACE), "menu" = Omarchy menu (SUPER+ALT+SPACE),
            // "system" = the menu's System/power section (SUPER+ESCAPE).
            // Same key again closes it; the other key switches view.
            if (page === "launch" || page === "menu" || page === "system") {
              var view = page === "launch" ? "apps" : "menu"
              var start = page === "system" ? "system" : "root"
              if (notch.mode === "launch" && launcher.view === view && (view === "apps" || launcher.startId === start)) { notch.mode = "rest"; return }
              // Set the view up BEFORE opening, so the shape animates straight to
              // that view's height instead of the previous one and then re-adjusting.
              launcher.reset(view, start)
              notch.mode = "launch"
              return
            }
            // "insights" (SUPER+U) and "notes" (SUPER+N) share the info slot; the same
            // key closes it, the other key switches to it.
            if (page === "insights" || page === "notes") {
              if (notch.mode === "info" && notch.infoPage === page) { notch.mode = "rest"; return }
              notch.infoPage = page
              notch.mode = "info"
              return
            }
            if (notch.mode === "open" && ccBody.page === page) { notch.mode = "rest"; return }
            ccBody.openPage(page)   // before opening: animate straight to that page's height
            notch.mode = "open"
          }
        }

        // Per-monitor hide state: tucked away only while the bar is hidden AND the
        // notch is resting. (The root `slider` still drives the window space, so
        // summoning a panel while hidden floats it over windows instead of
        // reflowing them.)
        Item {
          id: hider
          property real v: 0
          states: State { name: "hidden"; when: root.barHidden && notch.mode === "rest"; PropertyChanges { hider.v: 1 } }
          transitions: [
            Transition { to: "hidden"; NumberAnimation { property: "v"; duration: 300; easing.type: Easing.InCubic } },
            Transition { from: "hidden"; NumberAnimation { property: "v"; duration: 420; easing.type: Easing.OutQuint } }
          ]
        }

        // While hidden: push the mouse against the top edge, around the middle,
        // and the notch slides down into its peek view (like macOS's auto-hiding
        // menu bar). Its own hover handling takes over from there.
        PanelWindow {
          screen: win.modelData
          visible: root.barHidden && notch.mode === "rest"
          anchors.top: true
          implicitWidth: root.peekW
          implicitHeight: 2
          color: "transparent"
          exclusionMode: ExclusionMode.Ignore
          WlrLayershell.namespace: "kashif-reveal"
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: { notch.mode = "peek"; revealCheck.restart() }
          }
        }

        // Rounded screen corners, one tiny overlay per corner.
        ScreenCorner { screen: win.modelData; anchors { top: true; left: true } corner: 0 }
        ScreenCorner { screen: win.modelData; anchors { top: true; right: true } corner: 1 }
        ScreenCorner { screen: win.modelData; anchors { bottom: true; left: true } corner: 2 }
        ScreenCorner { screen: win.modelData; anchors { bottom: true; right: true } corner: 3 }

        readonly property bool isFocusedMonitor: !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === win.modelData.name

        // OSD: only over a resting (or already-showing OSD) notch; open panels
        // already show their own sliders.
        Connections {
          target: root
          function onBrightnessChangedByUser(percent) {
            if (/^(eDP|LVDS|DSI)-/.test(win.modelData.name)) notch.showBrightness(percent)
          }
          function onOsdRequested(p) {
            if (!win.isFocusedMonitor) return
            if (p.icon === "brightness" && p.value !== undefined) {
              notch.showBrightness(100 * Number(p.value) / (Number(p.max) || 100))
              return
            }
            if (/^volume($|-)/.test(p.icon || "") && p.value !== undefined) {
              rightWing.showVolume(Number(p.value), Number(p.max) || 100, p.icon === "volume-muted")
              return
            }
            if (notch.mode !== "rest" && notch.mode !== "osd") return
            var st = OsdModel.stateForShow(p.icon || "", p.message || "",
                                           p.value === undefined ? "" : String(p.value),
                                           p.max === undefined ? "100" : String(p.max),
                                           p.progressText || "",
                                           p.duration === undefined ? "1200" : String(p.duration))
            notch.osdIcon = st.icon
            notch.osdKind = String(p.icon || "").toLowerCase()
            notch.osdHasProgress = st.hasProgress
            notch.osdValue = st.maxValue > 0 ? st.value / st.maxValue : 0
            notch.osdText = st.message
            notch.mode = "osd"
            osdTimer.interval = st.duration > 0 ? st.duration : 1500
            osdTimer.restart()
          }
          function onNoteArrived(n) {
            if (!win.isFocusedMonitor) return
            // Never interrupt the control centre or the launcher.
            if (notch.mode === "open" || notch.mode === "launch" || notch.mode === "info") return
            notch.note = n
            notch.mode = "notify"
          }
          function onPopupsChanged() {
            // The banner's popup expired or was dismissed elsewhere: fold back.
            if (notch.mode !== "notify" || !notch.note) return
            var key = root.popupKey(notch.note)
            for (var i = 0; i < root.popups.length; i++) if (root.popupKey(root.popups[i]) === key) return
            notch.mode = "rest"
          }
        }

        mask: Region {
          x: notch.x; y: notch.y; width: notch.width; height: notch.height
          Region { x: leftWing.x; y: leftWing.y; width: leftWing.width * leftWing.scale; height: leftWing.height * leftWing.scale }
          Region { x: rightWing.x + rightWing.width - rightWing.width * rightWing.scale; y: rightWing.y; width: rightWing.width * rightWing.scale; height: rightWing.height * rightWing.scale }
        }
        SideControls {
          id: leftWing
          ui: root
          leftSide: true
          transformOrigin: Item.TopLeft
          scale: Math.min(1, Math.max(0, notch.x - root.floatGap - 18)/width)
          anchors.left: parent.left
          anchors.leftMargin: root.floatGap
          y: root.floatGap - slider.v * (height + root.floatGap)
        }
        SideControls {
          id: rightWing
          ui: root
          leftSide: false
          transformOrigin: Item.TopRight
          scale: Math.min(1, Math.max(0, win.width - notch.x - notch.width - root.floatGap - 18)/width)
          anchors.right: parent.right
          anchors.rightMargin: root.floatGap
          y: leftWing.y
        }

        Rectangle {
          id: notch
          property int brightnessLevel: root.backlightPercent >= 0 ? root.backlightPercent : 100
          function showBrightness(value) {
            if (!Number.isFinite(value)) return
            brightnessLevel = Math.max(0, Math.min(100, Math.round(value)))
            brightnessHold.restart()
          }
          Timer { id: brightnessHold; interval: 1200 }
          // Animate the centered body independently of the right-hand extension.
          readonly property real meterSpan: brightnessMeter.width

          // "rest" | "peek" | "open" | "launch" | "info" | "osd" | "notify"
          property string mode: "rest"
          property string infoPage: "insights"   // which panel the info slot shows: insights | notes
          property real corner: root.restRadius
          // Header row + control centre content + bottom padding (14, same as the sides).
          readonly property real ccHeight: 48 + ccBody.implicitHeight + 14
          // Animated with the shape by the same transition, so everything moves on one curve:
          //   pt — 0 rest layout, 1 peek layout (shared elements glide between the two)
          //   ct — 0 closed, 1 control centre open
          property real pt: 0
          property real ct: 0
          //   lt — 0 closed, 1 launcher open (shares the control-centre header layout)
          property real lt: 0
          //   it — 0 closed, 1 Insights open (shares the control-centre header layout)
          property real it: 0
          //   ot — OSD meter, nt — notification banner
          property real ot: 0
          property real nt: 0

          property string osdIcon: ""
          property string osdKind: ""   // the OSD's icon key: volume*, brightness, keyboard, mic*…
          // Wide bar: what the meter is acting on, e.g. "Speaker · Built-in", "Buds · Bluetooth".
          readonly property var osdContext: {
            var k = osdKind
            if (k.indexOf("volume") === 0 || k === "mute" || k === "muted") {
              var sk = ccBody.sink
              var nm = String(sk ? sk.name || "" : "")
              var props = sk && sk.properties ? sk.properties : ({})
              var api = String(props["device.api"] || ""), bus = String(props["device.bus"] || "")
              var desc = String(sk ? sk.description || "" : "")
              var kind = api === "bluez5" || nm.indexOf("bluez") === 0 ? "Bluetooth"
                       : bus === "usb" || nm.indexOf("usb") >= 0 ? "USB"
                       : /hdmi|displayport/i.test(ccBody.outputName) ? "Display audio" : "Built-in"
              // Short, human name: "AB13X USB Audio" → "AB13X"; built-ins keep "Speaker"/"Headphones".
              var name = ccBody.outputName || "Output"
              if (kind === "USB") name = name.replace(/\s*USB\s*Audio\s*$/i, "") || name
              var headset = /head(set|phone)/i.test(desc + " " + name)
              return { glyph: kind === "Bluetooth" ? "󰂰" : kind === "Display audio" ? "󰡁" : headset ? "󰋋" : kind === "USB" ? "󰕓" : "󰓃",
                       name: name, sub: ccBody.muted ? "Muted" : kind }
            }
            if (k === "brightness" || k === "display") return { glyph: "󰌢", name: "Display", sub: "Built-in" }
            if (k === "keyboard") return { glyph: "󰌌", name: "Keyboard", sub: "Backlight" }
            if (k.indexOf("mic") === 0 || k.indexOf("microphone") === 0) return { glyph: "󰍬", name: "Microphone", sub: k.indexOf("off") > 0 || k.indexOf("mute") > 0 ? "Muted" : "Input" }
            return null
          }
          property bool osdHasProgress: false
          property real osdValue: 0
          property string osdText: ""
          // Wide bar: keep its full width (no shrink-and-spring), the meter just grows longer.
          readonly property real osdWidth: root.wide ? root.ccW
                                         : osdHasProgress ? 300 : Math.min(root.peekW, Math.max(240, osdMessage.implicitWidth + 84))
          property var note: null
          // Clamped so the spring overshoot doesn't push content past its spot.
          readonly property real t: root.clamp01(pt)
          readonly property real c: root.clamp01(ct + lt + it)
          // Extras appear only once the shape can hold them.
          readonly property real peekProgress: root.clamp01((pt - 0.28) / 0.72)
          readonly property real peekReveal: peekProgress * peekProgress * (3 - 2 * peekProgress)
          readonly property real ccReveal: root.clamp01((ct - 0.5) / 0.45)
          readonly property real launchReveal: root.clamp01((lt - 0.5) / 0.45)
          readonly property real infoReveal: root.clamp01((it - 0.5) / 0.45)
          readonly property real osdReveal: root.clamp01((ot - 0.35) / 0.5)
          readonly property real notifyReveal: root.clamp01((nt - 0.5) / 0.45)

          x: Math.round((parent.width - centeredWidth) / 2)
          // Hidden: slide up past the screen edge (ears included) — but only while
          // resting. Peek / control centre / launcher bring it down even when the
          // bar is hidden. Clamped so it never leaves the top edge (no sliver of gap).
          y: root.floatGap - Math.max(0, hider.v) * (height + root.earR + 4 + root.floatGap)
          // Resting width: the compact pill, or the wide bar (CTRL+SUPER+ALT+SPACE).
          property real wt: root.wide ? 1 : 0
          Behavior on wt { NumberAnimation { duration: root.morphMs + 40; easing.type: Easing.OutQuint } }
          // Wide-bar extras show only while resting.
          readonly property real wideReveal: wt * (1 - Math.max(t, c, osdReveal, notifyReveal))
          // Fit the scaled clock, both icon rows, and the outer padding.
          readonly property real compactWidth: root.transfer.active || root.recording
              ? root.restW + root.taskExtra
              : Math.ceil(timestampLabel.width * 14 / 17 + leftKeys.width + rightKeys.width + 44 + waveBox.width * 8 / 52)
          property real bodyWidth: root.lerp(notch.compactWidth, root.ccW, wt)
          readonly property bool calendarOpen: !!calendar.item?.opened
          onCalendarOpenChanged: if (calendarOpen) mode = "rest"
          property real calendarReveal: calendarOpen ? 1 : 0
          Behavior on calendarReveal {
            NumberAnimation { duration: notch.calendarOpen ? 250 : 135; easing.type: Easing.OutCubic }
          }
          readonly property real centeredWidth: root.lerp(bodyWidth, root.ccW, calendarReveal)
          width: Math.round(centeredWidth + meterSpan)
          height: root.restH
          color: root.withAlpha(root.surface, root.lerp(root.surface.a, 0.97, Math.max(notch.t, calendarReveal)))
          topLeftRadius: corner * (1 - root.attachedK)
          topRightRadius: corner * (1 - root.attachedK)
          bottomLeftRadius: corner * (1 - calendarReveal)
          bottomRightRadius: corner * (1 - calendarReveal)
          Behavior on color { ColorAnimation { duration: 400 } }
          // Page changes inside the control centre resize it smoothly. (State
          // transitions take precedence over this while opening/closing.)
          Behavior on height { enabled: notch.mode === "open" || notch.mode === "launch" || notch.mode === "info"; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

          // "rest" is an explicit state rather than the default one: reverting to the
          // default after an interrupted transition (a banner dismissed while still
          // opening) could leave height unbound and stuck at the banner's size.
          state: mode
          states: [
            State {
              name: "rest"
              PropertyChanges {
                notch.bodyWidth: root.lerp(notch.compactWidth, root.ccW, notch.wt)
                notch.height: root.restH
                notch.corner: root.restRadius
                notch.pt: 0; notch.ct: 0; notch.lt: 0; notch.it: 0; notch.ot: 0; notch.nt: 0
              }
            },
            State {
              name: "peek"
              PropertyChanges { notch.bodyWidth: root.peekW; notch.height: root.peekH; notch.corner: root.peekRadius; notch.pt: 1 }
            },
            State {
              name: "open"
              PropertyChanges { notch.bodyWidth: root.ccW; notch.height: notch.ccHeight; notch.corner: root.ccRadius; notch.ct: 1 }
            },
            State {
              name: "osd"
              PropertyChanges { notch.bodyWidth: notch.osdWidth; notch.height: root.restH + 6; notch.corner: (root.restH + 6) / 2; notch.ot: 1 }
            },
            State {
              name: "notify"
              PropertyChanges { notch.bodyWidth: root.peekW; notch.height: 82; notch.corner: root.peekRadius; notch.nt: 1 }
            },
            State {
              name: "launch"
              PropertyChanges { notch.bodyWidth: root.ccW; notch.height: notch.launchHeight; notch.corner: root.ccRadius; notch.lt: 1 }
            },
            State {
              name: "info"
              PropertyChanges { notch.bodyWidth: root.ccW; notch.height: notch.infoHeight; notch.corner: root.ccRadius; notch.it: 1 }
            }
          ]
          transitions: [
            // Keep the outline, header and media reveal on a single curve.
            Transition {
              from: "rest"; to: "peek"; reversible: true
              NumberAnimation {
                properties: "bodyWidth,height,corner,pt,ct,lt,it,ot,nt"
                duration: 210
                easing.type: Easing.InOutSine
              }
            },
            // OSD: the pill springs a little wider, and back.
            Transition {
              from: "rest"; to: "osd"
              ParallelAnimation {
                NumberAnimation { properties: "bodyWidth,height,pt,ct,lt,it,ot,nt"; duration: root.morphMs; easing.type: Easing.OutBack; easing.overshoot: 0.6 }
                NumberAnimation { property: "corner"; duration: root.morphMs; easing.type: Easing.OutCubic }
              }
            },
            Transition {
              from: "osd"; to: "rest"
              ParallelAnimation {
                NumberAnimation { properties: "bodyWidth,height,pt,ct,lt,it,ot,nt"; duration: root.morphMs; easing.type: Easing.OutBack; easing.overshoot: 0.6 }
                NumberAnimation { property: "corner"; duration: root.morphMs; easing.type: Easing.OutCubic }
              }
            },
            // Tall panels (control centre, launcher): no overshoot, which on a
            // ~450px panel read as "opens too far, then re-adjusts".
            Transition {
              ParallelAnimation {
                NumberAnimation { properties: "bodyWidth,height,pt,ct,lt,it,ot,nt"; duration: root.morphMs + 40; easing.type: Easing.OutQuint }
                NumberAnimation { property: "corner"; duration: root.morphMs + 40; easing.type: Easing.OutQuint }
              }
            }
          ]

          // Hover peeks (not while the control centre is open). Hysteresis: brushing
          // past doesn't open it; leaving closes almost at once.
          HoverHandler {
            id: notchHover
            onHoveredChanged: {
              if (hovered) { closeTimer.stop(); openTimer.restart() }
              else { openTimer.stop(); closeTimer.restart() }
            }
          }
          Timer { id: openTimer; interval: 15; onTriggered: if (notch.mode === "rest" && !calendar.item?.opened) notch.mode = "peek" }
          Timer { id: closeTimer; interval: 55; onTriggered: if (notch.mode === "peek") notch.mode = "rest" }
          Timer { id: osdTimer; interval: 1200; onTriggered: if (notch.mode === "osd") notch.mode = notchHover.hovered ? "peek" : "rest" }
          // Banner stays ~5s, paused while hovered.
          Timer {
            interval: 5000
            running: notch.mode === "notify" && !notchHover.hovered
            onTriggered: notch.mode = "rest"
          }
          // After a top-edge reveal: if the pointer isn't actually on the notch
          // (it slid in under a still cursor, then you moved away), tuck it back.
          Timer { id: revealCheck; interval: 1200; onTriggered: if (notch.mode === "peek" && !notchHover.hovered) notch.mode = "rest" }

          Item {
            id: keyCatcher
            focus: true
            Keys.onEscapePressed: notch.mode = "rest"
          }
          property bool sudoMenu: false
          onModeChanged: {
            if (mode !== "peek") sudoMenu = false
            if (mode === "open" || mode === "info") keyCatcher.forceActiveFocus()
          }
          // Header row + launcher content + bottom padding.
          readonly property real launchHeight: 48 + launcher.implicitHeight + 14
          // Final height of whichever panel is up (the click-catcher strips use it).
          readonly property real infoHeight: 48 + (infoPage === "notes" ? notesPanel.implicitHeight : insights.implicitHeight) + 14
          readonly property real panelHeight: mode === "launch" ? launchHeight : mode === "info" ? infoHeight : ccHeight

          // Click opens the control centre. While open, only the header row closes
          // it, so clicks in the gaps between controls don't. Declared before the
          // content so buttons, sliders and the list win their own clicks.
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              if (notch.mode === "info" && notch.infoPage === "insights") notch.mode = "rest"   // look-only: any click closes
              else if (notch.mode === "open" || notch.mode === "launch" || notch.mode === "info") { if (mouse.y < 46) notch.mode = "rest" }
              else notch.mode = "open"
            }
            // Scroll = volume, 5% per wheel click, like the old Waybar pill: over the
            // resting/peeking notch (the usual OSD shows) and anywhere on the control
            // centre's main page (its volume slider moves). The Wi-Fi/Bluetooth pages
            // and the launcher keep scrolling their lists.
            property real wheelAcc: 0
            onWheel: function(wheel) {
              var ccMain = notch.mode === "open" && ccBody.page === "main"
              if (!ccMain && (notch.mode === "open" || notch.mode === "launch" || notch.mode === "info")) { wheel.accepted = false; return }
              wheelAcc += wheel.angleDelta.y
              var steps = Math.trunc(wheelAcc / 120)   // one notch of a mouse wheel; touchpads add up
              if (steps === 0) return
              wheelAcc -= steps * 120
              if (notch.mode === "peek") notch.mode = "rest"   // let the volume OSD take over the hover
              Quickshell.execDetached(["omarchy-audio-output-volume", (steps > 0 ? "+" : "") + (steps * 5)])
            }
          }


          // Content is clipped to the live shape so nothing ever draws outside it.
          Item {
            id: clipper
            anchors.fill: parent
            clip: true

            Item {
              id: header
              readonly property string hint: waveHover.hovered ? "Music visualizer"
                : sudoKey.hovered ? sudoKey.title
                : recordKey.hovered ? recordKey.title
                : awakeKey.hovered ? awakeKey.title
                : calendarMouse.containsMouse ? "Calendar"
                : reminderKey.hovered ? reminderKey.title
                : nightKey.hovered ? nightKey.title
                : sunMouse.containsMouse || meterHover.hovered ? "Brightness"
                : music.hint
              anchors.left: parent.left
              width: notch.centeredWidth
              height: 32 + 14 * notch.t
              opacity: 1 - Math.max(notch.osdReveal, notch.notifyReveal)
              visible: opacity > 0.01
              Label {
                id: timestampLabel
                anchors.horizontalCenterOffset: root.transfer.active || root.recording ? 0
                    : (leftKeys.width - rightKeys.width + waveBox.width * 8 / 52) / 2 * (1 - notch.t) * (1 - notch.wt) * (1 - notch.calendarReveal)
                anchors.centerIn: parent
                text: Qt.formatDateTime(clock.date, "ddd, MMM d   h:mm AP")
                // Scale the same glyphs throughout the animation, avoiding pixel-size jumps.
                font.pixelSize: 17
                renderType: Text.QtRendering
                scale: (14 + 3 * notch.t) / 17
                anchors.alignWhenCentered: false
                readonly property real gap: 10 + 4 * notch.t - width * (1 - scale) / 2
                font.weight: Font.DemiBold
              }
              // Let Omarchy own the calendar panel; the notch paints the clock.
              Loader {
                id: calendar
                anchors.fill: timestampLabel
                opacity: 0
                sourceComponent: root.barWidgetRegistry?.widgets["omarchy.clock"]?.component ?? null
                onLoaded: {
                  item.bar = rightWing
                  Qt.callLater(function() {
                    if (!calendar.item) return
                    for (var child of calendar.item.children) {
                      if (child instanceof Loader && child.item && "barIdentity" in child.item) {
                        rightWing.attachDetails(child.item, notch)
                        break
                      }
                    }
                  })
                }
              }
              MouseArea {
                id: calendarMouse
                hoverEnabled: true
                anchors.fill: timestampLabel
                cursorShape: Qt.PointingHandCursor
                enabled: notch.mode === "rest" || notch.mode === "peek"
                onClicked: {
                  notch.mode = "rest"
                  calendar.item?.togglePanel()
                }
              }
              Row {
                anchors.left: parent.left
                anchors.leftMargin: 15
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7
                opacity: Math.min(1, Math.max(0, (header.width - 365) / 65)) * (1 - notch.t)
                visible: notch.mode === "rest" && opacity > 0
                Label { visible: root.recording; text: "●"; color: root.warn; font.pixelSize: 13 }
              }
              Label {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                visible: notch.mode === "rest" && opacity > 0
                opacity: Math.max(0, Math.min(1, (header.width - 440) / 50)) * (1 - notch.t) * (1 - brightnessMeter.opacity)
                text: root.transfer.active ? "↓ " + root.downloadText : root.recording ? "REC" : ""
                color: root.accent
                font.pixelSize: 12
                font.bold: true
              }
              Row {
                id: leftKeys
                anchors.right: timestampLabel.left
                anchors.rightMargin: timestampLabel.gap
                anchors.verticalCenter: parent.verticalCenter
                Item {
                  id: waveBox
                  HoverHandler { id: waveHover }
                  width: root.playing ? 52 : 0
                  height: 26
                  clip: true
                  Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.InOutCubic } }
                  Row {
                    anchors.centerIn: parent
                    height: 22
                    spacing: 2
                    Repeater {
                      model: 10
                      delegate: Rectangle {
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3; radius: 1.5
                        height: 3 + 18 * (root.spectrum[index] || 0)
                        color: root.accent
                        Behavior on height {
                          NumberAnimation { duration: 65; easing.type: Easing.OutQuad }
                        }
                      }
                    }
                  }
                }
                ActionKey {
                  id: sudoKey
                  glyph: ""
                  title: "Passwordless sudo options"
                  active: notch.sudoMenu
                  action: () => {
                    notch.mode = "peek"
                    notch.sudoMenu = !notch.sudoMenu
                  }
                }
                ActionKey { id: recordKey; glyph: root.recording ? "󰓛" : "󰻃"; title: root.recording ? "Stop recording" : "Record screen"; active: root.recording; action: ["omarchy-capture-screenrecording"] }
                ActionKey { id: awakeKey; glyph: "󰅶"; title: "Stay awake"; active: root.awake; action: ["omarchy-toggle-idle"] }
              }
              Row {
                id: rightKeys
                anchors.left: timestampLabel.right
                anchors.leftMargin: timestampLabel.gap
                anchors.verticalCenter: parent.verticalCenter
                ActionKey { id: reminderKey; glyph: "󰂚"; title: "Set reminder"; action: ["omarchy-reminder","-i"] }
                ActionKey { id: nightKey; glyph: "󰖔"; title: "Night light"; active: root.night; action: ["omarchy-toggle-nightlight"] }
                Rectangle {
                  width: 32; height: 26; radius: 13
                  color: sunMouse.containsMouse ? root.hairline : "transparent"
                  Accessible.name: "Display brightness"
                  Accessible.role: Accessible.Button
                  Item {
                    id: sunIcon
                    // Fill counterclockwise from twelve o’clock and clear in reverse.
                    readonly property int rays: Math.floor(notch.brightnessLevel * 8 / 100)
                    anchors.centerIn: parent
                    width: 18; height: 18
                    readonly property color ink: brightnessHold.running ? root.accent : root.fg
                    Rectangle {
                      anchors.centerIn: parent
                      width: 8; height: 8; radius: 4
                      color: sunIcon.ink
                    }
                    Repeater {
                      model: 8
                      delegate: Item {
                        required property int index
                        anchors.fill: parent
                        rotation: -index * 45
                        opacity: index < sunIcon.rays ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                        Rectangle {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: 2; height: 3; radius: 1
                          color: sunIcon.ink
                        }
                      }
                    }
                  }
                  MouseArea {
                    id: sunMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached(["omarchy-shell", "omarchy.monitor", "toggle"])
                    onWheel: function(wheel) {
                      if (wheel.angleDelta.y !== 0)
                        Quickshell.execDetached(["omarchy-brightness-display", "--monitor", win.modelData.name,
                                                 wheel.angleDelta.y > 0 ? "+5%" : "5%-"])
                      wheel.accepted = true
                    }
                  }
                }
              }
              LevelMeter {
                id: brightnessMeter
                width: expanded ? 141 : 0
                anchors.left: rightKeys.right
                HoverHandler { id: meterHover }
                ui: root; height: 26
                anchors.verticalCenter: parent.verticalCenter
                expanded: brightnessHold.running && (notch.mode === "rest" || notch.mode === "peek")
                percent: notch.brightnessLevel
              }
            }
            Column {
              anchors.horizontalCenter: header.horizontalCenter
              y: 49
              spacing: 8
              visible: notch.sudoMenu && notch.peekReveal > 0
              opacity: notch.peekReveal
              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Passwordless sudo  ·  All apps running as you can gain root access"
                font.pixelSize: 13
                color: root.fg
              }
              Row {
                spacing: 8
                Repeater {
                  model: ["15 min", "30 min", "1 hour", "Until I turn it off", "Turn off", "Cancel"]
                  delegate: Rectangle {
                    required property string modelData
                    required property int index
                    width: [70, 70, 70, 138, 76, 72][index]
                    height: 36
                    radius: 12
                    color: choiceMouse.containsMouse ? root.accent : root.hairline
                    Accessible.name: modelData
                    Accessible.role: Accessible.Button
                    Label {
                      anchors.centerIn: parent
                      text: modelData
                      font.pixelSize: 14
                      font.weight: Font.DemiBold
                      color: choiceMouse.containsMouse ? root.themeBg : root.fg
                    }
                    MouseArea {
                      id: choiceMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        notch.sudoMenu = false
                        if (index === 5) return
                        notch.mode = "rest"
                        if (index === 4) disableSudo.running = true
                        else Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation",
                          "/usr/bin/omarchy-sudo-passwordless", ["15", "30", "60", "permanent"][index]])
                      }
                    }
                  }
                }
              }
            }
            Process {
              id: disableSudo
              command: ["/usr/bin/bash", "-c", "/usr/bin/omarchy-sudo-passwordless --disable && /usr/bin/sudo -K"]
              onExited: (code, status) => Quickshell.execDetached(["notify-send", "Passwordless sudo",
                code === 0 && status === 0 ? "Turned off" : "Could not confirm that passwordless sudo is off"])
            }
            MediaCard {
              id: music
              onPlayerFocused: notch.mode = "rest"
              onDismissed: notch.mode = "rest"
              anchors.horizontalCenter: header.horizontalCenter
              y: 44 - 6 * (1 - notch.peekReveal)
              opacity: notch.peekReveal
              visible: !notch.sudoMenu && opacity > 0
              enabled: notch.mode === "peek"
            }
            Row {
              anchors.horizontalCenter: header.horizontalCenter
              y: 109
              visible: !notch.sudoMenu && opacity > 0
              opacity: notch.peekReveal
              spacing: 12
              Label {
                text: header.hint
                visible: !!text
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: root.fg
              }
              Label {
                text: root.transfer.active ? "↓ Downloading  " + root.downloadText : ""
                visible: !!text
                font.pixelSize: 12; color: root.accent
              }
              Rectangle {
                visible: root.transfer.active && root.transfer.percent >= 0
                width: 150; height: 4; radius: 2; color: root.faint
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                  width: parent.width * Math.max(0, root.transfer.percent) / 100
                  height: 4; radius: 2; color: root.accent
                  Behavior on width { NumberAnimation { duration: 160 } }
                }
              }
              Label {
                visible: !root.transfer.active && !header.hint
                text: "Click the date for calendar"
                font.pixelSize: 11; color: root.dim
              }
            }

            // ── Control centre: unfolds under the header row ──
            ControlCenter {
              id: ccBody
              ui: root
              active: notch.mode === "open"
              width: root.ccW - 28
              anchors.horizontalCenter: parent.horizontalCenter
              y: 48 + 10 * (1 - notch.ccReveal)
              opacity: notch.ccReveal
              visible: opacity > 0
            }

            // ── OSD meter: icon · bar · value (or icon · message) ──
            Item {
              anchors.fill: parent
              opacity: notch.osdReveal
              visible: opacity > 0
              Text {
                id: osdGlyph
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                text: notch.osdIcon
                color: root.fg
                font.family: root.iconFont
                font.pixelSize: 16
              }
              // Wide bar only: the device / target beside the icon.
              Row {
                id: osdCtx
                visible: root.wide && notch.osdHasProgress && notch.osdContext !== null
                anchors.left: osdGlyph.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Label {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.min(implicitWidth, 104)
                  elide: Text.ElideRight
                  text: notch.osdContext ? notch.osdContext.name : ""
                  font.pixelSize: 13
                  font.weight: Font.DemiBold
                }
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: subRow.implicitWidth + 14
                  height: 20
                  radius: 10
                  color: root.card
                  Row {
                    id: subRow
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      text: notch.osdContext ? notch.osdContext.glyph : ""
                      color: root.dim
                      font.family: root.iconFont
                      font.pixelSize: 11
                    }
                    Label {
                      anchors.verticalCenter: parent.verticalCenter
                      text: notch.osdContext ? notch.osdContext.sub : ""
                      color: notch.osdContext && notch.osdContext.sub === "Muted" ? root.warn : root.dim
                      font.pixelSize: 11
                      font.weight: Font.Medium
                    }
                  }
                }
              }
              Rectangle {
                visible: notch.osdHasProgress
                // Fixed start in the wide bar, so the meter lines up whatever the label says.
                anchors.left: osdCtx.visible ? parent.left : osdGlyph.right
                anchors.leftMargin: osdCtx.visible ? Math.max(192, osdCtx.x + osdCtx.width + 16) : 14
                anchors.right: osdValueLabel.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                height: root.wide ? 8 : 6
                radius: height / 2
                color: root.faint
                Rectangle {
                  height: parent.height
                  radius: parent.radius
                  width: parent.width * root.clamp01(notch.osdValue)
                  color: root.accent
                  Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
              }
              Label {
                id: osdValueLabel
                visible: notch.osdHasProgress
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                horizontalAlignment: Text.AlignRight
                text: Math.round(root.clamp01(notch.osdValue) * 100)
                font.pixelSize: 13
                font.weight: Font.DemiBold
              }
              Label {
                id: osdMessage
                visible: !notch.osdHasProgress
                anchors.left: osdGlyph.right
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: notch.osdText
                font.pixelSize: 13
                font.weight: Font.Medium
              }
            }

            // ── Notification banner under the header ──
            Item {
              id: banner
              readonly property var n: notch.note
              // The banner IS the island while it shows: no header above it.
              width: root.peekW - 20
              height: 66
              anchors.horizontalCenter: parent.horizontalCenter
              y: 8 + 6 * (1 - notch.notifyReveal)
              opacity: notch.notifyReveal
              visible: opacity > 0 && n !== null

              Rectangle {
                anchors.fill: parent
                radius: 18
                color: bannerMouse.containsMouse ? root.card : "transparent"
                Behavior on color { ColorAnimation { duration: 140 } }
              }
              MouseArea {
                id: bannerMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.handleBanner(banner.n, "activate"); notch.mode = "rest" }
              }
              Rectangle {
                id: noteIcon
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 42; height: 42; radius: 11
                color: root.faint
                clip: true
                Image {
                  id: noteImage
                  anchors.fill: parent
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  smooth: true
                  mipmap: true
                  sourceSize: Qt.size(96, 96)
                  source: {
                    var n = banner.n
                    if (!n) return ""
                    // image / appIcon may each be a file path, a URL, or a themed icon name.
                    var img = String(n.image || "")
                    if (img) {
                      if (img.charAt(0) === "/") return "file://" + img
                      if (img.indexOf("://") > 0) return img
                      return Quickshell.iconPath(img, true)
                    }
                    var icon = String(n.appIcon || "")
                    if (!icon) return ""
                    if (icon.indexOf("file://") === 0) return icon
                    if (icon.charAt(0) === "/") return "file://" + icon
                    return Quickshell.iconPath(icon, true)   // themed icon name
                  }
                }
                Text {
                  visible: noteImage.status !== Image.Ready
                  anchors.centerIn: parent
                  text: banner.n && banner.n.glyph ? banner.n.glyph : String.fromCodePoint(0xF009A)
                  color: root.fg
                  font.family: root.iconFont
                  font.pixelSize: 19
                }
              }
              Column {
                anchors.left: noteIcon.right
                anchors.leftMargin: 12
                anchors.right: noteClose.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Label {
                  width: parent.width
                  text: (banner.n ? String(banner.n.app || "Notification") : "")
                        + (root.popups.length > 1 ? "  ·  +" + (root.popups.length - 1) + " more" : "")
                  color: root.dim
                  elide: Text.ElideRight
                  font.pixelSize: 11
                  font.weight: Font.Medium
                }
                Label {
                  width: parent.width
                  text: banner.n ? String(banner.n.summary || "") : ""
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.pixelSize: 13
                  font.weight: Font.DemiBold
                }
                Label {
                  width: parent.width
                  visible: text !== ""
                  text: banner.n ? String(banner.n.body || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ") : ""
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  color: root.dim
                  font.pixelSize: 12
                }
              }
              // × dismisses without running the action.
              Rectangle {
                id: noteClose
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; radius: 13
                color: closeMouse.containsMouse ? root.faint : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
                Text {
                  anchors.centerIn: parent
                  text: String.fromCodePoint(0xF0156)
                  color: root.dim
                  font.family: root.iconFont
                  font.pixelSize: 14
                }
                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: { root.handleBanner(banner.n, "dismiss"); notch.mode = "rest" }
                }
              }
            }

            // ── Launcher: same header, search + apps underneath ──
            Launcher {
              id: launcher
              ui: root
              active: notch.mode === "launch"
              width: root.ccW - 28
              anchors.horizontalCenter: parent.horizontalCenter
              y: 48 + 10 * (1 - notch.launchReveal)
              opacity: notch.launchReveal
              visible: opacity > 0
              onCloseRequested: notch.mode = "rest"
            }

            // ── Insights: look-only metrics under the same header (SUPER+U) ──
            Insights {
              id: insights
              ui: root
              active: notch.mode === "info" && notch.infoPage === "insights"
              width: root.ccW - 28
              anchors.horizontalCenter: parent.horizontalCenter
              y: 48 + 10 * (1 - notch.infoReveal)
              opacity: notch.infoPage === "insights" ? notch.infoReveal : 0
              visible: opacity > 0
            }

            // ── Notifications: history cards under the same header (SUPER+N) ──
            NotesPanel {
              id: notesPanel
              ui: root
              active: notch.mode === "info" && notch.infoPage === "notes"
              width: root.ccW - 28
              anchors.horizontalCenter: parent.horizontalCenter
              y: 48 + 10 * (1 - notch.infoReveal)
              opacity: notch.infoPage === "notes" ? notch.infoReveal : 0
              visible: opacity > 0
            }
          }

          Ear { fill: notch.color; anchors.right: parent.left; mirrored: false; opacity: root.attachedK; visible: opacity > 0 }
          Ear { fill: notch.color; anchors.left: parent.right; mirrored: true; opacity: root.attachedK; visible: opacity > 0 }
        }
      }
    }
  }

  // ── Pieces ──────────────────────────────────────────────────

  // A black concave corner (0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right).
  // Overlay layer so it also rounds fullscreen apps; empty input mask = click-through.
  component ScreenCorner: PanelWindow {
    id: sc
    property int corner: 0
    implicitWidth: root.screenCornerR
    implicitHeight: root.screenCornerR
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "kashif-corners"   // not matched by the notch blur rule
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    Canvas {
      anchors.fill: parent
      onPaint: {
        var c = getContext("2d")
        var r = root.screenCornerR
        c.reset()
        c.fillStyle = "#000000"
        c.fillRect(0, 0, r, r)
        // Punch out a quarter circle centred on the inner corner.
        c.globalCompositeOperation = "destination-out"
        c.beginPath()
        c.arc(sc.corner % 2 === 0 ? r : 0, sc.corner < 2 ? r : 0, r, 0, 2 * Math.PI)
        c.fill()
      }
    }
  }

  // Invisible click-catcher shown only while the control centre is open.
  component ScrimStrip: PanelWindow {
    id: strip
    property var notchItem
    visible: notchItem.mode === "open" || notchItem.mode === "launch" || notchItem.mode === "info"
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "kashif-scrim"   // not matched by the notch blur rule
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    MouseArea {
      anchors.fill: parent
      onClicked: strip.notchItem.mode = "rest"
    }
  }

  // Text that slides open with the wide bar (width and opacity follow wideReveal).
  component WideExtra: Item {
    id: we
    property alias text: weText.text
    property real maxW: 120
    property real k: 0
    property color color: root.dim
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(weText.implicitWidth, maxW) * k
    height: weText.implicitHeight
    clip: true
    opacity: k
    Label {
      id: weText
      width: Math.min(implicitWidth, we.maxW)
      elide: Text.ElideRight
      color: we.color
      font.pixelSize: 12
      font.weight: Font.Medium
    }
  }

  component Label: Text {
    color: root.fg
    font.family: root.fontFamily
    font.features: ({ "tnum": 1 })   // tabular digits: the clock doesn't jiggle
    renderType: Text.NativeRendering
  }

  // Concave corner joining the notch to the screen's top edge.
  component Ear: Canvas {
    property bool mirrored: false
    anchors.top: parent.top
    width: root.earR
    height: root.earR
    property color fill: root.surface
    onFillChanged: requestPaint()
    onPaint: {
      var c = getContext("2d")
      var r = root.earR
      c.reset()
      c.fillStyle = fill
      c.beginPath()
      if (mirrored) { c.moveTo(0, 0); c.lineTo(0, r); c.arc(r, r, r, Math.PI, 1.5 * Math.PI, false) }
      else { c.moveTo(r, 0); c.lineTo(r, r); c.arc(0, r, r, 0, 1.5 * Math.PI, true) }
      c.closePath()
      c.fill()
    }
  }

  property bool recording: false
  property bool awake: false
  property bool night: false
  Timer { interval: 4000; running: true; repeat: true; triggeredOnStart: true; onTriggered: statusProbe.running = true }
  Timer { id: syncKeys; interval: 450; onTriggered: statusProbe.running = true }
  Process {
    id: statusProbe
    command: ["sh", "-c", "if omarchy-capture-screenrecording --status; then echo yes; else echo no; fi; if test -f ~/.local/state/omarchy/indicators/stay-awake; then echo yes; else echo no; fi; omarchy-toggle-nightlight --status"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.trim().split("\n")
        root.recording = lines[0] === "yes"
        root.awake = lines[1] === "yes"
        try { root.night = JSON.parse(lines[2]).enabled } catch (_) {}
      }
    }
  }
  component ActionKey: Rectangle {
    readonly property bool hovered: hoverArea.containsMouse
    required property string glyph
    required property string title
    required property var action
    property bool active: false
    width: 32; height: 26; radius: 13
    color: hoverArea.containsMouse ? root.hairline : "transparent"
    Accessible.name: title
    Accessible.role: Accessible.Button
    Text {
      anchors.centerIn: parent
      text: parent.glyph
      font.family: root.iconFont
      font.pixelSize: 16
      color: parent.active ? root.accent : root.fg
    }
    MouseArea {
      id: hoverArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: { if (typeof parent.action === "function") parent.action()
        else Quickshell.execDetached(parent.action)
        syncKeys.restart() }
    }
  }

  component StatusIcon: Text {
    anchors.verticalCenter: parent.verticalCenter
    font.family: root.iconFont
    font.pixelSize: 15
  }

  component BatteryPill: Row {
    spacing: 1.5
    readonly property real level: Math.max(0, root.batteryPct) / 100
    visible: root.batteryPct >= 0
    Rectangle {
      width: 25; height: 12; radius: 4
      color: root.faint
      Rectangle {
        height: parent.height
        width: Math.max(parent.radius * 2, parent.width * parent.parent.level)
        radius: parent.radius
        color: root.batteryPct <= 20 && !root.charging ? root.warn : root.charging ? root.accent : root.fg
        Behavior on width { NumberAnimation { duration: 400 } }
      }
    }
    Rectangle { width: 2; height: 5; radius: 1; color: root.faint; anchors.verticalCenter: parent.verticalCenter }
  }

  component MediaCard: Rectangle {
    id: mediaCard
    signal playerFocused()
    signal dismissed()
    // A browser can export a player without supporting MPRIS Raise.
    function playerWindow() {
      if (!p) return null
      const app = (p.desktopEntry || "").replace(/\.desktop$/, "").toLowerCase()
      const name = (p.identity || "").toLowerCase()
      const trackName = (p.trackTitle || "").trim().toLowerCase()
      let best = null
      let bestScore = 0
      for (const win of ToplevelManager.toplevels.values) {
        const id = (win.appId || "").toLowerCase()
        const matches = id && (id === app || id === name || (name && id.endsWith("." + name)))
        if (!matches) continue
        const title = (win.title || "").toLowerCase()
        const score = (id === app ? 2 : 1) + (trackName && title.includes(trackName) ? 4 : 0)
        if (score > bestScore) {
          bestScore = score
          best = win
        }
      }
      return best
    }
    readonly property var targetWindow: p && !p.canRaise ? playerWindow() : null
    readonly property bool chromePlayer: !!p && (p.desktopEntry === "google-chrome" || p.identity === "Chrome")
    Process {
      id: focusTab
      property var fallbackWindow
      onExited: function(code) {
        if (code !== 0 && fallbackWindow) fallbackWindow.activate()
        fallbackWindow = null
      }
    }
    function focusPlayer() {
      if (chromePlayer) {
        if (focusTab.running) return
        focusTab.fallbackWindow = playerWindow()
        focusTab.command = [root.home + "/.config/omarchy/plugins/kashif.notch/music-tab.py",
                            "focus", p.trackTitle || "", p.trackArtist || ""]
        focusTab.running = true
      } else if (p?.canRaise) p.raise()
      else if (targetWindow) targetWindow.activate()
      else return
      playerFocused()
    }
    readonly property string hint: {
      if (!visible || !p) return ""
      if (closeMusic.containsMouse) return closeMusic.Accessible.name
      if (seekMouse.containsMouse) return "Seek"
      for (var i = 0; i < playbackButtons.count; i++) {
        var key = playbackButtons.itemAt(i)
        if (key && key.hovered) return key.Accessible.name
      }
      if (openPlayer.containsMouse) return "Go to " + (p.identity || "player")
      return musicHover.hovered ? "Now playing" : ""
    }
    HoverHandler { id: musicHover }
    readonly property var p: root.player
    width: 536; height: 60; radius: 14
    color: root.card
    border.color: root.hairline
    readonly property real duration: p && p.length > 0 ? p.length : 0
    property real elapsed: 0
    function updateTime() { elapsed = p && p.positionSupported ? Math.max(0, p.position) : 0 }
    onVisibleChanged: if (visible) updateTime()
    onPChanged: updateTime()
    Timer {
      interval: 300
      running: mediaCard.visible && !!mediaCard.p
      repeat: true
      onTriggered: mediaCard.updateTime()
    }
    Label {
      anchors.centerIn: parent
      visible: !mediaCard.p
      text: "Nothing playing"
      color: root.dim
      font.pixelSize: 13
    }
    Item {
      anchors.fill: parent
      visible: !!mediaCard.p
      MouseArea {
        id: openPlayer
        width: 356
        height: parent.height
        enabled: mediaCard.chromePlayer || !!mediaCard.p?.canRaise || !!mediaCard.targetWindow
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: "Go to " + (mediaCard.p?.identity || "player")
        onClicked: mediaCard.focusPlayer()
      }
      Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 28; height: 28; radius: 14
        color: closeMusic.containsMouse ? "#e05252" : root.withAlpha(root.fg, 0.17)
        Repeater {
          model: 2
          Rectangle {
            anchors.centerIn: parent
            width: 13; height: 2; radius: 1
            rotation: index === 0 ? 45 : -45
            color: closeMusic.containsMouse ? "white" : root.fg
          }
        }
        MouseArea {
          id: closeMusic
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          Accessible.role: Accessible.Button
          Accessible.name: mediaCard.p?.isPlaying && mediaCard.p.canPause ? "Pause and dismiss" : "Dismiss"
          onClicked: {
            const current = mediaCard.p
            if (!current) return
            root.mediaDismissed = true
            if (current.isPlaying) root.hiddenPlayer = current
            if (current.isPlaying && current.canPause) current.pause()
            mediaCard.dismissed()
          }
        }
      }
      Image {
        x: 9; y: 9; width: 42; height: 42
        source: mediaCard.p?.trackArtUrl || ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize: Qt.size(84,84)
      }
      Label {
        x: 61; y: 7; width: 292; elide: Text.ElideRight
        text: mediaCard.p?.trackTitle || mediaCard.p?.identity || ""
        textFormat: Text.PlainText
        font.pixelSize: 13; font.bold: true
      }
      Label {
        x: 61; y: 25; width: 292; elide: Text.ElideRight
        text: mediaCard.p?.trackArtist || ""
        textFormat: Text.PlainText
        color: root.dim; font.pixelSize: 11
      }
      Rectangle {
        id: track
        x: 61; y: 46; width: 292; height: 4; radius: 2
        visible: mediaCard.duration > 0 && !!mediaCard.p?.positionSupported
        color: root.faint
        Rectangle {
          width: track.width * root.clamp01(mediaCard.elapsed / Math.max(1,mediaCard.duration))
          height: 4; radius: 2; color: root.accent
        }
        MouseArea {
          anchors.fill: parent
          id: seekMouse
          hoverEnabled: true
          anchors.topMargin: -6; anchors.bottomMargin: -6
          enabled: !!mediaCard.p?.canSeek
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            mediaCard.p.position = mediaCard.duration * root.clamp01(mouse.x / width)
            mediaCard.updateTime()
          }
        }
      }
      Row {
        anchors.right: parent.right; anchors.rightMargin: 46
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        Repeater {
          id: playbackButtons
          model: 3
          delegate: Rectangle {
            required property int index
            readonly property bool hovered: button.containsMouse
            width: 38; height: 38; radius: 19
            enabled: !!mediaCard.p && (index === 0 ? mediaCard.p.canGoPrevious
              : index === 2 ? mediaCard.p.canGoNext : root.playing ? mediaCard.p.canPause : mediaCard.p.canPlay)
            opacity: enabled ? 1 : 0.35
            color: index === 1 ? root.accent : button.containsMouse ? root.cardHover : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: index === 0 ? "Previous" : index === 2 ? "Next" : root.playing ? "Pause" : "Play"
            Text {
              anchors.centerIn: parent
              font.family: root.iconFont; font.pixelSize: 21
              text: index === 0 ? "󰒮" : index === 2 ? "󰒭" : root.playing ? "󰏤" : "󰐊"
              color: index === 1 ? root.themeBg : root.fg
            }
            MouseArea {
              id: button
              anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (index === 0) mediaCard.p.previous()
                else if (index === 2) mediaCard.p.next()
                else mediaCard.p.togglePlaying()
              }
            }
          }
        }
      }
    }
  }
}
