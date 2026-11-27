// Pure helpers for the updates panel; kept free of QML so they can be
// exercised with plain node (see test.js).

// Packages whose update only fully lands after a reboot (kernel, init, libc,
// microcode, firmware) or a fresh Hyprland session.
var REBOOT_RE = /^(linux(-lts|-zen|-hardened|-rt)?|linux-firmware.*|systemd|glibc|amd-ucode|intel-ucode|nvidia.*|mesa|cryptsetup|device-mapper|limine)$/
var RELOGIN_RE = /^(hyprland|aquamarine|hyprutils|hyprgraphics|quickshell|omarchy(-.+)?)$/

function isOmarchy(name) {
  return /^omarchy(-|$)/.test(name)
}

function restartKind(name) {
  if (REBOOT_RE.test(name)) return "reboot"
  if (RELOGIN_RE.test(name)) return "relogin"
  return ""
}

// "2:1.4.357.0-1" -> { epoch: "2", parts: ["1","4","357","0"], rel: "1" }
function splitVersion(v) {
  var s = String(v || "")
  var epoch = ""
  var colon = s.indexOf(":")
  if (colon >= 0) { epoch = s.substring(0, colon); s = s.substring(colon + 1) }
  var rel = ""
  var dash = s.lastIndexOf("-")
  if (dash >= 0) { rel = s.substring(dash + 1); s = s.substring(0, dash) }
  return { epoch: epoch, parts: s.split(/[.+_~]/), rel: rel }
}

// How big the jump is: "major" | "minor" | "patch" | "rebuild".
function bump(oldV, newV) {
  var a = splitVersion(oldV)
  var b = splitVersion(newV)
  if (a.epoch !== b.epoch) return "major"
  var n = Math.max(a.parts.length, b.parts.length)
  for (var i = 0; i < n; i++) {
    if (a.parts[i] !== b.parts[i]) return i === 0 ? "major" : (i === 1 ? "minor" : "patch")
  }
  return a.rel !== b.rel ? "rebuild" : "patch"
}

function parse(raw) {
  var packages = []
  var errors = []
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].split("\t")
    if (f[0] === "error" && f.length >= 3) {
      errors.push(f[2])
    } else if ((f[0] === "repo" || f[0] === "aur") && f.length >= 4) {
      packages.push({
        source: f[0],
        name: f[1],
        oldVersion: f[2],
        newVersion: f[3],
        omarchy: isOmarchy(f[1]),
        restart: restartKind(f[1]),
        bump: bump(f[2], f[3])
      })
    }
  }
  return { packages: packages, errors: errors }
}

// Flatten into one ListView model with a section title on each group's first row.
function rows(packages) {
  var groups = [
    { title: "OMARCHY", match: function(p) { return p.omarchy } },
    { title: "REPOSITORIES", match: function(p) { return !p.omarchy && p.source === "repo" } },
    { title: "AUR", match: function(p) { return !p.omarchy && p.source === "aur" } }
  ]
  var out = []
  for (var g = 0; g < groups.length; g++) {
    var first = true
    for (var i = 0; i < packages.length; i++) {
      if (!groups[g].match(packages[i])) continue
      out.push({ pkg: packages[i], sectionTitle: first ? groups[g].title : "" })
      first = false
    }
  }
  return out
}

function count(packages, key) {
  var n = 0
  for (var i = 0; i < packages.length; i++) if (packages[i][key]) n++
  return n
}

function ago(thenMs, nowMs) {
  if (!thenMs) return "never"
  var s = Math.max(0, Math.round((nowMs - thenMs) / 1000))
  if (s < 60) return "just now"
  var m = Math.round(s / 60)
  if (m < 60) return m + " min ago"
  var h = Math.round(m / 60)
  if (h < 24) return h + " h ago"
  return Math.round(h / 24) + " d ago"
}

function badgeText(n) {
  return n > 99 ? "99+" : String(n)
}

if (typeof module !== "undefined") {
  module.exports = {
    isOmarchy: isOmarchy,
    restartKind: restartKind,
    splitVersion: splitVersion,
    bump: bump,
    parse: parse,
    rows: rows,
    count: count,
    ago: ago,
    badgeText: badgeText
  }
}
