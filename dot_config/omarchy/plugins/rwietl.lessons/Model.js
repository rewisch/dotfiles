// Pure helpers for the lessons panel; free of QML so they can run under plain node.

var EMPTY = { name: "", path: "", total: 0, doneCount: 0, availableCount: 0,
              remainingSeconds: 0, current: null, lastWatched: "", lessons: [] }

// Parses ~/.local/state/lesson-tracker/courses.json (every course index in
// one file). Never throws: a missing or half-written file yields no courses.
function parseAll(raw) {
  if (!raw) return []
  var data
  try { data = JSON.parse(raw) } catch (e) { return [] }
  if (!data || !Array.isArray(data.courses)) return []
  var out = []
  for (var i = 0; i < data.courses.length; i++) {
    var c = parse(data.courses[i])
    if (c.path !== "") out.push(c)
  }
  return out
}

// The course to show when the user has not picked one: the one with the most
// recently watched lesson, else the first.
function mostRecent(courses) {
  var best = null
  for (var i = 0; i < courses.length; i++) {
    if (!best || courses[i].lastWatched > best.lastWatched) best = courses[i]
  }
  return best
}

function courseAt(courses, path) {
  for (var i = 0; i < courses.length; i++) if (courses[i].path === path) return courses[i]
  return null
}

function courseIndex(courses, path) {
  for (var i = 0; i < courses.length; i++) if (courses[i].path === path) return i
  return -1
}

// Parses one course index object (the shape of <course>/.course.json).
function parse(data) {
  var empty = EMPTY
  if (typeof data === "string") {
    try { data = JSON.parse(data) } catch (e) { return empty }
  }
  if (!data || !Array.isArray(data.lessons)) return empty
  var lessons = []
  for (var i = 0; i < data.lessons.length; i++) {
    var l = data.lessons[i]
    lessons.push({
      id: String(l.id || ""),
      title: String(l.title || l.id || ""),
      number: i + 1,
      available: l.available === true,
      duration: Number(l.duration) || 0,
      position: Number(l.position) || 0,
      progress: Math.max(0, Math.min(1, Number(l.progress) || 0)),
      done: l.done === true,
      lastWatched: l.last_watched || "",
      current: !!data.current && l.id === data.current,
      state: l.done ? "done" : (!l.available ? "missing" : (Number(l.position) > 0 ? "started" : "todo"))
    })
  }
  return {
    name: String(data.name || ""),
    path: String(data.path || ""),
    total: lessons.length,
    doneCount: Number(data.done_count) || 0,
    availableCount: Number(data.available_count) || 0,
    remainingSeconds: Number(data.remaining_seconds) || 0,
    current: data.current || null,
    lastWatched: String(data.last_watched || ""),
    lessons: lessons
  }
}

function currentLesson(course) {
  for (var i = 0; i < course.lessons.length; i++) if (course.lessons[i].current) return course.lessons[i]
  return null
}

function indexOfId(course, id) {
  for (var i = 0; i < course.lessons.length; i++) if (course.lessons[i].id === id) return i
  return -1
}

// "1h 05m", "48m", "<1m"
function duration(seconds) {
  var s = Math.max(0, Math.round(seconds || 0))
  var h = Math.floor(s / 3600)
  var m = Math.round((s % 3600) / 60)
  if (h > 0 && m === 60) { h += 1; m = 0 }
  if (h > 0) return h + "h " + (m < 10 ? "0" : "") + m + "m"
  if (m > 0) return m + "m"
  return "<1m"
}

// "12:34" or "1:02:03" for positions inside a video.
function clock(seconds) {
  var s = Math.max(0, Math.floor(seconds || 0))
  var h = Math.floor(s / 3600)
  var m = Math.floor((s % 3600) / 60)
  var sec = s % 60
  var mm = (h > 0 && m < 10 ? "0" : "") + m
  var ss = (sec < 10 ? "0" : "") + sec
  return (h > 0 ? h + ":" : "") + mm + ":" + ss
}

function percent(progress) {
  return Math.round((progress || 0) * 100) + "%"
}

function ago(iso, nowMs) {
  if (!iso) return ""
  var then = Date.parse(iso)
  if (isNaN(then)) return ""
  var s = Math.max(0, Math.round((nowMs - then) / 1000))
  if (s < 60) return "just now"
  var m = Math.round(s / 60)
  if (m < 60) return m + " min ago"
  var h = Math.round(m / 60)
  if (h < 24) return h + " h ago"
  var d = Math.round(h / 24)
  return d === 1 ? "yesterday" : d + " days ago"
}

// Bar label: "8/27" normally, "8/27 · 68%" while a lesson is part-way.
function label(course) {
  if (course.total === 0) return ""
  var text = course.doneCount + "/" + course.total
  var cur = currentLesson(course)
  if (cur && cur.progress > 0) text += " · " + percent(cur.progress)
  return text
}

function heroMeta(course) {
  if (course.total === 0) return "No lessons found"
  var parts = [course.doneCount + " of " + course.total + " done"]
  if (course.remainingSeconds > 0) parts.push(duration(course.remainingSeconds) + " left")
  else if (course.doneCount === course.total) parts.push("all watched")
  var missing = course.total - course.availableCount
  if (missing > 0) parts.push(missing + " still downloading")
  return parts.join(" · ")
}

function rowMeta(lesson, nowMs) {
  if (lesson.state === "missing") return "downloading"
  if (lesson.state === "done") return duration(lesson.duration)
  if (lesson.state === "started") return clock(lesson.position) + " / " + clock(lesson.duration)
  return duration(lesson.duration)
}

function rowTooltip(lesson, nowMs) {
  var when = ago(lesson.lastWatched, nowMs)
  if (lesson.state === "missing") return "Not fully downloaded yet"
  if (lesson.state === "done") return "Watched" + (when ? " · " + when : "") + " · click to rewatch"
  if (lesson.state === "started") return percent(lesson.progress) + " watched" + (when ? " · " + when : "") + " · click to resume"
  return "Not started · click to play"
}

if (typeof module !== "undefined") {
  module.exports = { parse: parse, parseAll: parseAll, mostRecent: mostRecent, courseAt: courseAt,
                     courseIndex: courseIndex, currentLesson: currentLesson, indexOfId: indexOfId,
                     duration: duration, clock: clock, percent: percent, ago: ago,
                     label: label, heroMeta: heroMeta, rowMeta: rowMeta, rowTooltip: rowTooltip }
}
