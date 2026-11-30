// Parsing and formatting for the network speed widget. Pure functions over
// text the kernel and `ip`/`iw` hand back, all of it treated as untrusted:
// names and addresses are validated, counts are bounded.

var IFACE_PATTERN = /^[A-Za-z0-9_.-]{1,15}$/
var IPV4_PATTERN = /^(\d{1,3}\.){3}\d{1,3}$/
var IPV6_PATTERN = /^[0-9A-Fa-f:.]{2,45}$/
var MAX_INTERFACES = 64
var MAX_ADDRESSES = 4
var MAX_SSID_LENGTH = 32

function validIface(name) {
  return typeof name === "string" && IFACE_PATTERN.test(name)
}

// /proc/net/dev -> { iface: { rx: bytes, tx: bytes } }
function parseDev(text) {
  var result = {}
  var lines = String(text || "").split("\n")
  var seen = 0
  for (var i = 0; i < lines.length && seen < MAX_INTERFACES; i++) {
    var colon = lines[i].indexOf(":")
    if (colon < 0) continue
    var name = lines[i].slice(0, colon).trim()
    if (!validIface(name)) continue
    var fields = lines[i].slice(colon + 1).trim().split(/\s+/)
    if (fields.length < 16) continue
    var rx = Number(fields[0])
    var tx = Number(fields[8])
    if (!isFinite(rx) || !isFinite(tx) || rx < 0 || tx < 0) continue
    result[name] = { rx: rx, tx: tx }
    seen++
  }
  return result
}

// The interface carrying the IPv4 default route with the lowest metric, from
// /proc/net/route; "" when there is none.
function defaultIface(routeText) {
  var lines = String(routeText || "").split("\n")
  var best = ""
  var bestMetric = Infinity
  for (var i = 1; i < lines.length; i++) {
    var fields = lines[i].trim().split(/\s+/)
    if (fields.length < 8) continue
    if (fields[1] !== "00000000" || fields[7] !== "00000000") continue
    if (!(parseInt(fields[3], 16) & 0x1)) continue // RTF_UP
    if (!validIface(fields[0])) continue
    var metric = Number(fields[6])
    if (!isFinite(metric)) metric = 0
    if (metric < bestMetric) {
      bestMetric = metric
      best = fields[0]
    }
  }
  return best
}

// The same from /proc/net/ipv6_route, for machines with only an IPv6 route.
function defaultIface6(routeText) {
  var lines = String(routeText || "").split("\n")
  var best = ""
  var bestMetric = Infinity
  for (var i = 0; i < lines.length; i++) {
    var fields = lines[i].trim().split(/\s+/)
    if (fields.length < 10) continue
    if (!/^0{32}$/.test(fields[0]) || fields[1] !== "00") continue
    var name = fields[9]
    if (name === "lo" || !validIface(name)) continue
    if (!(parseInt(fields[8], 16) & 0x1)) continue
    var metric = parseInt(fields[5], 16)
    if (!isFinite(metric)) metric = 0
    if (metric < bestMetric) {
      bestMetric = metric
      best = name
    }
  }
  return best
}

// Link quality as a percentage from /proc/net/wireless, or -1 when the
// interface is not a wireless one.
function wifiSignal(wirelessText, iface) {
  var lines = String(wirelessText || "").split("\n")
  for (var i = 2; i < lines.length; i++) {
    var colon = lines[i].indexOf(":")
    if (colon < 0 || lines[i].slice(0, colon).trim() !== iface) continue
    var fields = lines[i].slice(colon + 1).trim().split(/\s+/)
    var quality = parseFloat(fields[1])
    if (!isFinite(quality)) return -1
    return Math.max(0, Math.min(100, Math.round(quality / 70 * 100)))
  }
  return -1
}

// `ip -j addr show dev <iface>` -> { ipv4: [...], ipv6: [...] } of global addresses.
function parseAddresses(json) {
  var result = { ipv4: [], ipv6: [] }
  var data
  try {
    data = JSON.parse(String(json || ""))
  } catch (e) {
    return result
  }
  if (!Array.isArray(data)) return result
  for (var i = 0; i < data.length && i < MAX_INTERFACES; i++) {
    var info = data[i] && data[i].addr_info
    if (!Array.isArray(info)) continue
    for (var j = 0; j < info.length && j < 32; j++) {
      var entry = info[j]
      if (!entry || entry.scope !== "global" || typeof entry.local !== "string") continue
      if (entry.family === "inet" && IPV4_PATTERN.test(entry.local)) {
        if (result.ipv4.length < MAX_ADDRESSES) result.ipv4.push(entry.local)
      } else if (entry.family === "inet6" && IPV6_PATTERN.test(entry.local)) {
        if (result.ipv6.length < MAX_ADDRESSES) result.ipv6.push(entry.local)
      }
    }
  }
  return result
}

// The network name from `iw dev <iface> link`, cut to what an SSID can hold.
function parseSsid(text) {
  var match = /^\s*SSID: (.*)$/m.exec(String(text || ""))
  if (!match) return ""
  return match[1].replace(/[\u0000-\u001f\u007f]/g, "").slice(0, MAX_SSID_LENGTH)
}

// A rate for the bar, always three characters of number and one of unit:
// { value, decimals, unit } so the caller can format the number for the locale.
function compactRate(bytesPerSecond) {
  var units = ["K", "M", "G", "T"]
  var value = Math.max(0, Number(bytesPerSecond) || 0) / 1000
  var unit = 0
  while (value >= 999.5 && unit < units.length - 1) {
    value /= 1000
    unit++
  }
  return { value: value, decimals: value < 9.95 ? 1 : 0, unit: units[unit] }
}

// A byte count or rate in full: { value, decimals, unit }.
function scaled(bytes) {
  var units = ["B", "kB", "MB", "GB", "TB", "PB"]
  var value = Math.max(0, Number(bytes) || 0)
  var unit = 0
  while (value >= 999.5 && unit < units.length - 1) {
    value /= 1000
    unit++
  }
  var decimals = unit === 0 || value >= 99.95 ? 0 : (value >= 9.995 ? 1 : 2)
  return { value: value, decimals: decimals, unit: units[unit] }
}

// Append a sample to the history, keeping the last `size`.
function pushSample(history, down, up, size) {
  var next = history.slice(-(size - 1))
  next.push({ down: down, up: up })
  return next
}

function peak(history) {
  var top = 0
  for (var i = 0; i < history.length; i++) {
    top = Math.max(top, history[i].down, history[i].up)
  }
  return top
}
