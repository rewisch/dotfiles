import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

// Workspace overview: a grid of the focused monitor's workspaces, each a
// scaled-down replica of the screen with live window previews.
//   click window      focus it        click workspace   switch to it
//   drag window       move it         middle-click      close window
//   arrows / 1-9      pick workspace  Enter / Esc       go / dismiss
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property var monitor: ({ x: 0, y: 0, width: 1920, height: 1080, scale: 1 })
  property var clients: []
  property int activeWs: 1
  property int selected: 1
  property int count: 5

  // Drag state: the thumb being dragged, where the pointer is (overlay
  // coordinates), and which workspace it would drop on.
  property var dragThumb: null
  property point dragPos: Qt.point(0, 0)
  property int dropWs: 0

  readonly property real monW: Math.max(1, monitor.width / (monitor.scale || 1))
  readonly property real monH: Math.max(1, monitor.height / (monitor.scale || 1))
  readonly property bool rotated: monitor.transform === 1 || monitor.transform === 3
  readonly property real screenW: rotated ? monH : monW
  readonly property real screenH: rotated ? monW : monH

  readonly property color fg: Color.menu.text
  readonly property color bg: Color.menu.background
  readonly property color accent: Color.accent
  readonly property string backgroundUrl: "file://" + Quickshell.env("HOME") + "/.local/state/omarchy/current/background"

  readonly property int columns: count <= 5 ? count : Math.ceil(count / 2)
  readonly property int rows: Math.ceil(count / columns)
  readonly property real gap: Style.space(28)
  readonly property real labelH: Style.space(30)
  readonly property real tileW: {
    var availW = overlay.width * 0.88, availH = overlay.height * 0.72
    var byW = (availW - (columns - 1) * gap) / columns
    var byH = ((availH - (rows - 1) * gap) / rows - labelH) * screenW / screenH
    return Math.max(80, Math.min(byW, byH))
  }
  readonly property real tileH: tileW * screenH / screenW

  function open(payloadJson) {
    refresh()
    opened = true
    Qt.callLater(function() { keys.forceActiveFocus() })
  }

  function close() {
    opened = false
    dragThumb = null
  }

  function dismiss() {
    close()
    if (shell && typeof shell.hide === "function")
      shell.hide((manifest && manifest.id) || "rwietl.overview")
  }

  function toggle() {
    if (opened) dismiss()
    else open("{}")
  }

  function refresh() {
    if (!stateProc.running) stateProc.running = true
  }

  function parse(text) {
    var d
    try { d = JSON.parse(text) } catch (e) { return }
    var mons = d.m || []
    var m = mons.filter(function(x) { return x.focused })[0] || mons[0]
    if (!m) return
    monitor = m
    activeWs = m.activeWorkspace ? m.activeWorkspace.id : 1
    clients = (d.c || []).filter(function(c) {
      return c.mapped && !c.hidden && c.workspace && c.workspace.id > 0 && c.monitor === m.id
    })
    var maxId = Math.max(5, activeWs)
    for (var i = 0; i < clients.length; i++) maxId = Math.max(maxId, clients[i].workspace.id)
    count = Math.min(10, maxId)
    if (!dragThumb) selected = activeWs
  }

  function windowsOn(ws) {
    // Floating windows paint above tiled ones, like on screen.
    return clients.filter(function(c) { return c.workspace.id === ws })
      .sort(function(a, b) { return (a.floating ? 1 : 0) - (b.floating ? 1 : 0) })
  }

  function norm(addr) {
    var s = String(addr || "").toLowerCase()
    return s.indexOf("0x") === 0 ? s.slice(2) : s
  }

  function toplevelFor(addr) {
    var want = norm(addr)
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++)
      if (norm(list[i].address) === want) return list[i].wayland
    return null
  }

  function dispatch(lua) {
    Quickshell.execDetached(["hyprctl", "dispatch", lua])
  }

  function goWorkspace(id) {
    dispatch('hl.dsp.focus({ workspace = "' + id + '" })')
    dismiss()
  }

  function focusWindow(addr) {
    dispatch('hl.dsp.focus({ window = "address:' + addr + '" })')
    dismiss()
  }

  function moveWindow(addr, id) {
    dispatch('hl.dsp.window.move({ window = "address:' + addr + '", workspace = "' + id + '", follow = false })')
    refreshTimer.restart()
  }

  function closeWindow(addr) {
    dispatch('hl.dsp.window.close({ window = "address:' + addr + '" })')
    refreshTimer.restart()
  }

  function tileAt(item, x, y) {
    var p = item.mapToItem(grid, x, y)
    var t = grid.childAt(p.x, p.y)
    return t && t.wsId ? t.wsId : 0
  }

  Process {
    id: stateProc
    command: ["sh", "-c", "printf '{\"m\":'; hyprctl monitors -j; printf ',\"c\":'; hyprctl clients -j; printf '}'"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parse(text) }
  }

  Timer { id: refreshTimer; interval: 200; onTriggered: root.refresh() }

  OverlayWindow {
    id: overlay
    shown: root.opened
    WlrLayershell.namespace: "rwietl-overview"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.55)
      opacity: root.opened ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: function(event) {
        var n = root.count
        if (event.key === Qt.Key_Escape) root.dismiss()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.goWorkspace(root.selected)
        else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) root.selected = (root.selected - 2 + n) % n + 1
        else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab) root.selected = root.selected % n + 1
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) root.selected = Math.max(1, root.selected - root.columns)
        else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) root.selected = Math.min(n, root.selected + root.columns)
        else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) root.goWorkspace(event.key - Qt.Key_0)
        else if (event.key === Qt.Key_0) root.goWorkspace(10)
        else return
        event.accepted = true
      }
    }

    Grid {
      id: grid
      anchors.centerIn: parent
      anchors.verticalCenterOffset: -Style.space(10)
      columns: root.columns
      columnSpacing: root.gap
      rowSpacing: root.gap

      Repeater {
        model: root.count

        Item {
          id: tile
          required property int index
          readonly property int wsId: index + 1
          readonly property bool isActive: wsId === root.activeWs
          readonly property bool isSelected: wsId === root.selected
          readonly property bool isDrop: root.dragThumb !== null && root.dropWs === wsId
          readonly property var wins: root.windowsOn(wsId)

          width: root.tileW
          height: root.tileH + root.labelH

          opacity: root.opened ? 1 : 0
          scale: root.opened ? 1 : 0.86
          Behavior on opacity { NumberAnimation { duration: Style.duration(160 + tile.index * 30) } }
          Behavior on scale { NumberAnimation { duration: Style.duration(260 + tile.index * 30); easing.type: Easing.OutBack } }

          Rectangle {
            id: frame
            width: root.tileW
            height: root.tileH
            radius: Math.max(6, Style.cornerRadius)
            color: root.bg
            clip: true
            border.width: tile.isSelected || tile.isDrop ? 3 : (tile.isActive ? 2 : 1)
            border.color: tile.isSelected || tile.isDrop ? root.accent
              : tile.isActive ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.55)
              : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.15)
            scale: tile.isSelected && !root.dragThumb ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

            Image {
              anchors.fill: parent
              anchors.margins: frame.border.width
              source: root.opened ? root.backgroundUrl : ""
              sourceSize.width: 640
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              opacity: 0.55
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              onEntered: if (!root.dragThumb) root.selected = tile.wsId
              onClicked: root.goWorkspace(tile.wsId)
            }

            Repeater {
              model: tile.wins

              Item {
                id: thumb
                required property var modelData
                readonly property string addr: modelData.address
                readonly property real s: frame.width / root.screenW
                readonly property bool dragging: root.dragThumb === thumb
                readonly property var source: root.opened ? root.toplevelFor(addr) : null

                x: (modelData.at[0] - root.monitor.x) * s
                y: (modelData.at[1] - root.monitor.y) * s
                width: Math.max(8, modelData.size[0] * s)
                height: Math.max(8, modelData.size[1] * s)
                opacity: dragging ? 0.3 : 1

                Rectangle {
                  anchors.fill: parent
                  radius: Math.max(3, Style.cornerRadius * thumb.s)
                  color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.9)
                  border.width: mouse.containsMouse ? 2 : 1
                  border.color: mouse.containsMouse ? root.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.2)
                  clip: true

                  ScreencopyView {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 1
                    captureSource: thumb.source
                    live: true
                    paintCursor: false
                  }

                  Text {
                    anchors.centerIn: parent
                    width: parent.width - 8
                    visible: !preview.hasContent
                    text: thumb.modelData.class || thumb.modelData.title || "?"
                    color: root.fg
                    opacity: 0.7
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Math.min(Style.font.body, parent.height / 4))
                  }
                }

                MouseArea {
                  id: mouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                  cursorShape: root.dragThumb ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                  property point pressPos
                  property bool moved: false

                  onEntered: if (!root.dragThumb) root.selected = tile.wsId
                  onPressed: function(m) { pressPos = Qt.point(m.x, m.y); moved = false }
                  onPositionChanged: function(m) {
                    if (!pressed || !(pressedButtons & Qt.LeftButton)) return
                    if (!moved && Math.abs(m.x - pressPos.x) + Math.abs(m.y - pressPos.y) > 8) {
                      moved = true
                      root.dragThumb = thumb
                    }
                    if (moved) {
                      root.dragPos = mapToItem(overlay.contentItem, m.x, m.y)
                      root.dropWs = root.tileAt(mouse, m.x, m.y)
                    }
                  }
                  onReleased: function(m) {
                    if (!moved) return
                    var target = root.tileAt(mouse, m.x, m.y)
                    root.dragThumb = null
                    root.dropWs = 0
                    if (target > 0 && target !== tile.wsId) root.moveWindow(thumb.addr, target)
                  }
                  onClicked: function(m) {
                    if (moved) return
                    if (m.button === Qt.MiddleButton) root.closeWindow(thumb.addr)
                    else root.focusWindow(thumb.addr)
                  }
                }
              }
            }
          }

          Row {
            anchors.top: frame.bottom
            anchors.topMargin: Style.space(8)
            anchors.horizontalCenter: frame.horizontalCenter
            spacing: Style.space(8)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(7)
              height: width
              radius: width / 2
              color: root.accent
              visible: tile.isActive
            }

            Text {
              text: tile.wsId
              color: root.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: tile.isActive || tile.isSelected
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: tile.wins.length === 0 ? "empty" : tile.wins.length + (tile.wins.length === 1 ? " window" : " windows")
              color: root.fg
              opacity: 0.5
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }

    // The thumb being dragged, drawn above everything so it can leave its tile.
    Rectangle {
      visible: root.dragThumb !== null
      width: root.dragThumb ? root.dragThumb.width : 0
      height: root.dragThumb ? root.dragThumb.height : 0
      x: root.dragPos.x - width / 2
      y: root.dragPos.y - height / 2
      radius: Math.max(3, Style.cornerRadius / 2)
      color: root.bg
      border.width: 2
      border.color: root.accent
      clip: true
      opacity: 0.92
      z: 100

      ScreencopyView {
        anchors.fill: parent
        anchors.margins: 2
        captureSource: root.dragThumb ? root.dragThumb.source : null
        live: true
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(28)
      text: "click to focus  ·  drag to move  ·  middle-click to close  ·  ←→ 1-9 Enter  ·  Esc"
      color: root.fg
      opacity: root.opened ? 0.45 : 0
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      Behavior on opacity { NumberAnimation { duration: Style.duration(300) } }
    }
  }
}
