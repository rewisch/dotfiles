import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Course progress. All state comes from <course>/.course.json, which the
// lesson-tracker daemon rewrites as a video plays; this panel only reads it
// and shells out to `lesson-tracker` for play/mark actions.
Panel {
  id: root
  moduleName: "rwietl.lessons"
  ipcTarget: "rwietl.lessons"
  manageIpc: false

  property var courses: []
  property real now: Date.now()
  property int selectedIndex: 0
  property bool cursorActive: false

  // Which course the widget shows. By default it follows whatever was watched
  // last; picking one by hand pins it until a *different* course gets watched.
  // The `course` setting locks the widget to one path for good.
  readonly property string lockedCourse: expandHome(String(setting("course", "")))
  property string pinnedPath: ""
  property string lastAutoPath: ""
  readonly property string coursePath: {
    if (lockedCourse !== "") return lockedCourse
    if (pinnedPath !== "" && Model.courseAt(courses, pinnedPath)) return pinnedPath
    var auto = Model.mostRecent(courses)
    return auto ? auto.path : ""
  }
  readonly property var course: Model.courseAt(courses, coursePath) || Model.parse("")
  readonly property var currentLesson: Model.currentLesson(course)
  readonly property var courseOptions: {
    var opts = []
    for (var i = 0; i < courses.length; i++) opts.push({ value: courses[i].path, label: courses[i].name })
    return opts
  }
  readonly property string label: Model.label(course)
  readonly property bool hideWhenDone: setting("hideWhenDone", false) === true
  readonly property color dim: Qt.darker(root.bar.foreground, 1.5)
  readonly property color hoverFill: Style.hoverFillFor(root.bar.foreground, Color.accent)
  readonly property color selectedFill: Style.selectedFillFor(root.bar.foreground, Color.accent)
  readonly property color track: Style.hoverFillFor(root.bar.foreground, Color.accent)

  function expandHome(p) {
    return p.indexOf("~") === 0 ? Quickshell.env("HOME") + p.slice(1) : p
  }

  function reload() {
    courses = Model.parseAll(stateFile.text())
    var auto = Model.mostRecent(courses)
    var autoPath = auto ? auto.path : ""
    // Watching another course beats a manual pick made earlier.
    if (autoPath !== lastAutoPath) {
      lastAutoPath = autoPath
      pinnedPath = ""
    }
    now = Date.now()
    selectedIndex = Math.min(selectedIndex, Math.max(0, course.lessons.length - 1))
  }

  function selectCourse(path) {
    if (lockedCourse !== "" || !Model.courseAt(courses, path)) return
    pinnedPath = path
    cursorActive = false
    selectedIndex = 0
  }

  function cycleCourse(delta) {
    if (courses.length < 2) return
    var i = Model.courseIndex(courses, coursePath)
    selectCourse(courses[(i + delta + courses.length) % courses.length].path)
  }

  function run(args) {
    if (root.bar) root.bar.run("lesson-tracker " + args)
  }

  function continueCourse() {
    close()
    run("continue '" + coursePath + "'")
  }

  function playLesson(lesson) {
    if (!lesson || !lesson.available) return
    close()
    run("play '" + lesson.id + "'")
  }

  function toggleDone(lesson) {
    if (lesson) run("mark '" + lesson.id + "' toggle")
  }

  function moveCursor(delta) {
    if (course.lessons.length === 0) return
    if (!cursorActive) {
      cursorActive = true
      var cur = currentLesson ? Model.indexOfId(course, currentLesson.id) : 0
      selectedIndex = Math.max(0, cur)
    } else {
      selectedIndex = Math.max(0, Math.min(course.lessons.length - 1, selectedIndex + delta))
    }
    list.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  ShellIpc {
    target: "rwietl.lessons"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function continue_(): void { root.continueCourse() }
    function next(): void { root.cycleCourse(1) }
    function prev(): void { root.cycleCourse(-1) }
  }

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/lesson-tracker/courses.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.reload()
    onFileChanged: reload()
  }

  onOpenedChanged: {
    if (!opened) return
    cursorActive = false
    now = Date.now()
    var cur = currentLesson ? Model.indexOfId(course, currentLesson.id) : 0
    selectedIndex = Math.max(0, cur)
    Qt.callLater(function() { list.positionViewAtIndex(selectedIndex, ListView.Center) })
  }

  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.now = Date.now()
  }

  visible: course.total > 0 && !(hideWhenDone && course.doneCount === course.total)
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: visible ? button.implicitHeight : 0

  // A text label in a padded slot, like the clock; BarIconButton is a
  // fixed-width single-glyph slot and would squash "8/28 · 7%" into it.
  readonly property real openPanelIndicatorWidth: button.labelWidth

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕧  " + root.label
    hasVisualContent: root.label !== ""
    horizontalMargin: 8.75
    verticalPadding: 8.75
    tooltipText: root.currentLesson
      ? (root.currentLesson.progress > 0 ? "Continue " : "Next: ") + root.currentLesson.title + " · middle-click to play"
      : ""
    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.continueCourse()
      else root.toggle()
    }
  }

  // Hairline of overall progress under the label, inside the slot's padding.
  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(3)
    width: button.labelWidth
    height: Math.max(1, Style.space(2))
    radius: height / 2
    color: root.track
    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * (root.course.total > 0 ? root.course.doneCount / root.course.total : 0)
      radius: parent.radius
      color: Color.accent
      Behavior on width { enabled: !Style.reduceMotion; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.cycleCourse(dx)
      }
      onActivateRequested: {
        if (root.cursorActive) root.playLesson(root.course.lessons[root.selectedIndex])
        else root.continueCourse()
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (text === "c") root.continueCourse()
        else if (text === "d" && root.cursorActive) root.toggleDone(root.course.lessons[root.selectedIndex])
        else if (text === "r") root.run("scan")
        else if (text === "[") root.cycleCourse(-1)
        else if (text === "]") root.cycleCourse(1)
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        PanelHero {
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          title: root.course.name !== "" ? root.course.name : "Lessons"
          meta: Model.heroMeta(root.course)
          iconComponent: Text {
            textFormat: Text.PlainText
            text: root.course.doneCount === root.course.total && root.course.total > 0 ? "󰄬" : "󰕧"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
          }
        }

        // One chip per course; only worth the space when there is a choice.
        ButtonGroup {
          visible: root.courses.length > 1 && root.lockedCourse === ""
          width: parent.width
          options: root.courseOptions
          value: root.coursePath
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          fontSize: Style.font.bodySmall
          focusable: false
          onChanged: function(value) { root.selectCourse(value) }
        }

        // Course-wide progress strip: one segment per lesson.
        Row {
          id: strip
          width: parent.width
          spacing: Style.space(2)
          readonly property real segW: root.course.total > 0 ? (width - spacing * (root.course.total - 1)) / root.course.total : 0

          Repeater {
            model: root.course.lessons
            Rectangle {
              required property var modelData
              width: strip.segW
              height: Style.space(5)
              radius: height / 2
              color: modelData.done ? Color.accent
                   : modelData.state === "missing" ? "transparent"
                   : root.track
              border.width: modelData.state === "missing" ? 1 : 0
              border.color: root.dim
              Rectangle {
                visible: modelData.state === "started"
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * modelData.progress
                radius: parent.radius
                color: Color.accent
                opacity: 0.7
              }
            }
          }
        }

        // Where you are, and the one-key way back into it.
        CursorSurface {
          visible: root.currentLesson !== null
          width: parent.width
          implicitHeight: continueRow.implicitHeight + Style.space(14)
          foreground: root.bar.foreground
          fill: root.selectedFill
          currentFill: root.selectedFill
          current: true
          hasCursor: continueMouse.containsMouse

          MouseArea {
            id: continueMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.continueCourse()
          }

          Row {
            id: continueRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.spacing.rowPaddingX
            anchors.rightMargin: Style.spacing.rowPaddingX
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: "󰐊"
              color: Color.accent
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.iconLarge
              anchors.verticalCenter: parent.verticalCenter
            }
            Column {
              width: parent.width - parent.spacing * 2 - parent.children[0].implicitWidth - continueHint.implicitWidth
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.currentLesson ? (root.currentLesson.progress > 0 ? "Continue " : "Start ") + root.currentLesson.title : ""
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.currentLesson
                  ? (root.currentLesson.progress > 0
                      ? Model.percent(root.currentLesson.progress) + " · " + Model.clock(root.currentLesson.position) + " of " + Model.clock(root.currentLesson.duration)
                      : "Lesson " + root.currentLesson.number + " · " + Model.duration(root.currentLesson.duration))
                  : ""
                color: root.dim
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
            Text {
              id: continueHint
              textFormat: Text.PlainText
              text: "⏎"
              color: root.dim
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        ListView {
          id: list
          width: parent.width
          height: Math.min(contentHeight, Style.space(360))
          spacing: Style.space(2)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: root.course.lessons

          delegate: LessonRow {
            required property var modelData
            required property int index
            width: ListView.view.width
            lesson: modelData
            rowIndex: index
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "⏎ play  ·  c continue  ·  d toggle done  ·  r rescan" + (root.courses.length > 1 ? "  ·  ←/→ course" : "")
          color: root.dim
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter
        }
      }
    }
  }

  component LessonRow: CursorSurface {
    id: row
    required property var lesson
    required property int rowIndex

    hasCursor: root.cursorActive && root.selectedIndex === rowIndex
    foreground: root.bar.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: title.implicitHeight + Style.space(10)

    readonly property bool isCurrent: lesson.current
    readonly property color textColor: lesson.state === "missing" ? root.dim
                                     : lesson.state === "done" ? Qt.darker(root.bar.foreground, 1.25)
                                     : root.bar.foreground

    // Started lessons carry their own progress as a fill behind the row.
    Rectangle {
      visible: row.lesson.state === "started"
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * row.lesson.progress
      radius: Style.space(3)
      color: Color.accent
      opacity: 0.12
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.selectedIndex = row.rowIndex
      }
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.toggleDone(row.lesson)
        else root.playLesson(row.lesson)
      }
    }

    Text {
      id: glyph
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(16)
      textFormat: Text.PlainText
      horizontalAlignment: Text.AlignHCenter
      text: row.lesson.state === "done" ? "󰄬"
          : row.lesson.state === "missing" ? "󰇚"
          : row.isCurrent ? "󰐊"
          : row.lesson.state === "started" ? "󰏤"
          : "󰝦"
      color: row.lesson.state === "done" || row.isCurrent ? Color.accent : row.textColor
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.icon
    }

    Text {
      id: number
      anchors.left: glyph.right
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(20)
      textFormat: Text.PlainText
      horizontalAlignment: Text.AlignRight
      text: String(row.lesson.number)
      color: root.dim
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      id: title
      anchors.left: number.right
      anchors.leftMargin: Style.space(8)
      anchors.right: meta.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.lesson.title
      color: row.textColor
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: row.isCurrent
      font.strikeout: false
      elide: Text.ElideRight
    }

    Text {
      id: meta
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Model.rowMeta(row.lesson, root.now)
      color: row.lesson.state === "started" ? Color.accent : root.dim
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
    }

    PanelToolTip {
      visible: rowMouse.containsMouse
      text: Model.rowTooltip(row.lesson, root.now)
      fontFamily: root.bar.fontFamily
    }
  }
}
