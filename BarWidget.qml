import Quickshell
import Quickshell.Io
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  readonly property string pluginId: "io.github.pansiluchethiya.wallhub"
  moduleName: root.pluginId

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string home: Quickshell.env("HOME") || ""
  property string script: decodeURIComponent(String(Qt.resolvedUrl("wallpaper-engine.sh")).replace(/^file:\/\//, ""))
  property string currentFile: ""
  property bool paused: false
  property int nextInSec: -1
  // Live player state from the QML service (distinct from the engine's
  // manual rotation pause above): the video decoder freezes on battery /
  // idle while rotation itself keeps going.
  property bool systemPaused: false
  property string pauseReason: ""
  property bool menuOpen: false

  function close() { menuOpen = false }

  function shortName() {
    if (!currentFile) return strings.t("Wallpaper")
    var base = String(currentFile).split("/").pop()
    base = base.replace(/\.[^/.]+$/, "").replace(/[-_]+/g, " ")
    if (base.length > 18) base = base.substring(0, 17) + "…"
    return base
  }

  function pauseReasonLabel() {
    if (pauseReason === "battery") return strings.t("on battery")
    if (pauseReason === "idle") return strings.t("idle")
    if (pauseReason === "battery+idle") return strings.t("battery, idle")
    return strings.t("auto-paused")
  }

  function tooltip() {
    var parts = ["WallHub"]
    var n = shortName()
    if (currentFile) parts.push(n + (paused ? " " + strings.t("(paused)") : ""))
    if (systemPaused) parts.push(strings.t("video paused — ") + pauseReasonLabel())
    if (!paused && nextInSec >= 0) {
      var m = Math.floor(nextInSec / 60)
      var s = nextInSec % 60
      parts.push(strings.t("next in ") + m + "m " + s + "s")
    }
    parts.push(strings.t("click: gallery · right: menu · middle: pause"))
    return parts.join("\n")
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (!playerProc.running) playerProc.running = true
  }

  function summon(payload) {
    var p = payload && payload !== "" ? payload : "{}"
    menuOpen = false
    if (root.bar) {
      root.bar.run("omarchy-shell shell summon " + root.pluginId + " '" + p + "'")
    } else {
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", root.pluginId, p])
    }
  }

  function engineCommand(name) {
    menuOpen = false
    Quickshell.execDetached(["omarchy-shell", "-q", root.pluginId, name])
    Qt.callLater(root.refresh)
  }

  function openConfig() {
    menuOpen = false
    Quickshell.execDetached(["xdg-open", root.home + "/.config/omarchy/wallhub.json"])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // WallHub: stacked images (Nerd Font md image-multiple U+F02F9,
    // written as its UTF-16 surrogate pair), matching the panel's mark.
    text: "\udb80\udef9"
    slotSize: Style.bar.statusSlot
    active: root.paused || root.systemPaused || root.menuOpen
    tooltipText: root.tooltip()
    onPressed: function(btn) {
      if (btn === Qt.RightButton) {
        root.menuOpen = !root.menuOpen
      } else if (btn === Qt.MiddleButton) {
        root.engineCommand("toggle")
      } else {
        root.summon("{}")
      }
    }
  }

  PopupCard {
    id: menuPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.menuOpen
    onVisibleChanged: if (!visible) root.menuOpen = false
    contentWidth: menuPopup.fittedContentWidth(Style.space(270))
    contentHeight: menuPopup.fittedContentHeight(menuCol.implicitHeight)

    Column {
      id: menuCol
      anchors.fill: parent
      spacing: Style.space(4)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "WALLHUB"
        color: Qt.darker((root.bar ? root.bar.foreground : "#f6f6f6"), 1.35)
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.4
        bottomPadding: Style.space(4)
      }

      Button {
        width: parent.width
        leftAlign: true
        text: strings.t("Open gallery")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.summon("{}")
      }

      Button {
        width: parent.width
        leftAlign: true
        text: strings.t("Settings")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.summon("{\"page\":\"settings\"}")
      }

      PanelSeparator { foreground: root.bar ? root.bar.foreground : (root.bar ? root.bar.foreground : "#f6f6f6") }

      Button {
        width: parent.width
        leftAlign: true
        text: strings.t("Next wallpaper")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.engineCommand("next")
      }

      Button {
        width: parent.width
        leftAlign: true
        text: strings.t("Previous wallpaper")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.engineCommand("prev")
      }

      Button {
        width: parent.width
        leftAlign: true
        text: root.paused ? strings.t("Resume rotation") : strings.t("Pause rotation")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.engineCommand("toggle")
      }

      PanelSeparator { foreground: root.bar ? root.bar.foreground : (root.bar ? root.bar.foreground : "#f6f6f6") }

      Button {
        width: parent.width
        leftAlign: true
        text: strings.t("Open settings file")
        foreground: (root.bar ? root.bar.foreground : "#f6f6f6")
        horizontalPadding: Style.spacing.panelGap
        verticalPadding: Style.spacing.controlPaddingY
        fontSize: Style.font.body
        onClicked: root.openConfig()
      }
    }
  }

  Process {
    id: statusProc
    command: ["timeout", "10", root.script, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(String(text || "{}"))
          root.currentFile = d.file || ""
          root.paused = d.paused === true
          root.nextInSec = (d.nextInSec !== undefined) ? d.nextInSec : -1
        } catch (e) {
          // keep last known values on parse failure
        }
      }
    }
  }

  // Player state comes from the QML service IPC (not the bash engine),
  // which is the only place that knows whether the decoder is currently
  // frozen by a battery/idle condition and why.
  Process {
    id: playerProc
    command: ["omarchy-shell", "-q", root.pluginId, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(String(text || "{}"))
          root.systemPaused = d.systemPaused === true
          root.pauseReason = d.pauseReason || ""
        } catch (e) {
          // keep last known values on parse failure (e.g. service not loaded)
        }
      }
    }
  }

  Timer {
    interval: 30000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: root.refresh()
}
