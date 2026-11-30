import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Live download and upload rate of the interface carrying the default route.
// The rates come from the kernel's byte counters in /proc/net/dev, read every
// two seconds while the bar is showing; nothing is sent over the network.
// Addresses and the Wi-Fi name are looked up only when the card opens.
BarWidget {
  id: root
  moduleName: "rwietl.netspeed"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  function close() { popupOpen = false }

  // Bytes per second, and the counters they were worked out from.
  property string iface: ""
  property real downRate: 0
  property real upRate: 0
  property real received: 0
  property real sent: 0
  property var history: []

  property var ipv4: []
  property var ipv6: []
  property string ssid: ""
  property int signal: -1

  property string sampledIface: ""
  property real sampledRx: -1
  property real sampledTx: -1
  property real sampledAt: 0

  readonly property int sampleInterval: 2000
  readonly property int historySize: 30
  readonly property bool online: iface !== ""
  readonly property bool wireless: signal >= 0
  readonly property real peakRate: Model.peak(history)
  readonly property bool paused: !!root.bar
    && (root.bar.sessionLocked === true || (root.bar.barHidden === true && !root.popupOpen))

  readonly property color textColor: Commons.Color.popups.text
  readonly property color dimColor: Util.alpha(Commons.Color.popups.text, 0.6)
  readonly property color accentColor: Commons.Color.accent

  function compact(rate) {
    var parts = Model.compactRate(rate)
    return (Commons.I18n.formatNumber(parts.value, parts.decimals) + parts.unit).padStart(4, " ")
  }

  function rateText(rate) {
    var parts = Model.scaled(rate)
    return strings.t("rate").arg(Commons.I18n.formatNumber(parts.value, parts.decimals)).arg(parts.unit)
  }

  function sizeText(bytes) {
    var parts = Model.scaled(bytes)
    return strings.t("size").arg(Commons.I18n.formatNumber(parts.value, parts.decimals)).arg(parts.unit)
  }

  function sample() {
    routeFile.reload()
    devFile.reload()
    var name = Model.defaultIface(routeFile.text())
    if (name === "") {
      route6File.reload()
      name = Model.defaultIface6(route6File.text())
    }
    var counters = name !== "" ? Model.parseDev(devFile.text())[name] : undefined
    var now = Date.now()

    if (!counters) {
      iface = ""
      downRate = 0
      upRate = 0
      sampledIface = ""
      sampledRx = -1
      history = Model.pushSample(history, 0, 0, historySize)
      return
    }

    // The first sample of an interface only sets the baseline; a counter that
    // went backwards (the interface came back) starts over the same way.
    var seconds = (now - sampledAt) / 1000
    if (name === sampledIface && sampledRx >= 0 && seconds > 0
        && counters.rx >= sampledRx && counters.tx >= sampledTx) {
      downRate = (counters.rx - sampledRx) / seconds
      upRate = (counters.tx - sampledTx) / seconds
    } else if (sampledIface !== "") {
      downRate = 0
      upRate = 0
    }

    sampledIface = name
    sampledRx = counters.rx
    sampledTx = counters.tx
    sampledAt = now
    received = counters.rx
    sent = counters.tx
    iface = name
    history = Model.pushSample(history, downRate, upRate, historySize)

    if (popupOpen) refreshSignal()
  }

  function refreshSignal() {
    wirelessFile.reload()
    signal = online ? Model.wifiSignal(wirelessFile.text(), iface) : -1
  }

  // Addresses and the Wi-Fi name need `ip` and `iw`, so they are fetched only
  // for an open card. The interface name is validated and passed as its own
  // argument, never through a shell.
  function refreshDetails() {
    refreshSignal()
    if (!online || !Model.validIface(iface)) {
      ipv4 = []
      ipv6 = []
      ssid = ""
      return
    }
    if (!addressProc.running) {
      addressProc.command = ["ip", "-j", "addr", "show", "dev", iface]
      addressProc.running = true
    }
    if (!wireless) {
      ssid = ""
    } else if (!ssidProc.running) {
      ssidProc.command = ["iw", "dev", iface, "link"]
      ssidProc.running = true
    }
  }

  onPopupOpenChanged: if (popupOpen) refreshDetails()
  onIfaceChanged: if (popupOpen) refreshDetails()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // omarchy-shell rwietl.netspeed toggle, for a keybinding.
  ShellIpc {
    target: "rwietl.netspeed"

    function open(): void { root.popupOpen = true }
    function close(): void { root.popupOpen = false }
    function toggle(): void { root.popupOpen = !root.popupOpen }
  }

  FileView { id: devFile; path: "/proc/net/dev"; preload: false; blockAllReads: true; printErrors: false }
  FileView { id: routeFile; path: "/proc/net/route"; preload: false; blockAllReads: true; printErrors: false }
  FileView { id: route6File; path: "/proc/net/ipv6_route"; preload: false; blockAllReads: true; printErrors: false }
  FileView { id: wirelessFile; path: "/proc/net/wireless"; preload: false; blockAllReads: true; printErrors: false }

  Process {
    id: addressProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var found = Model.parseAddresses(text)
        root.ipv4 = found.ipv4
        root.ipv6 = found.ipv6
      }
    }
  }

  Process {
    id: ssidProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.ssid = Model.parseSsid(text)
    }
  }

  Timer {
    interval: root.sampleInterval
    running: !root.paused
    repeat: true
    triggeredOnStart: true
    onTriggered: root.sample()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // A vertical bar has no room for the rates, so it shows a glyph alone.
    text: !root.online ? "󰲛"
      : root.vertical ? "󰓢"
      : "↓ " + root.compact(root.downRate) + "  ↑ " + root.compact(root.upRate)
    dimmed: !root.online
    tooltipText: root.online ? strings.t("tooltip").arg(root.iface) : strings.t("tooltip.offline")
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      Item {
        width: parent.width
        implicitHeight: title.implicitHeight

        Label {
          id: title
          anchors.left: parent.left
          text: strings.t("title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Label {
          anchors.right: parent.right
          anchors.baseline: title.baseline
          text: !root.online ? strings.t("offline")
            : (root.wireless ? "󰖩" : "󰈀") + "  " + root.iface
          color: root.dimColor
          font.pixelSize: Style.font.bodySmall
        }
      }

      Row {
        id: rates
        width: parent.width
        spacing: Style.space(12)
        readonly property real cellWidth: (width - spacing) / 2

        RateCell {
          width: rates.cellWidth
          arrow: "↓"
          caption: strings.t("download")
          value: root.rateText(root.downRate)
          arrowColor: root.accentColor
        }
        RateCell {
          width: rates.cellWidth
          arrow: "↑"
          caption: strings.t("upload")
          value: root.rateText(root.upRate)
          arrowColor: root.dimColor
        }
      }

      // The last minute: download rises from the middle line, upload hangs
      // below it, both against the same scale.
      Column {
        width: parent.width
        spacing: Style.space(6)

        Item {
          id: graph
          width: parent.width
          height: Style.space(46)

          readonly property real scaleTop: Math.max(root.peakRate, 10000)
          readonly property real half: (height - Style.spacing.hairline) / 2
          readonly property real gap: Style.space(2)
          readonly property real barWidth: (width - gap * (root.historySize - 1)) / root.historySize

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: Style.spacing.hairline
            color: Util.alpha(root.textColor, 0.25)
          }

          Repeater {
            model: root.historySize

            Item {
              required property int index
              // Samples fill in from the trailing edge, newest last.
              readonly property var entry: root.history[index - (root.historySize - root.history.length)]
              x: index * (graph.barWidth + graph.gap)
              width: graph.barWidth
              height: graph.height

              Rectangle {
                width: parent.width
                height: entry ? Math.round(Math.min(1, entry.down / graph.scaleTop) * graph.half) : 0
                y: graph.half - height
                color: root.accentColor
              }
              Rectangle {
                width: parent.width
                height: entry ? Math.round(Math.min(1, entry.up / graph.scaleTop) * graph.half) : 0
                y: graph.height - graph.half
                color: root.dimColor
              }
            }
          }
        }

        Label {
          text: strings.t("graph.caption").arg(root.rateText(root.peakRate))
          color: root.dimColor
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(5)

        InfoRow { label: strings.t("row.interface"); value: root.iface; visible: root.online }
        InfoRow {
          label: strings.t("row.wifi")
          visible: root.wireless
          value: root.ssid !== ""
            ? strings.t("wifi.named").arg(root.ssid).arg(Commons.I18n.formatNumber(root.signal))
            : strings.t("wifi.signal").arg(Commons.I18n.formatNumber(root.signal))
        }
        InfoRow { label: strings.t("row.ipv4"); value: root.ipv4.join("\n"); visible: root.ipv4.length > 0 }
        InfoRow { label: strings.t("row.ipv6"); value: root.ipv6.join("\n"); visible: root.ipv6.length > 0 }
        InfoRow { label: strings.t("row.received"); value: root.sizeText(root.received); visible: root.online }
        InfoRow { label: strings.t("row.sent"); value: root.sizeText(root.sent); visible: root.online }
      }
    }
  }

  // Every string in the card goes through here, so interface names, addresses
  // and the Wi-Fi name are never read as rich text.
  component Label: Text {
    textFormat: Text.PlainText
    color: root.textColor
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component RateCell: Column {
    property string arrow: ""
    property string caption: ""
    property string value: ""
    property color arrowColor: root.textColor

    spacing: Style.space(2)

    Row {
      spacing: Style.space(5)
      Label { text: arrow; color: arrowColor; font.pixelSize: Style.font.bodySmall; font.bold: true }
      Label { text: caption; color: root.dimColor; font.pixelSize: Style.font.bodySmall }
    }
    Label {
      width: parent.width
      text: value
      font.pixelSize: Style.font.heading
      font.bold: true
      elide: Text.ElideRight
    }
  }

  component InfoRow: Item {
    property string label: ""
    property string value: ""

    width: parent ? parent.width : 0
    implicitHeight: visible ? Math.max(labelText.implicitHeight, valueText.implicitHeight) : 0

    Label {
      id: labelText
      anchors.left: parent.left
      text: label
      color: root.dimColor
      font.pixelSize: Style.font.bodySmall
    }
    Label {
      id: valueText
      anchors.right: parent.right
      width: parent.width - labelText.implicitWidth - Style.space(12)
      text: value
      font.pixelSize: Style.font.bodySmall
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideMiddle
    }
  }
}
