import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Rice dialog: renders every feature from `rice get` (schema + values) and
// writes changes back through `rice set`, which re-renders and applies them.
Panel {
  id: root
  moduleName: "rwietl.rice"
  ipcTarget: "rwietl.rice"

  readonly property string riceBin: Quickshell.env("HOME") + "/.local/bin/rice"
  readonly property color fg: root.bar ? root.bar.foreground : Color.foreground
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

  property bool masterOn: true
  property var features: ({})
  property var schema: []
  property var available: ({})
  property string group: "Windows"
  property var queue: []
  property string busyFeature: ""

  readonly property var groups: {
    var out = []
    for (var i = 0; i < schema.length; i++)
      if (out.indexOf(schema[i].group) < 0) out.push(schema[i].group)
    return out.length ? out : ["Windows"]
  }
  readonly property var groupFeatures: schema.filter(function(f) { return f.group === root.group })
  readonly property int activeCount: {
    var n = 0
    for (var k in features) if (features[k].on) n++
    return n
  }

  function val(fid, key) {
    var f = features[fid]
    return f ? f[key] : undefined
  }

  // Optimistic local update, then queue the write. Writes run one at a time
  // (rice does read-modify-write on its JSON) and repeated writes to the same
  // key collapse to the latest value.
  function setValue(fid, key, value) {
    var next = Object.assign({}, features)
    next[fid] = Object.assign({}, next[fid])
    next[fid][key] = value
    features = next
    enqueue(["set", fid + "." + key, String(value)])
  }

  function setMaster(on) {
    masterOn = on
    enqueue(["set", "enabled", on ? "on" : "off"])
  }

  function enqueue(args) {
    queue = queue.filter(function(q) { return q[1] !== args[1] }).concat([args])
    pump()
  }

  function pump() {
    if (setProc.running || queue.length === 0) return
    var next = queue[0]
    queue = queue.slice(1)
    busyFeature = next[1].split(".")[0]
    setProc.command = [root.riceBin].concat(next)
    setProc.running = true
  }

  function refresh() {
    if (!getProc.running) getProc.running = true
  }

  function load(text) {
    try {
      var d = JSON.parse(text)
      // Skip a stale snapshot while local writes are still pending.
      if (setProc.running || queue.length > 0) return
      masterOn = d.enabled
      features = d.features
      schema = d.schema
      available = d.available || {}
    } catch (e) {
      console.warn("rwietl.rice: bad rice get output", e)
    }
  }

  function unavailableNote(fid) {
    if (available[fid] === false) {
      if (fid === "visualizer") return "cava gets installed when you turn this on"
      if (fid === "bar" || fid === "lock") return "needs its plugin clone (missing)"
      return "needs a missing tool"
    }
    return ""
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) refresh()
  Component.onCompleted: refresh()

  Process {
    id: getProc
    command: [root.riceBin, "get"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    onExited: {
      root.busyFeature = ""
      if (root.queue.length > 0) root.pump()
      else root.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰸌"
    tooltipText: "Rice"
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (dx === 0) return
        var i = root.groups.indexOf(root.group)
        root.group = root.groups[(i + dx + root.groups.length) % root.groups.length]
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        PanelHero {
          width: parent.width
          title: "Rice"
          meta: root.masterOn ? (root.activeCount + " effects on") : "Everything off"
          foreground: root.fg
          fontFamily: root.font
          iconOpacity: root.masterOn ? 1.0 : 0.5
          iconComponent: Component {
            Text {
              text: "󰸌"
              color: root.fg
              font.family: root.font
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            ToggleSwitch {
              checked: root.masterOn
              foreground: root.fg
              onToggled: root.setMaster(!root.masterOn)
            }
          }
        }

        ButtonGroup {
          width: parent.width
          options: root.groups
          value: root.group
          foreground: root.fg
          fontFamily: root.font
          fontSize: Style.font.bodySmall
          focusable: false
          onChanged: function(v) { root.group = v }
        }

        PanelSeparator { foreground: root.fg }

        Flickable {
          id: flick
          width: parent.width
          height: Math.min(featureColumn.implicitHeight, Style.space(560))
          contentHeight: featureColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: featureColumn
            width: flick.width - (flick.contentHeight > flick.height ? Style.space(10) : 0)
            spacing: Style.space(8)
            opacity: root.masterOn ? 1.0 : 0.45

            Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }

            Repeater {
              model: root.groupFeatures

              Column {
                id: block
                required property var modelData
                readonly property string fid: modelData.id
                readonly property bool isOn: root.val(fid, "on") === true
                width: featureColumn.width
                spacing: Style.space(6)

                Toggle {
                  width: parent.width
                  label: block.modelData.icon + "  " + block.modelData.label
                  description: {
                    var note = root.unavailableNote(block.fid)
                    var busy = root.busyFeature === block.fid ? "Applying… " : ""
                    return busy + block.modelData.description + (note ? " — " + note : "")
                  }
                  checked: block.isOn
                  foreground: root.fg
                  fontFamily: root.font
                  onClicked: root.setValue(block.fid, "on", !block.isOn)
                }

                Column {
                  visible: block.isOn && block.modelData.params.length + (block.modelData.actions || []).length > 0
                  width: parent.width - Style.space(24)
                  x: Style.space(16)
                  spacing: Style.space(4)
                  bottomPadding: Style.space(6)

                  Repeater {
                    model: block.modelData.params

                    Loader {
                      id: paramLoader
                      required property var modelData
                      width: parent.width
                      readonly property var param: modelData
                      sourceComponent: param.type === "int" ? intParam
                        : param.type === "bool" ? boolParam
                        : param.type === "choice" ? choiceParam : null

                      Component {
                        id: intParam
                        Row {
                          spacing: Style.space(8)
                          ParamLabel { text: paramLoader.param.label; width: Style.space(130) }
                          PanelSlider {
                            id: slider
                            bar: root.bar
                            width: parent.width - Style.space(130) - Style.space(44) - parent.spacing * 2
                            anchors.verticalCenter: parent.verticalCenter
                            minimum: paramLoader.param.min
                            maximum: paramLoader.param.max
                            step: 1
                            integer: true
                            value: root.val(block.fid, paramLoader.param.key) || 0
                            onReleased: function(v) { root.setValue(block.fid, paramLoader.param.key, Math.round(v)) }
                          }
                          ParamLabel {
                            text: Math.round(slider.liveValue)
                            width: Style.space(44)
                            horizontalAlignment: Text.AlignRight
                            opacity: 1
                          }
                        }
                      }

                      Component {
                        id: boolParam
                        Item {
                          implicitHeight: sw.implicitHeight
                          ParamLabel { text: paramLoader.param.label; anchors.verticalCenter: parent.verticalCenter }
                          ToggleSwitch {
                            id: sw
                            anchors.right: parent.right
                            checked: root.val(block.fid, paramLoader.param.key) === true
                            foreground: root.fg
                            onToggled: root.setValue(block.fid, paramLoader.param.key, !checked)
                          }
                        }
                      }

                      Component {
                        id: choiceParam
                        Column {
                          spacing: Style.space(4)
                          ParamLabel { text: paramLoader.param.label }
                          ButtonGroup {
                            options: paramLoader.param.choices
                            value: root.val(block.fid, paramLoader.param.key) || ""
                            foreground: root.fg
                            fontFamily: root.font
                            fontSize: Style.font.caption
                            spacing: Style.space(4)
                            focusable: false
                            onChanged: function(v) { root.setValue(block.fid, paramLoader.param.key, v) }
                          }
                        }
                      }
                    }
                  }

                  Row {
                    spacing: Style.space(6)
                    visible: (block.modelData.actions || []).length > 0
                    Repeater {
                      model: block.modelData.actions || []
                      Button {
                        required property var modelData
                        text: modelData.label
                        foreground: root.fg
                        fontFamily: root.font
                        fontSize: Style.font.bodySmall
                        bordered: true
                        onClicked: root.enqueue(["action", block.fid, modelData.id])
                      }
                    }
                  }
                }
              }
            }
          }
        }

        PanelSeparator { foreground: root.fg }

        Item {
          width: parent.width
          implicitHeight: resetButton.implicitHeight

          ParamLabel {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: setProc.running ? "Applying…" : "SUPER+ALT+R · rice --help"
          }

          Button {
            id: resetButton
            anchors.right: parent.right
            text: "Reset to defaults"
            iconText: "󰑓"
            foreground: root.fg
            fontFamily: root.font
            fontSize: Style.font.bodySmall
            bordered: true
            onClicked: { root.queue = []; root.enqueue(["reset", "all"]) }
          }
        }
      }
    }
  }

  component ParamLabel: Text {
    textFormat: Text.PlainText
    color: root.fg
    opacity: 0.7
    font.family: root.font
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
  }
}
