// Run with: node test/model.test.js
// Model.js is a QML script, not a module, so it is loaded into a sandbox.
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const model = {}
vm.createContext(model)
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8"), model)

const plain = (value) => JSON.parse(JSON.stringify(value))

const dev = `Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo:   62779     206    0    0    0     0          0         0    62779     206    0    0    0     0       0          0
enp4s0: 777330253  890212    0  148    0     0          0       209 146905055  539042    0    0    0     0       0          0
<img src=x>: 1 1 0 0 0 0 0 0 1 1 0 0 0 0 0 0
`
assert.deepStrictEqual(plain(model.parseDev(dev)), {
  lo: { rx: 62779, tx: 62779 },
  enp4s0: { rx: 777330253, tx: 146905055 },
})
assert.deepStrictEqual(plain(model.parseDev("")), {})

const route = `Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT
wlo1\t00000000\t010AA8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0
enp4s0\t00000000\t010AA8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0
enp4s0\t000AA8C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0
`
assert.strictEqual(model.defaultIface(route), "enp4s0")
assert.strictEqual(model.defaultIface("Iface\tDestination\n"), "")
assert.strictEqual(model.defaultIface("h\n<b>x</b>\t00000000\t0\t0003\t0\t0\t1\t00000000\t0\t0\t0\n"), "")

const route6 = `fe800000000000000000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000001 00000000 00000001   enp4s0
00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000064 00000001 00000000 00000003   enp4s0
00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo
`
assert.strictEqual(model.defaultIface6(route6), "enp4s0")

const wireless = `Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE
 face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22
  wlo1: 0000   56.  -54.  -256        0      0      0      0      0        0
`
assert.strictEqual(model.wifiSignal(wireless, "wlo1"), 80)
assert.strictEqual(model.wifiSignal(wireless, "enp4s0"), -1)

const addresses = JSON.stringify([{ addr_info: [
  { family: "inet", local: "192.168.10.159", scope: "global" },
  { family: "inet6", local: "fe80::1", scope: "link" },
  { family: "inet6", local: "2001:db8::1", scope: "global" },
  { family: "inet", local: "<img src=https://example.invalid/t>", scope: "global" },
] }])
assert.deepStrictEqual(plain(model.parseAddresses(addresses)), { ipv4: ["192.168.10.159"], ipv6: ["2001:db8::1"] })
assert.deepStrictEqual(plain(model.parseAddresses("not json")), { ipv4: [], ipv6: [] })
assert.deepStrictEqual(plain(model.parseAddresses("{}")), { ipv4: [], ipv6: [] })

assert.strictEqual(model.parseSsid("Connected to aa:bb\n\tSSID: Home Net\n\tfreq: 5180\n"), "Home Net")
assert.strictEqual(model.parseSsid("Not connected.\n"), "")
// A markup-shaped name stays text (the card shows it as PlainText) and is cut to SSID length.
assert.strictEqual(model.parseSsid("\tSSID: <img src=https://example.invalid/tracker>abcdefgh\n").length, 32)

const compact = (rate) => { const p = model.compactRate(rate); return p.value.toFixed(p.decimals) + p.unit }
assert.strictEqual(compact(0), "0.0K")
assert.strictEqual(compact(1234), "1.2K")
assert.strictEqual(compact(9960), "10K")
assert.strictEqual(compact(456000), "456K")
assert.strictEqual(compact(999600), "1.0M")
assert.strictEqual(compact(12.3e6), "12M")
for (const rate of [0, 999, 9949, 9951, 99999, 999499, 999500, 5e6, 123e6, 2.5e9]) {
  assert.ok(compact(rate).length <= 4, `compact(${rate}) = ${compact(rate)}`)
}

const full = (bytes) => { const p = model.scaled(bytes); return p.value.toFixed(p.decimals) + " " + p.unit }
assert.strictEqual(full(0), "0 B")
assert.strictEqual(full(512), "512 B")
assert.strictEqual(full(1234567), "1.23 MB")
assert.strictEqual(full(45600), "45.6 kB")
assert.strictEqual(full(777330253), "777 MB")

let history = []
for (let i = 1; i <= 40; i++) history = model.pushSample(history, i, i * 2, 30)
assert.strictEqual(history.length, 30)
assert.strictEqual(history[29].down, 40)
assert.strictEqual(model.peak(history), 80)
assert.strictEqual(model.peak([]), 0)

console.log("ok")
