import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Read-only preview of pending package updates. Checking never touches the
// system package DB (see check.sh); installing is left to `omarchy update`,
// which the "Update now" button launches the same way omarchy.system-update does.
Panel {
  id: root
  moduleName: "rwietl.updates"
  ipcTarget: "rwietl.updates"
  // manageIpc: false so this panel owns the single IpcHandler and can add refresh().
  manageIpc: false

  property var packages: []
  property var rowsModel: []
  property var errors: []
  property bool checking: false
  property bool forceNext: false
  property real lastChecked: 0
  property real now: Date.now()
  property int selectedIndex: 0
  property bool cursorActive: false

  readonly property int total: packages.length
  readonly property int omarchyCount: Model.count(packages, "omarchy")
  readonly property int restartCount: Model.count(packages, "restart")
  readonly property bool hideWhenCurrent: setting("hideWhenCurrent", false) === true
  readonly property int intervalMinutes: Math.max(10, Number(setting("intervalMinutes", 60)))
  readonly property string scriptPath: {
    var url = String(Qt.resolvedUrl("check.sh"))
    return decodeURIComponent(url.indexOf("file://") === 0 ? url.slice(7) : url)
  }
  readonly property color dim: Qt.darker(root.bar.foreground, 1.5)
  readonly property color hoverFill: Style.hoverFillFor(root.bar.foreground, Color.accent)
  readonly property color selectedFill: Style.selectedFillFor(root.bar.foreground, Color.accent)

  readonly property string heroMeta: {
    if (checking && lastChecked === 0) return "Checking…"
    if (errors.length > 0 && total === 0) return errors[0]
    var when = checking ? "checking…" : "checked " + Model.ago(lastChecked, now)
    if (total === 0) return "Up to date · " + when
    return total + (total === 1 ? " package" : " packages") + " · " + when
  }

  function refresh(force) {
    if (checkProc.running) {
      if (force) forceNext = true
      return
    }
    checking = true
    checkProc.command = force ? [scriptPath, "--force"] : [scriptPath]
    checkProc.running = true
  }

  function apply(raw) {
    var parsed = Model.parse(raw)
    errors = parsed.errors
    // A failed check (mirrors unreachable, offline) keeps the last good list.
    if (parsed.errors.length > 0 && parsed.packages.length === 0 && packages.length > 0) return
    packages = parsed.packages
    rowsModel = Model.rows(parsed.packages)
    lastChecked = Date.now()
    now = lastChecked
    selectedIndex = Math.min(selectedIndex, Math.max(0, rowsModel.length - 1))
  }

  function runUpdate() {
    close()
    if (root.bar) root.bar.run("omarchy-launch-floating-terminal-with-presentation omarchy-update")
  }

  function moveCursor(delta) {
    if (rowsModel.length === 0) return
    if (!cursorActive) { cursorActive = true; return }
    selectedIndex = Math.max(0, Math.min(rowsModel.length - 1, selectedIndex + delta))
    // Only keyboard moves scroll: following hover would chain-scroll under a
    // pointer resting on a half-visible row.
    list.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  ShellIpc {
    target: "rwietl.updates"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    // Every bar instance (one per monitor) re-checks; check.sh shares the result.
    function refresh(): void { root.refreshAll() }
  }

  function forceRefresh() { refresh(true) }

  function refreshAll() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i].forceRefresh === "function") items[i].forceRefresh()
    }
  }

  onOpenedChanged: {
    if (!opened) return
    cursorActive = false
    selectedIndex = 0
    now = Date.now()
    // Quietly re-check on open when the list is a few minutes old.
    if (now - lastChecked > 5 * 60 * 1000) refresh(true)
  }

  Process {
    id: checkProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.apply(text) }
    onExited: {
      root.checking = false
      if (root.forceNext) {
        root.forceNext = false
        root.refresh(true)
      }
    }
  }

  Timer {
    interval: root.intervalMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh(false)
  }

  // Keeps "checked N min ago" honest while the panel is open.
  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.now = Date.now()
  }

  visible: !(hideWhenCurrent && total === 0 && errors.length === 0)
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: visible ? button.implicitHeight : 0

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: ""
    onPressed: function(b) {
      if (b === Qt.RightButton) root.refresh(true)
      else root.toggle()
    }

    iconComponent: Item {
      Text {
        id: glyph
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "󰚰"
        color: root.bar.foreground
        opacity: root.total === 0 ? 0.55 : 1.0
        font.family: root.bar.fontFamily
        font.pixelSize: Style.bar.iconFont

        RotationAnimation on rotation {
          running: root.checking && root.total === 0 && !Style.reduceMotion
          from: 0; to: 360; duration: 1200; loops: Animation.Infinite
          onRunningChanged: if (!running) glyph.rotation = 0
        }
      }

      // Count badge, tucked into the glyph's top-right corner.
      Rectangle {
        visible: root.total > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -Style.space(4)
        anchors.topMargin: -Style.space(3)
        height: badge.implicitHeight + Style.space(1)
        width: Math.max(height, badge.implicitWidth + Style.space(5))
        radius: height / 2
        color: root.omarchyCount > 0 ? Color.accent : root.bar.foreground

        Text {
          id: badge
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Model.badgeText(root.total)
          color: Color.background
          font.family: root.bar.fontFamily
          font.pixelSize: Math.round(Style.font.caption * 0.85)
          font.bold: true
        }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: if (root.total > 0) root.runUpdate()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (text === "r") root.refresh(true)
        else if (text === "u" && root.total > 0) root.runUpdate()
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        PanelHero {
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          title: "Updates"
          meta: root.heroMeta
          iconComponent: Text {
            textFormat: Text.PlainText
            text: root.total > 0 ? "󰚰" : "󰄬"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
          }
        }

        // Heads-up rows: Omarchy itself, and what will want a reboot/relogin.
        Column {
          visible: root.omarchyCount > 0 || root.restartCount > 0 || root.errors.length > 0
          width: parent.width
          spacing: Style.space(4)

          Note {
            visible: root.omarchyCount > 0
            icon: "󰣇"
            text: "New Omarchy release is waiting"
            emphasized: true
          }
          Note {
            visible: root.restartCount > 0
            icon: "󰜉"
            text: root.restartCount + (root.restartCount === 1 ? " package wants" : " packages want") + " a reboot or relogin afterwards"
          }
          Repeater {
            model: root.errors
            Note {
              required property var modelData
              icon: "󰀦"
              text: String(modelData)
              color: root.bar.urgent
            }
          }
        }

        PanelSeparator {
          visible: root.total > 0
          foreground: root.bar.foreground
        }

        ListView {
          id: list
          visible: root.total > 0
          width: parent.width
          height: visible ? Math.min(contentHeight, Style.space(380)) : 0
          spacing: Style.space(2)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: root.rowsModel

          delegate: Column {
            required property var modelData
            required property int index

            width: ListView.view.width
            spacing: Style.space(6)
            topPadding: index > 0 && modelData.sectionTitle !== "" ? Style.space(10) : 0

            PanelSectionHeader {
              visible: modelData.sectionTitle !== ""
              height: visible ? implicitHeight : 0
              text: modelData.sectionTitle
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            PackageRow {
              width: parent.width
              pkg: modelData.pkg
              rowIndex: index
            }
          }
        }

        PanelSeparator {
          foreground: root.bar.foreground
        }

        Row {
          id: actions
          width: parent.width
          spacing: Style.space(6)
          readonly property real cellWidth: (width - spacing) / 2

          Button {
            width: actions.cellWidth
            iconText: "󰑐"
            iconSpinning: root.checking
            text: root.checking ? "Checking" : "Check now"
            tooltipText: "Re-check mirrors and AUR (r)"
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            bordered: true
            enabled: !root.checking
            onClicked: root.refresh(true)
          }

          Button {
            width: actions.cellWidth
            iconText: "󰚰"
            text: "Update now"
            tooltipText: "Runs omarchy update in a terminal (u)"
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            bordered: true
            active: root.total > 0
            enabled: root.total > 0
            onClicked: root.runUpdate()
          }
        }
      }
    }
  }

  component Note: Row {
    property string icon: ""
    property string text: ""
    property bool emphasized: false
    property color color: emphasized ? Color.accent : root.dim

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Text {
      textFormat: Text.PlainText
      text: parent.icon
      color: parent.color
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
    Text {
      textFormat: Text.PlainText
      text: parent.text
      width: parent.width - parent.children[0].implicitWidth - parent.spacing
      color: parent.color
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: parent.emphasized
      elide: Text.ElideRight
    }
  }

  component PackageRow: CursorSurface {
    id: row
    required property var pkg
    required property int rowIndex

    hasCursor: root.cursorActive && root.selectedIndex === rowIndex
    foreground: root.bar.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: name.implicitHeight + Style.space(8)

    readonly property color versionColor: pkg.bump === "major" ? Color.accent : root.bar.foreground

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.selectedIndex = row.rowIndex
      }
    }

    Text {
      id: name
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.right: versions.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.pkg.name + (row.pkg.restart !== "" ? "  󰜉" : "")
      color: root.bar.foreground
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: row.pkg.omarchy
      elide: Text.ElideRight
    }

    Row {
      id: versions
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: row.pkg.oldVersion
        color: root.dim
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        width: Math.min(implicitWidth, Style.space(110))
        elide: Text.ElideMiddle
      }
      Text {
        textFormat: Text.PlainText
        text: "→"
        color: root.dim
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        textFormat: Text.PlainText
        text: row.pkg.newVersion
        color: row.versionColor
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: row.pkg.bump === "major" || row.pkg.bump === "minor"
        width: Math.min(implicitWidth, Style.space(110))
        elide: Text.ElideMiddle
      }
    }

    PanelToolTip {
      visible: rowMouse.containsMouse
      text: (row.pkg.source === "aur" ? "AUR" : "Repo") + " · " + row.pkg.bump + " update"
        + (row.pkg.restart === "reboot" ? " · needs a reboot" : row.pkg.restart === "relogin" ? " · needs a relogin" : "")
      fontFamily: root.bar.fontFamily
    }
  }
}
