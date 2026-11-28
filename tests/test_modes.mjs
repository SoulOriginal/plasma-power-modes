// SPDX-License-Identifier: GPL-2.0-or-later
// Runs the pure helpers from contents/ui/modes.js under node.
// Usage: node tests/test_modes.mjs
import { readFileSync } from "node:fs"
import vm from "node:vm"
import assert from "node:assert/strict"

const src = readFileSync(new URL("../contents/ui/modes.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const ctx = {}
vm.runInNewContext(src, ctx)
// Arrays and objects made inside the vm context carry that context's
// prototypes, which assert/strict's deepEqual rejects even when the contents
// match; clone every result into this realm.
const m = {}
for (const [name, fn] of Object.entries(ctx)) m[name] = (...a) => structuredClone(fn(...a))

let passed = 0
function t(name, fn) {
    fn()
    passed++
    console.log("  PASS " + name)
}

const o = {
    helper: "/usr/local/bin/ecomode",
    maxHelper: "/usr/local/bin/ecomode-max",
    level: "gentle", maxPct: 40, fans: "max",
}
const MAX_ON = "pkexec /usr/local/bin/ecomode-max --json on --fans max"
const MAX_OFF = "pkexec /usr/local/bin/ecomode-max --json off"
const ECO_ON = "pkexec /usr/local/bin/ecomode --json on --level gentle --max-pct 40"
const ECO_OFF = "pkexec /usr/local/bin/ecomode --json off"

t("normal -> max is one call", () => assert.deepEqual(m.commandsFor("normal", "max", o), [MAX_ON]))
t("eco -> max leaves the eco restore to ecomode-max",
  () => assert.deepEqual(m.commandsFor("eco", "max", o), [MAX_ON]))
t("max -> eco stops max first",
  () => assert.deepEqual(m.commandsFor("max", "eco", o), [MAX_OFF, ECO_ON]))
t("eco -> normal", () => assert.deepEqual(m.commandsFor("eco", "normal", o), [ECO_OFF]))
t("max -> normal", () => assert.deepEqual(m.commandsFor("max", "normal", o), [MAX_OFF]))
t("normal -> normal does nothing", () => assert.deepEqual(m.commandsFor("normal", "normal", o), []))
t("max -> max re-applies the fan choice",
  () => assert.deepEqual(m.commandsFor("max", "max", { ...o, fans: "auto" }),
                         ["pkexec /usr/local/bin/ecomode-max --json on --fans auto"]))
t("boost is passed through",
  () => assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "boost" }),
                         ["pkexec /usr/local/bin/ecomode-max --json on --fans boost"]))
t("an unknown fan mode never reaches the shell",
  () => assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "max; reboot" }),
                         ["pkexec /usr/local/bin/ecomode-max --json on --fans auto"]))
t("eco -> eco re-applies the level",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, level: "deep" }),
                         ["pkexec /usr/local/bin/ecomode --json on --level deep --max-pct 40"]))
const ecoRunning = { mode: "eco", on: true, level: "gentle", max_pct: 40 }
t("eco -> eco with the level and ceiling already applied asks for nothing",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, status: ecoRunning }), []))
t("eco -> eco with a new level re-applies",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, level: "deep", status: ecoRunning }),
                         ["pkexec /usr/local/bin/ecomode --json on --level deep --max-pct 40"]))
t("eco -> eco with a new ceiling re-applies",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, maxPct: 30, status: ecoRunning }),
                         ["pkexec /usr/local/bin/ecomode --json on --level gentle --max-pct 30"]))
t("max -> max still goes to ecomode-max, which needs no password",
  () => assert.deepEqual(m.commandsFor("max", "max", { ...o, status: ecoRunning }), [MAX_ON]))

t("panel: normal", () => assert.equal(m.compactLabel({ mode: "normal" }, false).text, "Normal"))
t("panel: eco", () => assert.equal(m.compactLabel({ mode: "eco" }, false).text, "Eco"))
t("panel: max", () => assert.equal(
    m.compactLabel({ mode: "max", max: { state: "active", fans: "auto" } }, false).text, "Max"))
t("panel: max with fans", () => assert.equal(
    m.compactLabel({ mode: "max", max: { state: "active", fans: "max" } }, false).text, "Max·F"))
t("panel: max with boost", () => assert.equal(
    m.compactLabel({ mode: "max", max: { state: "active", fans: "boost" } }, false).text, "Max·B"))
t("panel: paused max is dimmed", () => {
    const r = m.compactLabel({ mode: "max", max: { state: "paused", fans: "auto" } }, false)
    assert.equal(r.text, "Max ⏸")
    assert.equal(r.dim, true)
})
t("panel: settling boost shows as paused", () => {
    const r = m.compactLabel({ mode: "max", max: { state: "paused", fans: "boost",
                                                   pause_reason: "fans settling" } }, false)
    assert.equal(r.text, "Max ⏸")
    assert.equal(r.dim, true)
})
t("panel: max with early boost", () => assert.equal(
    m.compactLabel({ mode: "max", max: { state: "active", fans: "early" } }, false).text, "Max·B+"))
t("panel: the label carries the mode for the glyph", () => {
    assert.equal(m.compactLabel({ mode: "eco" }, false).mode, "eco")
    assert.equal(m.compactLabel({ mode: "normal" }, false).mode, "normal")
    assert.equal(m.compactLabel({ mode: "max", max: { state: "paused" } }, false).mode, "max")
    assert.equal(m.compactLabel({ mode: "eco" }, true).mode, "eco")
})
t("panel: error colour wins", () => assert.equal(m.compactLabel({ mode: "eco" }, true).color, "error"))
t("panel: helper without mode falls back to the eco flag",
  () => assert.equal(m.compactLabel({ on: true }, false).text, "Eco"))

t("middle click: normal -> last mode", () => assert.equal(m.middleClickTarget("normal", "last", "eco"), "eco"))
t("middle click: max -> normal", () => assert.equal(m.middleClickTarget("max", "last", "max"), "normal"))
t("middle click: pinned to max", () => assert.equal(m.middleClickTarget("normal", "max", "eco"), "max"))
t("middle click: eco -> normal even when pinned to max",
  () => assert.equal(m.middleClickTarget("eco", "max", "eco"), "normal"))

// The panel tooltip: the fan mode, never a fan speed (only the --deep
// status, the popup open, reads one; any other would be stale).
t("max line: active", () => assert.equal(
    m.maxLine({ max: { state: "active", last_tick: 100, last_tick_ok: true },
                fans: { rpm: [5200, 5600] }, pkg_temp_c: 96 }, 112),
    "holding performance · keep-alive 12 s ago · 96 °C"))
t("max line: active with the fans at full speed", () => assert.equal(
    m.maxLine({ max: { state: "active", last_tick: 100, last_tick_ok: true, fans: "max", fans_state: "max" },
                fans: { rpm: [5200, 5600] }, pkg_temp_c: 96 }, 112),
    "holding performance · fans max · keep-alive 12 s ago · 96 °C"))
t("max line: the fan mode without a speed", () => {
    const L = (fans, fans_state) => m.maxLine({ max: { state: "active", fans, fans_state },
                                                fans: { rpm: [3100, 3300] } }, 0)
    assert.equal(L("auto", "auto"), "holding performance · fans auto")
    assert.equal(L("boost", "auto"), "holding performance · fans boost")
    assert.equal(L("early", "max"), "holding performance · fans early, full speed")
    assert.equal(L(undefined, "max"), "holding performance · fans max")
    assert.equal(L("max; reboot", "auto"), "holding performance") })
t("max line: paused", () => assert.equal(
    m.maxLine({ max: { state: "paused" } }, 0), "paused: on battery, resumes on AC"))
t("max line: paused on battery", () => assert.equal(
    m.maxLine({ max: { state: "paused", pause_reason: "battery", settle_until: 500 } }, 0),
    "paused: on battery, resumes on AC"))
t("max line: fans settling counts down", () => assert.equal(
    m.maxLine({ max: { state: "paused", pause_reason: "fans settling", settle_until: 1125 } },
              1000.4),
    "paused: fans returning to automatic (~125 s)"))
t("max line: a settle past its deadline shows ~0 s", () => assert.equal(
    m.maxLine({ max: { state: "paused", pause_reason: "fans settling", settle_until: 1125 } },
              1140),
    "paused: fans returning to automatic (~0 s)"))
t("max line: settling without a deadline leaves the count out", () => assert.equal(
    m.maxLine({ max: { state: "paused", pause_reason: "fans settling" } }, 1000),
    "paused: fans returning to automatic"))
t("max line: a tick error is shown", () => assert.match(
    m.maxLine({ max: { state: "active", last_tick: 1, last_tick_ok: false,
                       last_error: "platform_profile: EIO" } }, 1), /platform_profile: EIO$/))
t("max line: nothing when max is off", () => assert.equal(m.maxLine({ max: null }, 0), ""))

t("ended line", () => assert.equal(
    m.endedLine({ ended_at: 0, reason: "profile changed" }, 180),
    "Max ended 3 min ago: profile changed"))
t("ended line: just now", () => assert.equal(
    m.endedLine({ ended_at: 100, reason: "off" }, 110), "Max ended just now: off"))
t("ended line: nothing recorded", () => assert.equal(m.endedLine(null, 0), ""))

const fresh = { cpu_w: 93.6, battery_w: null, at: 1000, interval: 3 }
t("watts: a fresh reading", () => assert.equal(m.wattsFresh(fresh, 1005), true))
t("watts: stale after three missed rounds", () => assert.equal(m.wattsFresh(fresh, 1011), false))
t("watts: no record is not fresh", () => assert.equal(m.wattsFresh(null, 0), false))
t("watts: rounded to whole watts", () => assert.equal(m.formatWatts(93.6), "94 W"))
t("panel with watts shows the number and keeps the mode colour", () => {
    const r = m.withWatts({ text: "Max", color: "max", dim: false }, true, fresh, 1001)
    assert.equal(r.text, "94 W")
    assert.equal(r.color, "max")
})
t("panel with watts but no fresh reading shows a dash", () => assert.equal(
    m.withWatts({ text: "off", color: "off", dim: false }, true, fresh, 2000).text, "—"))
t("panel without watts keeps the mode text", () => assert.equal(
    m.withWatts({ text: "Eco", color: "eco", dim: false }, false, fresh, 1001).text, "Eco"))
t("paused max stays dimmed with watts", () => assert.equal(
    m.withWatts({ text: "Max ⏸", color: "max", dim: true }, true, fresh, 1001).dim, true))

// max.json as the keeper writes it
const keeperState = {
    pid: 4242, since: 900, fans: "max", state: "active", pause_reason: null,
    last_tick: 1000, last_tick_ok: true, last_error: null, fans_state: "max",
    settle_until: null, fans_armed_until: 1125,
}
t("max file: a fresh record becomes status.max", () => assert.deepEqual(
    m.maxFromFile(JSON.stringify(keeperState), 1010),
    { active: true, state: "active", pause_reason: null, fans: "max", since: 900,
      last_tick: 1000, last_tick_ok: true, last_error: null, fans_state: "max",
      settle_until: null, fans_armed_until: 1125 }))
t("max file: fresh up to three missed rounds and 5 s",
  () => assert.notEqual(m.maxFromFile(JSON.stringify(keeperState), 1095), null))
t("max file: older than that, the keeper is dead or stuck",
  () => assert.equal(m.maxFromFile(JSON.stringify(keeperState), 1096), null))
t("max file: missing", () => assert.equal(m.maxFromFile("", 1000), null))
t("max file: garbage", () => assert.equal(m.maxFromFile("{\"pid\": 42", 1000), null))
t("max file: JSON that is not a keeper record",
  () => assert.equal(m.maxFromFile("[1, 2]", 1000), null))
t("max file: no tick yet", () => assert.equal(
    m.maxFromFile(JSON.stringify({ ...keeperState, last_tick: null }), 1000), null))
t("max file: a settling pause passes through", () => {
    const r = m.maxFromFile(JSON.stringify({ ...keeperState, state: "paused",
        pause_reason: "fans settling", fans: "boost", fans_state: "auto",
        settle_until: 1100 }), 1010)
    assert.equal(r.state, "paused")
    assert.equal(r.pause_reason, "fans settling")
    assert.equal(r.fans, "boost")
    assert.equal(r.fans_state, "auto")
    assert.equal(r.settle_until, 1100)
})
t("max file: a battery pause passes through", () => {
    const r = m.maxFromFile(JSON.stringify({ ...keeperState, state: "paused",
        pause_reason: "battery" }), 1010)
    assert.equal(m.maxLine({ max: r }, 1010), "paused: on battery, resumes on AC")
})

const fullStatus = {
    mode: "max", knobs: [{ id: "rapl_pl1" }], ppd_profile: "performance",
    max: { active: true, state: "active", fans: "auto", last_tick: 900 },
    fans: { available: true, rpm: [5200, 5600], pwm_enable: "0" }, pkg_temp_c: 96,
}
t("status from the file: max and mode are replaced, the rest kept", () => {
    const fromFile = m.maxFromFile(JSON.stringify(keeperState), 1010)
    const r = m.statusWithMax(fullStatus, fromFile)
    assert.deepEqual(r.max, fromFile)
    assert.equal(r.mode, "max")
    assert.deepEqual(r.knobs, fullStatus.knobs)
    assert.equal(r.ppd_profile, "performance")
})
t("status from the file: fan speeds and temperature it does not carry are dropped", () => {
    const r = m.statusWithMax(fullStatus, m.maxFromFile(JSON.stringify(keeperState), 1010))
    assert.deepEqual(r.fans, { available: true, live: false, rpm: [], pwm_enable: null })
    assert.equal(r.pkg_temp_c, null)
    assert.equal(m.maxLine(r, 1010), "holding performance · fans max · keep-alive 10 s ago")
})
t("status from the file is a new object, so bindings see the change", () => {
    const fromFile = ctx.maxFromFile(JSON.stringify(keeperState), 1010)
    assert.notEqual(ctx.statusWithMax(fullStatus, fromFile), fullStatus)
    assert.equal(fullStatus.pkg_temp_c, 96)
})

// ── 2026-10-24: deepest, drift, follow KDE, GPU ──────────────────────────
t("deepest is passed through",
  () => assert.deepEqual(m.commandsFor("normal", "eco", { ...o, level: "deepest" }),
                         ["pkexec /usr/local/bin/ecomode --json on --level deepest --max-pct 40"]))
t("an unknown level or a wild ceiling never reaches the shell",
  () => assert.deepEqual(m.commandsFor("normal", "eco", { ...o, level: "x; reboot", maxPct: 5 }),
                         ["pkexec /usr/local/bin/ecomode --json on --level gentle --max-pct 20"]))
t("forced eco -> eco asks the helper even when the status looks applied",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, status: ecoRunning, force: true }),
                         [ECO_ON]))
t("max with Dynamic Boost",
  () => assert.deepEqual(m.commandsFor("normal", "max", { ...o, gpuBoost: true }),
                         [MAX_ON + " --gpu-boost"]))
const driftedEco = { ...ecoRunning, knobs: [
    { id: "rapl_pl1", in_level: true, managed: false, eco_target: "35000000", at_eco: false },
    { id: "epp", in_level: true, managed: true, eco_target: null, at_eco: false }] }
t("eco -> eco after the firmware undid PL1 re-applies",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, status: driftedEco }), [ECO_ON]))
t("knobs managed by the daemon do not count as drift",
  () => assert.deepEqual(m.commandsFor("eco", "eco", { ...o, status: { ...ecoRunning, knobs: [
      driftedEco.knobs[1], { ...driftedEco.knobs[0], at_eco: true }] } }), []))

const normalSt = { mode: "normal", max_supported: true }
t("follow: power-saver -> eco", () => assert.equal(m.followTarget("power-saver", normalSt), "eco"))
t("follow: balanced while normal -> nothing", () => assert.equal(m.followTarget("balanced", normalSt), null))
t("follow: performance -> max", () => assert.equal(m.followTarget("performance", normalSt), "max"))
t("follow: performance without Max support -> normal, i.e. nothing here",
  () => assert.equal(m.followTarget("performance", { mode: "normal", max_supported: false }), null))
t("follow: performance without Max support from eco -> normal",
  () => assert.equal(m.followTarget("performance", { mode: "eco", max_supported: false }), "normal"))
t("follow: eco stays eco but is re-applied after a profile change",
  () => assert.equal(m.followTarget("power-saver", { mode: "eco" }), "eco"))
const maxSt = { mode: "max", max_supported: true, max: { state: "active" } }
t("follow: performance while Max holds it is Max's own", () => assert.equal(m.followTarget("performance", maxSt), null))
t("follow: balanced picked during Max -> normal", () => assert.equal(m.followTarget("balanced", maxSt), "normal"))
t("follow: Max paused on battery is left alone",
  () => assert.equal(m.followTarget("balanced", { ...maxSt, max: { state: "paused", pause_reason: "battery" } }), null))
t("follow: an unknown profile does nothing", () => assert.equal(m.followTarget("quiet", normalSt), null))

const withGpu = { ...fresh, cpu_w: 21.2, gpu: { state: "active", held: true, power_w: 19.3 } }
t("panel: CPU and GPU watts", () => assert.equal(
    m.withWatts({ text: "ECO", color: "eco", dim: false }, true, withGpu, 1001, true).text, "21 W · 19 W"))
t("panel: GPU left out when not asked", () => assert.equal(
    m.withWatts({ text: "ECO", color: "eco", dim: false }, true, withGpu, 1001, false).text, "21 W"))
t("panel: a GPU nobody else holds has no reading", () => assert.equal(
    m.withWatts({ text: "ECO", color: "eco", dim: false }, true,
                { ...withGpu, gpu: { state: "active", held: false } }, 1001, true).text, "21 W"))
t("panel: mode and error colour survive watts", () => {
    const r = m.withWatts({ text: "Eco", mode: "eco", color: "error", dim: false }, true, withGpu, 1001, true)
    assert.equal(r.color, "error")
    assert.equal(r.mode, "eco")
})
t("panel: stale GPU reading leaves the dash", () => assert.equal(
    m.withWatts({ text: "Eco", color: "eco", dim: false }, true, withGpu, 5000, true).text, "—"))
t("panel: asleep GPU shows CPU only", () => assert.equal(
    m.gpuWatts({ ...withGpu, gpu: { state: "suspended" } }, 1001), null))

t("cpu limit: nothing", () => assert.equal(m.cpuLimitText([]), "nothing, running free"))
t("cpu limit: PL1", () => assert.equal(m.cpuLimitText(["PL1"]), "sustained power limit (PL1)"))
t("cpu limit: no reading", () => assert.equal(m.cpuLimitText(null), null))
t("sleep share", () => assert.equal(m.sleepShare({ suspended_ms: 5340, active_ms: 353729 }),
                                    "asleep 1 % of the time"))
t("sleep share below one percent", () => assert.equal(
    m.sleepShare({ suspended_ms: 1, active_ms: 1000 }), "asleep <1 % of the time"))
t("gpu cap pending", () => assert.equal(m.gpuCapText({ gr: 900, mem: 405, pending: true }),
                                        "≤ 900 MHz, VRAM 405 MHz: applied when the GPU wakes"))
t("level text: deepest caps the ceiling at 30", () => assert.match(m.levelText("deepest", 40), /ceiling 30 %/))
t("fans: full speed refused by the board -> Max asks for auto", () => {
    const st = { fans: { available: true, full_speed_ok: false } }
    assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "max", status: st }),
                     ["pkexec /usr/local/bin/ecomode-max --json on --fans auto"])
    assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "boost", status: st }),
                     ["pkexec /usr/local/bin/ecomode-max --json on --fans auto"])
})
t("fans: allowed full speed is passed on", () => {
    const st = { fans: { available: true, full_speed_ok: true } }
    assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "max", status: st }), [MAX_ON])
})
t("statusWithMax keeps whether full speed is offered", () => {
    const s = m.statusWithMax({ fans: { available: true, full_speed_ok: false, full_speed_blocked: "x" } }, { fans: "auto" })
    assert.equal(s.fans.full_speed_ok, false)
    assert.equal(s.fans.full_speed_blocked, "x")
})
t("fan driver warning: only where the driver zeroes the fan targets", () => {
    assert.match(m.fanDriverWarning({ fans: { zeroes_fans: true } }), /up to 2 minutes/)
    assert.equal(m.fanDriverWarning({ fans: { zeroes_fans: false } }), "")
    assert.equal(m.fanDriverWarning({}), "")
})
t("fans early: passed through, and labelled on the panel", () => {
    assert.deepEqual(m.commandsFor("normal", "max", { ...o, fans: "early" }),
                     ["pkexec /usr/local/bin/ecomode-max --json on --fans early"])
    assert.equal(m.compactLabel({ mode: "max", max: { state: "active", fans: "early" } }, false).text,
                 "Max·B+")
})
t("boost hints: thresholds per mode, hand-back per board", () => {
    assert.match(m.boostHint("early", true), /75 °C.*60 °C/)
    assert.match(m.boostHint("boost", true), /85 °C.*65 °C/)
    assert.match(m.boostHint("early", false), /Max pauses about 2 minutes/)
    assert.equal(m.boostHint("max", true), "")
    assert.equal(m.boostHint("auto", false), "")
})
t("fan watch record: what it found, in the popup", () => {
    assert.equal(m.fanStallText({}), "")
    assert.equal(m.fanStallText({ fan_stall: null }), "")
    assert.match(m.fanStallText({ fan_stall: { state: "checking", temp_c: 90, at: 0 } }), /full speed/)
    assert.match(m.fanStallText({ fan_stall: { state: "stalled", temp_c: 91, at: 0 } }),
                 /stopped at 91 °C.*full speed/)
    assert.match(m.fanStallText({ fan_stall: { state: "released", temp_c: 78, at: 0 } }),
                 /stopped at 78 °C.*automatic again/)
    assert.match(m.fanStallText({ fan_stall: { state: "unreadable", temp_c: 88, at: 0 } }),
                 /cannot read the fans/)
})
t("level text: Intel names the power limits", () => assert.match(m.levelText("deep", 40, "rapl"), /25 W sustained/))
t("level text: AMD deep is a clock ceiling, no watts promised", () => {
    const s = m.levelText("deep", 40, "freq")
    assert.match(s, /ceiling 40 % of the boost clock/)
    assert.doesNotMatch(s, / W /)
})
t("level text: AMD deepest caps at 30", () => assert.match(m.levelText("deepest", 40, "freq"), /ceiling 30 % of the boost clock/))
t("level text: AMD gentle leaves the CPU, still lets the dGPU sleep", () => {
    const s = m.levelText("gentle", 40, "freq")
    assert.match(s, /no power limit/)
    assert.match(s, /dGPU/)
    assert.doesNotMatch(s, /changes nothing/)
})
t("level labels: Intel and AMD", () => {
    assert.match(m.levelLabel("deep", "rapl"), /cap bursts, frequency and the GPU/)
    assert.match(m.levelLabel("deep", "freq"), /cap the clock and the GPU/)
    assert.match(m.levelLabel("gentle", "freq"), /^Gentle/)
    assert.match(m.levelLabel("deepest", "freq"), /^Deepest/)
})
t("fan hold: a driver that repeats full speed is named, no false promise", () => {
    const s = m.fanHoldText({ fans: { pwm_enable: "0", full_speed_ok: false, full_speed_blocked: "x" } }, 0)
    assert.match(s, /until a reboot/)
    assert.doesNotMatch(s, /2 min/)
})
t("ceiling hint: AMD names the boost clock", () => assert.match(m.ceilingHint("freq"), /boost clock/))
t("ceiling hint: Intel keeps the P-state wording", () => assert.match(m.ceilingHint("rapl"), /turbo P-state/))

t("charge on", () => assert.equal(m.chargeCommand("/usr/local/bin/ecomode", true, 70),
    "pkexec /usr/local/bin/ecomode --json charge on --stop 70"))
t("charge off", () => assert.equal(m.chargeCommand("/usr/local/bin/ecomode", false, 70),
    "pkexec /usr/local/bin/ecomode --json charge off"))
t("charge: a stop level outside the menu never reaches the shell",
  () => assert.equal(m.chargeCommand("/h", true, "80; reboot"), "pkexec /h --json charge on --stop 80"))
t("battery line charging with a limit", () => assert.equal(
    m.batteryLine({ capacity: 50, status: "Charging", minutes_left: 43, limit: { stop: 80 } }),
    "50 % · charging, 43 min to 80 %"))
t("battery line held by care", () => assert.equal(
    m.batteryLine({ capacity: 80, status: "Not charging", charge_mode: "inhibit-charge" }),
    "80 % · held, not charging (Battery care)"))
t("battery line on battery", () => assert.equal(
    m.batteryLine({ capacity: 41, status: "Discharging", minutes_left: 75 }),
    "41 % · on battery, 1 h 15 min left"))
t("health", () => assert.equal(
    m.healthText({ health_pct: 78, full_wh: 65, design_wh: 83, cycles: null }),
    "78 % of design (65 / 83 Wh)"))
t("no battery", () => assert.equal(m.batteryLine(null), "no battery"))

t("gpu cap on a sleeping card is not claimed as locked", () => assert.equal(
    m.gpuCapText({ gr: 900, mem: 405, applied: true }, "suspended"),
    "≤ 900 MHz, VRAM 405 MHz: set again when the GPU wakes"))
t("gpu cap locked while awake", () => assert.equal(
    m.gpuCapText({ gr: 900, mem: null, applied: true }, "active"), "≤ 900 MHz: locked"))

// ── Battery care log and chart ──────────────────────────────────────────────
t("charge: log on", () => assert.equal(m.chargeCommand("/h", true, 80, true),
    "pkexec /h --json charge on --stop 80 --log on"))
t("charge: log off with the limit off", () => assert.equal(m.chargeCommand("/h", false, 80, false),
    "pkexec /h --json charge off --log off"))
t("charge: log not given is kept", () => assert.equal(m.chargeCommand("/h", true, 70),
    "pkexec /h --json charge on --stop 70"))
t("wifi on", () => assert.equal(m.wifiCommand("/h", true), "pkexec /h --json wifi on"))
t("wifi off", () => assert.equal(m.wifiCommand("/h", false), "pkexec /h --json wifi off"))
t("wifi: anything but true is off",
  () => assert.equal(m.wifiCommand("/h", "on; reboot"), "pkexec /h --json wifi off"))
const W = (...ps) => ({ iw: true, interfaces: ps.map((p, i) => ({ name: "wl" + i, power_save: p })) })
t("wifi state: mixed counts as on, so one press turns all off",
  () => assert.equal(m.wifiPowerSaveOn(W(false, true)), true))
t("wifi state: off, unknown, no Wi-Fi", () => assert.deepEqual(
    [m.wifiPowerSaveOn(W(false)), m.wifiPowerSaveOn(W(null)), m.wifiPowerSaveOn(null),
     m.wifiPowerSaveOn(undefined)], [false, false, false, false]))
t("wifi hints", () => assert.deepEqual(
    [m.wifiHint(null), m.wifiHint(undefined),
     m.wifiHint({ iw: false, interfaces: [{ name: "w", power_save: null }] }),
     m.wifiHint(W(null)), m.wifiHint(W(true)), m.wifiHint(W(false)), m.wifiHint(W(null, false))],
    ["No Wi-Fi card found", "No Wi-Fi card found", "Needs the iw tool (package iw)",
     "State unknown: iw could not read it",
     "On: the card sleeps between packets, so the first request after a pause can wait 100 ms or more",
     "Off: no wake-up delay, about 1 W more on battery. Back on after a reboot",
     "Off: no wake-up delay, about 1 W more on battery. Back on after a reboot"]))
t("history command: 24 h, or 7 days, nothing else",
  () => assert.deepEqual([m.chargeHistoryCommand("/h", 168), m.chargeHistoryCommand("/h", "1; rm")],
                         ["/h --json charge-history --hours 168", "/h --json charge-history --hours 24"]))
t("history command with the GPU wake log: one call for both", () => {
    assert.equal(m.chargeHistoryCommand("/h", 24, true), "/h --json charge-history --hours 24 --gpu-log")
    assert.equal(m.chargeHistoryCommand("/h", 168, "yes"), "/h --json charge-history --hours 168") })

const H = 3600
const rows = [
    [0, 60, true, "auto", "Charging", "start"],
    [H, 80, true, "inhibit-charge", "Charging", "stop"],
    [H + 10, 80, true, "inhibit-charge", "Not charging", null],
    [2 * H, 79, false, "auto", "Discharging", "unplug"],
    [3 * H, 70, false, "inhibit-charge", "Discharging", "sleep"],
    [5 * H, 68, false, "auto", "Discharging", "wake"],
    [8 * H, 50, null, null, "Unknown", "start"],
]
const s = m.chargeSeries(rows, 9 * H, 24)
t("chart: steps hold the charge until the next change, with its state", () => assert.deepEqual(
    s.steps.slice(0, 3).map(x => [x.t0, x.t1, x.cap, x.state]),
    [[0, H, 60, "charging"], [H, H + 10, 80, "charging"], [H + 10, 2 * H, 80, "held"]]))
t("chart: asleep is a band, not a line", () => {
    assert.deepEqual(s.sleeps, [{ t0: 3 * H, t1: 5 * H }])
    assert.ok(!s.steps.some(x => x.t0 === 3 * H))
})
t("chart: before a service start a reading lasts an hour at most", () =>
    assert.equal(s.steps.find(x => x.cap === 68).t1, 6 * H))
t("chart: the last reading runs to now", () => assert.equal(s.steps[s.steps.length - 1].t1, 9 * H))
t("chart: markers only for stop and resume", () =>
    assert.deepEqual(s.marks.map(x => x.event), ["stop"]))
t("chart: what is older than the window is clipped, not dropped", () => {
    const w = m.chargeSeries(rows, 29.5 * H, 24)
    assert.deepEqual([w.steps[0].t0, w.steps[0].cap], [5.5 * H, 68])
})
t("chart: nothing to show", () => assert.deepEqual(m.chargeSeries(null, 100, 24).steps, []))
t("hover: the reading in force at a moment", () =>
    assert.equal(m.chargeAt(rows, H + 5)[1], 80))
t("hover text", () => {
    const txt = m.chargeHoverText(rows[1], 24)
    assert.match(txt, /^\d\d:\d\d · 80 % · charging · charging stopped at the limit$/)
})

const D1 = 86400, oct26 = new Date(2026, 9, 26, 12).getTime() / 1000
t("health trend: nothing before a day of records", () => {
    assert.equal(m.healthTrend(null), "")
    assert.equal(m.healthTrend([[oct26, 66.53, 83]]), "")
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 3600, 66.2, 83]]), "")
})
t("health trend: a loss, in % of design, since the first record", () =>
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 40 * D1, 66.2, 83]]),
                 "−0.4 % of design since Oct 26"))
t("health trend: unchanged", () =>
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 2 * D1, 66.53, 83]]),
                 "no change since Oct 26"))
t("health trend: a replaced battery starts its own trend", () =>
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 2 * D1, 89, 90],
                                [oct26 + 4 * D1, 88.5, 90]]),
                 "\u22120.6 % of design since Oct 28"))
t("health trend: losses and gains round alike", () => {
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 2 * D1, 66.49, 83]]),
                 "no change since Oct 26")
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 2 * D1, 66.44, 83]]),
                 "\u22120.1 % of design since Oct 26")
})
t("health trend: a recalibration upwards shows as such", () =>
    assert.equal(m.healthTrend([[oct26, 66.53, 83], [oct26 + 2 * D1, 67.4, 83]]),
                 "+1 % of design since Oct 26"))

// ── Two-way sync with the KDE slider ────────────────────────────────────────
t("sync: Eco moves the slider to Power Save", () =>
    assert.equal(m.profileCommand("/h", "eco", "balanced", true), "/h --json set-profile power-saver"))
t("sync: Normal moves it to Balanced", () =>
    assert.equal(m.profileCommand("/h", "normal", "performance", true), "/h --json set-profile balanced"))
t("sync: already there, nothing to do", () =>
    assert.equal(m.profileCommand("/h", "eco", "power-saver", true), null))
t("sync: Max sets nothing, its hold does", () =>
    assert.equal(m.profileCommand("/h", "max", "balanced", true), null))
t("sync off: the slider is never touched", () =>
    assert.equal(m.profileCommand("/h", "eco", "balanced", false), null))
t("sync: a mode name from outside never reaches the shell", () =>
    assert.equal(m.profileCommand("/h", "eco; reboot", "balanced", true), null))
t("sync: leaving Max, the slider moves after max off, before eco on", () => {
    // A manual set drops Max's hold; before "max off" Max would end as if
    // the user had moved the slider.
    const p = "/h --json set-profile power-saver"
    assert.deepEqual(m.withProfile(["MAXOFF", "ECOON"], p, "max"), ["MAXOFF", p, "ECOON"])
    assert.deepEqual(m.withProfile(["MAXOFF"], "/h --json set-profile balanced", "max"),
                     ["MAXOFF", "/h --json set-profile balanced"])
})
t("sync: from Normal, the slider before eco on", () =>
    assert.deepEqual(m.withProfile(["ECOON"], "P", "normal"), ["P", "ECOON"]))
t("sync: nothing to set, the sequence as it was", () =>
    assert.deepEqual(m.withProfile(["ECOON"], null, "normal"), ["ECOON"]))
t("sync: a slider moved by the widget is followed back to the same mode", () => {
    // Our own profile write comes back through the follow path; it must not
    // pick a different mode than the one just chosen.
    assert.equal(m.followTarget("balanced", { mode: "normal" }), null)
    assert.equal(m.followTarget("power-saver", { mode: "eco" }), "eco")   // re-check only
})

// ── Fans left at full speed after Max ───────────────────────────────────────
t("fans: not at full speed, nothing to say", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "2" } }, 1000), ""))
t("fans: Max with max fans asks for it, nothing to say", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0" }, max: { fans_state: "max" } }, 1000), ""))
t("fans: left over, with the time from the last session's record", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0" }, max: null,
                                 max_last: { fans_armed_until: 1095 } }, 1000),
                 "Left at full speed after Max: back to auto in about 95 s"))
t("fans: a running auto session that is settling gives its own time", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0" },
                                 max: { fans_state: "auto", fans_armed_until: 1030 } }, 1000),
                 "Left at full speed after Max: back to auto in about 30 s"))
t("fans: no time left in the record - only what is known", () =>
    assert.match(m.fanHoldText({ fans: { pwm_enable: "0" }, max_last: { fans_armed_until: 900 } }, 1000),
                 /usually goes back to auto about 2 min after the last Max change$/))
t("fans: no Max ever ran - not blamed on Max", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0" }, max: null, max_last: null }, 1000),
                 "Full speed, not set by this widget"))
t("fans: where automatic can be written, a running Max writes it back", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0", auto_writable: true },
                                 max: { fans_state: "auto" } }, 1000),
                 "Full speed: Max puts the fans back to automatic within 30 s"))
t("fans: where automatic can be written, with Max off - how to put them back", () =>
    assert.match(m.fanHoldText({ fans: { pwm_enable: "0", auto_writable: true }, max: null,
                                 max_last: { fans_armed_until: 1095 } }, 1000),
                 /^Full speed, not set by this widget: pkexec ecomode-max fans auto/))
t("fans: Max with max fans asks for it there too, nothing to say", () =>
    assert.equal(m.fanHoldText({ fans: { pwm_enable: "0", auto_writable: true },
                                 max: { fans_state: "max" } }, 1000), ""))

// ── Battery use while asleep ────────────────────────────────────────────────
const SL = [
    [0, 80, true, "inhibit-charge", "Not charging", "sleep"],
    [31500, 80, true, "auto", "Not charging", "wake"],          // 8 h 45 min on AC
    [40000, 74, false, "auto", "Discharging", "sleep"],
    [42400, 73, false, "auto", "Discharging", "wake"],          // 40 min on battery
    [50000, 70, false, "auto", "Discharging", "sleep"],
    [60000, 60, false, "auto", "Discharging", "start"],         // never woke
]
t("sleeps: pairs, a sleep with no wake is dropped", () =>
    assert.deepEqual(m.chargeSleeps(SL).map(s => [s.secs, s.from, s.to, s.ac]),
                     [[31500, 80, 80, true], [2400, 74, 73, false]]))
const PLUGGED = [[0, 50, false, "a", "D", "sleep"], [7200, 80, true, "a", "C", "wake"]]
t("sleeps: plugged in while asleep - levels only, no rate", () =>
    assert.equal(m.lastSleepText(PLUGGED), "2 h 00 min on battery, then AC, 50 % → 80 %"))
t("drain: a sleep that ended on AC is not counted as drain", () =>
    assert.equal(m.sleepDrainText(PLUGGED.concat([
        [10000, 80, false, "a", "D", "sleep"], [13600, 79, false, "a", "D", "wake"]])),
        "1 %/h over 1 sleep on battery"))
t("last sleep: on battery, with its rate", () =>
    assert.equal(m.lastSleepText(SL), "40 min on battery, −1 % (1.5 %/h)"))
t("last sleep: on AC, the levels", () =>
    assert.equal(m.lastSleepText(SL.slice(0, 2)), "8 h 45 min on AC, 80 % → 80 %"))
t("last sleep: too short for a rate", () =>
    assert.equal(m.lastSleepText([[0, 50, false, "a", "D", "sleep"], [600, 50, false, "a", "D", "wake"]]),
                 "10 min on battery, ±0 %"))
t("drain: under an hour of sleeps on battery says nothing", () =>
    assert.equal(m.sleepDrainText(SL), ""))
t("drain: weighted by time over the sleeps on battery", () =>
    assert.equal(m.sleepDrainText(SL.concat([
        [70000, 60, false, "a", "D", "sleep"], [77200, 52, false, "a", "D", "wake"]])),
        "3.4 %/h over 2 sleeps on battery"))
t("sleeps: no history", () => assert.equal(m.lastSleepText(null), ""))

// Popup helpers: palette, watts ring, hero causes.
t("palette dark/light", () => { assert.equal(m.palette(true).cpu, "#3987e5"); assert.equal(m.palette(false).max, "#a35300") })
const R = (at, w, extra) => Object.assign({ at, cpu_w: w }, extra || {})
t("ring: dedupe, order, window", () => {
    let r = []; r = m.ringPush(r, R(1000, 10), 600); r = m.ringPush(r, R(1000, 11), 600)
    r = m.ringPush(r, R(990, 12), 600); r = m.ringPush(r, null, 600); r = m.ringPush(r, { cpu_w: 3 }, 600)
    assert.deepEqual(r.map(e => e.at), [1000])
    r = m.ringPush(r, R(1601, 9), 600); assert.deepEqual(r.map(e => e.at), [1601]) })
t("ring stats", () => assert.deepEqual(m.ringStats([R(1, 6), R(2, 24), R(3, 25.4), R(4, 10)], 25),
    { lo: 6, hi: 25, atLimitPct: 50, n: 4 }))
t("ring stats without PL1 / empty", () => { assert.equal(m.ringStats([R(1, 6)], null).atLimitPct, null); assert.equal(m.ringStats([], 25), null) })
t("gpu series gaps", () => assert.deepEqual(m.ringSeries([R(1, 5, { gpu: { state: "suspended" } }),
    R(2, 5, { gpu: { state: "active", held: true, power_w: 7.2 } }), R(3, 5, { gpu: null })], "gpu"),
    [[1, null], [2, 7.2], [3, null]]))
t("temp series from an old sampler", () => assert.deepEqual(m.ringSeries([R(1, 5)], "temp"), [[1, null]]))
t("cpu series", () => assert.deepEqual(m.ringSeries([R(1, 5), R(2, 7)], "cpu"), [[1, 5], [2, 7]]))
t("cpu scale intel / amd", () => {
    assert.deepEqual(m.cpuScale({ eff_pl1_w: 25, eff_pl2_w: 35 }, "", 30), { max: 35, pl1: 25, pl2: 35, end: "PL2 35 W" })
    assert.deepEqual(m.cpuScale({ eff_pl1_w: 130, eff_pl2_w: 130 }, "", 90).end, "130 W")
    assert.deepEqual(m.cpuScale({}, "freq", 37), { max: 50, pl1: null, pl2: null, end: "50 W" }) })
t("gpu scale", () => {
    assert.deepEqual(m.gpuScale({ limit_w: 80 }), { max: 131, base: 80, end: "of 131 W" })
    assert.deepEqual(m.gpuScale(null), { max: 131, base: 80, end: "of 131 W" }) })
t("cpu cause", () => assert.deepEqual([
    m.cpuCause(["PL1"], { cpu: { eff_pl1_w: 25 } }, 70).text, m.cpuCause(["thermal", "PL1"], {}, 96).text,
    m.cpuCause([], {}, 50).text, m.cpuCause(["PL1"], { max: { state: "paused", pause_reason: "battery" } }, 50).text, m.cpuCause(null, {}, 50).text],
    ["At the 25 W limit", "Held by heat, 96 °C", "Running free", "Paused on battery", ""]))
t("cpu cause strength", () => assert.deepEqual([
    m.cpuCause(["PL2"], { cpu: { eff_pl2_w: 35 } }, 70).strong, m.cpuCause([], {}, 50).strong, m.cpuCause(null, {}, 50).strong],
    [true, false, false]))
t("gpu cause", () => {
    const H = (name, awake, follower) => ({ name, awake, follower: !!follower })
    assert.equal(m.gpuCause({ runtime_status: "suspended", holders: [H("firefox", true)] }), "Nothing holds it")
    assert.equal(m.gpuCause({ runtime_status: "active", holders: [H("firefox", true), H("plasmashell", true, true)] }), "For firefox")
    assert.equal(m.gpuCause({ runtime_status: "active", holders: [H("firefox", true), H("blender", true)] }), "For blender and firefox")
    assert.equal(m.gpuCause({ runtime_status: "active", holders: [] }), "Nothing holds it") })
t("hero battery line", () => {
    assert.equal(m.heroBatteryLine(false, 19.4, 172), "Whole laptop 19 W from the battery, 2 h 52 min left")
    assert.equal(m.heroBatteryLine(false, 19.4, null), "Whole laptop 19 W from the battery")
    assert.equal(m.heroBatteryLine(true, 19, 172), "") })
t("cpu cause heat without a temperature", () => assert.deepEqual(
    [m.cpuCause(["thermal"], {}, null).text, m.cpuCause(["thermal"], {}, undefined).text], ["Held by heat", "Held by heat"]))
t("hero battery line without a reading", () => assert.equal(m.heroBatteryLine(false, null, 172), ""))
t("chart legend gpu", () => {
    assert.equal(m.chartLegendGpu({ gpu: { state: "active", power_w: 3 } }), "GPU")
    assert.equal(m.chartLegendGpu({ gpu: { state: "suspended" } }), "GPU asleep, no reading")
    // An empty 10-minute window says nothing about the GPU.
    assert.equal(m.chartLegendGpu(null), "No fresh reading") })

const KNOB = (id, extra) => Object.assign({ id, in_level: true, managed: false, eco_target: "1", at_eco: true }, extra)
t("eco pl1 table", () => assert.deepEqual(structuredClone(ctx.ECO_PL1), { gentle: 35, deep: 25, deepest: 20 }))
t("mode tile spec eco", () => {
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "rapl" }, { level: "deep", maxPct: 40 }), "25 W limit")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "rapl" }, { level: "gentle", maxPct: 40 }), "35 W limit")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "gentle", maxPct: 40 }), "No CPU cap")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deep", maxPct: 50 }), "Clock ceiling 50 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deepest", maxPct: 50 }), "Clock ceiling 30 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deepest", maxPct: 25 }), "Clock ceiling 25 %") })
t("mode tile spec normal", () => {
    const eco = { mode: "eco", cpu: { pl1_w: 35 }, knobs: [{ id: "rapl_pl1", saved: { "/x": "55000000" } }] }
    assert.equal(m.modeTileSpec("normal", eco, {}), "55 W, factory")
    assert.equal(m.modeTileSpec("normal", { mode: "normal", cpu: { pl1_w: 55 }, knobs: [] }, {}), "55 W, factory")
    assert.equal(m.modeTileSpec("normal", { mode: "eco", cpu: {}, knobs: [{ id: "rapl_pl1", saved: null }] }, {}), "Factory limits")
    assert.equal(m.modeTileSpec("normal", null, {}), "Factory limits") })
t("mode tile spec edge cases", () => {
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deepest" }), "Clock ceiling 30 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deepest", maxPct: "x" }), "Clock ceiling 30 %")
    assert.equal(m.modeTileSpec("normal", { mode: "eco", cpu: { pl1_w: 25 }, knobs: [{ id: "rapl_pl1" }] }, {}), "Factory limits") })
t("mode tile spec max", () => {
    assert.equal(m.modeTileSpec("max", { mode: "max", max: { state: "paused" }, cpu: { pl1_w: 130 } }, {}), "Paused")
    assert.equal(m.modeTileSpec("max", { mode: "max", max: { state: "running" }, cpu: { pl1_w: 130 } }, {}), "130 W held")
    assert.equal(m.modeTileSpec("max", { mode: "normal", cpu: { pl1_w: 55 } }, {}), "Full power")
    assert.equal(m.modeTileSpec("max", null, {}), "Full power") })
t("max unsupported text", () => {
    assert.equal(m.maxUnsupportedText({ max_supported: false, max_unsupported_reason: "no hp-wmi" }), "no hp-wmi")
    assert.equal(m.maxUnsupportedText({ max_supported: true, max_unsupported_reason: null }), "")
    assert.equal(m.maxUnsupportedText({}), "") })
t("limits sub", () => {
    const st = { lo: 6, hi: 25, atLimitPct: 43, n: 30 }
    assert.equal(m.limitsSub(st, 25, "At its 25 W sustained limit"),
        "At its 25 W sustained limit. Last 10 min 6\u201325 W, at the limit 43 % of the time.")
    assert.equal(m.limitsSub({ lo: 6, hi: 25, atLimitPct: null, n: 3 }, null, "Running free"),
        "Running free. Last 10 min 6\u201325 W.")
    assert.equal(m.limitsSub(null, 25, "Running free"), "Running free") })
t("heat severity", () => {
    assert.equal(m.heatSeverity(91, 100), "warning")
    assert.equal(m.heatSeverity(95, 100), "negative")
    assert.equal(m.heatSeverity(84, 100), "normal")
    assert.equal(m.heatSeverity(85, 100), "warning")
    assert.equal(m.heatSeverity(null, 100), "normal") })
t("heat sub", () => {
    const st = { pkg_temp_c: 66, cpu: { tjmax_c: 100 }, fans: { rpm: [3100, 3400] } }
    assert.equal(m.heatSub(st), "Fans 3100 / 3400 rpm. 34 \u00b0C below throttling.")
    assert.equal(m.heatSub({ pkg_temp_c: 66, cpu: { tjmax_c: 100 }, fans: { rpm: [0, 0] } }), "Fans stopped. 34 \u00b0C below throttling.")
    assert.equal(m.heatSub({ pkg_temp_c: 66, cpu: { tjmax_c: 100 } }), "34 \u00b0C below throttling.")
    assert.equal(m.heatSub({ cpu: { tjmax_c: 100 }, fans: { rpm: [3100] } }), "Fans 3100 rpm.") })
t("limit shares", () => {
    const ring = [{ cpu_limit: ["PL1"] }, { cpu_limit: ["PL1", "thermal"] }, { cpu_limit: [] },
                  { cpu_limit: ["PL1"] }, { cpu_w: 5 }]      // no cpu_limit: not counted
    assert.deepEqual(m.limitShares(ring), [{ name: "PL1", pct: 75 }, { name: "thermal", pct: 25 }])
    assert.deepEqual(m.limitShares([{ cpu_limit: [] }, { cpu_limit: [] }]), [])
    assert.deepEqual(m.limitShares([]), [])
    assert.deepEqual(m.limitShares(null), [])
    assert.deepEqual(m.limitShares([{ cpu_limit: ["PROCHOT"] }, { cpu_limit: ["PL2"] }, { cpu_limit: ["PL2"] }]),
        [{ name: "PL2", pct: 67 }, { name: "PROCHOT", pct: 33 }]) })
t("throttle point", () => {
    assert.equal(m.throttleAt({ board: "8BAB", cpu: { tjmax_c: 100 } }), 97)
    assert.equal(m.throttleAt({ board: "8E35", cpu: { tjmax_c: 100 } }), 100)
    assert.equal(m.throttleAt({ board: "8BAB", cpu: {} }), null)
    assert.equal(m.throttleAt({}), null) })
t("limits value", () => {
    assert.equal(m.limitsValue({ cpu: { eff_pl1_w: 25, pl1_w: 55 }, cpu_eco: "rapl" }), "PL1 25 W")
    assert.equal(m.limitsValue({ cpu: { pl1_w: 55 }, cpu_eco: "rapl" }), "PL1 55 W")
    assert.equal(m.limitsValue({ cpu: {}, cpu_eco: "freq", knobs: [] }), "")
    assert.equal(m.limitsValue({}), "") })
// A Ryzen as the helper reports it (amd-pstate): the ceiling is cpufreq's
// scaling_max_freq, the max_freq knob, in kHz.
const AMD = JSON.parse(readFileSync(new URL("qml/fixtures/amd-freq.json", import.meta.url), "utf8")).status
t("limits on AMD: the max_freq ceiling", () => {
    assert.equal(m.limitsValue(AMD), "Ceiling 2154 MHz")
    assert.deepEqual(m.limitRows(AMD), [{ label: "Clock ceiling", now: "2154 MHz", without: "5386 MHz" }]) })
t("limits on AMD: an older helper without saved_human, and outside Eco", () => {
    const k = { id: "max_freq", current_human: "2154 MHz", saved: { a: "5386028", b: "5386028" } }
    assert.deepEqual(m.limitRows({ mode: "eco", cpu_eco: "freq", knobs: [k] }),
        [{ label: "Clock ceiling", now: "2154 MHz", without: "5386 MHz" }])
    assert.deepEqual(m.limitRows({ mode: "normal", cpu_eco: "freq", knobs: [{ id: "max_freq", current_human: "5386 MHz" }] }),
        [{ label: "Clock ceiling", now: "5386 MHz", without: "5386 MHz" }]) })
t("limits on AMD: CPUs with different ceilings give no value", () => {
    const st = { mode: "normal", cpu_eco: "freq", knobs: [{ id: "max_freq", current_human: "mixed" }] }
    assert.equal(m.limitsValue(st), "")
    assert.equal(m.limitsValue({ ...st, knobs: [{ id: "max_freq", current_human: "n/a" }] }), "") })
t("limit rows", () => {
    const st = { mode: "eco", cpu_eco: "rapl", knobs: [
        { id: "rapl_pl1", current_human: "25 W", saved: { a: "55000000" } },
        { id: "rapl_pl2", current_human: "35 W", saved: { a: "130000000" } },
        { id: "max_pct", current_human: "40%", saved: { a: "100" } },
        { id: "epp", current_human: "power" }] }
    assert.deepEqual(m.limitRows(st), [
        { label: "Sustained", now: "25 W", without: "55 W" },
        { label: "Bursts", now: "35 W", without: "130 W" },
        { label: "Clock ceiling", now: "40 %", without: "100 %" }])
    assert.deepEqual(m.limitRows({ ...st, mode: "normal" }).map(r => r.without), ["25 W", "35 W", "40 %"])
    assert.deepEqual(m.limitRows({}), []) })
t("ec line", () => {
    const max = { board: "8BAB", mode: "max", max: { state: "active", last_tick: 1000 } }
    assert.equal(m.ecLine(max, 1012), "EC 44 W fallback: held off, keep-alive 12 s ago")
    assert.equal(m.ecLine({ ...max, max: { state: "active" } }, 1012), "EC 44 W fallback: held off")
    assert.equal(m.ecLine({ ...max, max: { state: "paused" } }, 1012), "EC 44 W fallback: not held off while paused")
    assert.equal(m.ecLine({ board: "8BAB", mode: "eco" }, 0), "")
    const a = m.ecLine({ board: "8A17", mode: "normal" }, 0)
    assert.ok(a.indexOf("caps the CPU at 45 W") > 0)
    assert.equal(m.ecLine({ ...max, board: "8A17" }, 1012), a) })
t("fan control text", () => {
    assert.equal(m.fanControlText({}), "the laptop's own curve")
    assert.equal(m.fanControlText({ mode: "max", max: { state: "active", fans: "max", fans_state: "max" } }), "Max: fans at full speed")
    assert.equal(m.fanControlText({ mode: "max", max: { state: "active", fans: "boost", fans_state: "auto" } }), "Max: fans on Boost")
    assert.equal(m.fanControlText({ mode: "max", max: { state: "active", fans: "auto" } }), "Max: the laptop's own curve")
    assert.equal(m.fanControlText({ mode: "max", max: { state: "paused", fans: "max" } }), "the laptop's own curve") })
t("heat sub counts down to the throttle point", () => {
    assert.equal(m.heatSub({ board: "8BAB", pkg_temp_c: 66, cpu: { tjmax_c: 100 } }), "31 \u00b0C below throttling.") })
t("heat sub adds the fan driver note", () => {
    const st = { pkg_temp_c: 66, cpu: { tjmax_c: 100 }, fans: { rpm: [3100], zeroes_fans: true } }
    assert.equal(m.heatSub(st), "Fans 3100 rpm. 34 \u00b0C below throttling. Fans may stop after profile changes.")
    assert.equal(m.heatSub({ fans: { zeroes_fans: true } }), "Fans may stop after profile changes.") })
t("heat sub says the fan watch is off until reboot", () => {
    const st = { pkg_temp_c: 66, cpu: { tjmax_c: 100 }, fans: { rpm: [0, 0] },
                 fan_stall: { state: "unreadable", temp_c: 88, at: 0 } }
    assert.equal(m.heatSub(st), "Fans stopped. 34 \u00b0C below throttling. Fan watch off until reboot.")
    assert.equal(m.heatSub({ fan_stall: { state: "unreadable" } }), "Fan watch off until reboot.")
    for (const state of ["checking", "stalled", "released"])
        assert.equal(m.heatSub({ fan_stall: { state, temp_c: 90, at: 0 } }), "", state)
    assert.equal(m.heatSubLines({}), 1)
    assert.equal(m.heatSubLines({ fan_stall: { state: "unreadable" } }), 2)
    assert.equal(m.heatSubLines({ fans: { zeroes_fans: true } }), 2) })
t("alert for", () => {
    const st = { fan_stall: { state: "stalled", temp_c: 78, at: 1795750941 } }
    const a = m.alertFor({ actionError: "Authentication was cancelled", pendingMode: "max", mode: "eco", st: {}, nowSec: 0 })
    assert.deepEqual(a, { kind: "error", retry: true,
        text: "Max didn't start: authentication was cancelled. Nothing changed. Eco is still on." })
    const b = m.alertFor({ actionError: "boom.", pendingMode: "", mode: "normal", st: {}, nowSec: 0 })
    assert.deepEqual(b, { kind: "error", retry: false,
        text: "The change didn't apply: boom." })
    assert.equal(m.alertFor({ actionError: "Busy", pendingMode: "eco", mode: "normal", st: {}, nowSec: 0 }).text,
        "Eco didn't turn on: busy. Nothing changed. Normal is still on.")
    assert.equal(m.alertFor({ actionError: "Busy", pendingMode: "normal", mode: "max", st: {}, nowSec: 0 }).text,
        "Normal didn't apply: busy. Nothing changed. Max is still on.")
    assert.deepEqual(m.alertFor({ statusError: "timeout", mode: "eco", st: {}, nowSec: 0 }),
        { kind: "error", text: "Status could not be read: timeout", retry: false })
    const c = m.alertFor({ mode: "eco", st, nowSec: 0 })
    assert.equal(c.kind, "stall"); assert.equal(c.retry, false)
    assert.ok(c.text.startsWith("Fans had stopped at 78 \u00b0C ("), c.text)
    assert.ok(c.text.includes("). The fan watch runs them at full speed"), c.text)
    assert.equal(m.alertFor({ mode: "eco", st: {}, nowSec: 0 }), null)
    assert.equal(m.alertFor({ mode: "eco", st: null, nowSec: 0 }), null) })
t("mode for key", () => assert.deepEqual(["1", "2", "3", "4", "", "a"].map(m.modeForKey),
    ["eco", "normal", "max", null, null, null]))
t("open sections", () => {
    assert.deepEqual(structuredClone(ctx.SECTION_IDS), ["gpuHolder", "limits", "heat", "gpu", "battery", "eco"])
    assert.deepEqual(m.openSet("bogus,heat"), ["heat"])
    assert.deepEqual(m.openSet(""), [])
    assert.deepEqual(m.openSet("heat,limits"), ["heat", "limits"])
    assert.equal(m.toggleOpen("battery", "limits"), "battery,limits")
    assert.equal(m.toggleOpen("battery,limits", "battery"), "limits")
    assert.equal(m.toggleOpen("", "heat"), "heat")
    assert.equal(m.toggleOpen("heat", "bogus"), "heat") })
t("eco changes value", () => {
    const st = { knobs: [KNOB("a"), KNOB("b"), KNOB("c", { at_eco: false }), KNOB("d", { managed: true }),
                         KNOB("e", { in_level: false }), KNOB("f", { eco_target: null }), KNOB("g")] }
    assert.equal(m.ecoChangesValue(st), "3 in place")
    assert.equal(m.ecoChangesValue({ knobs: [] }), "0 in place")
    assert.equal(m.ecoChangesValue(null), "0 in place") })

// ── battery summary, week rows, drain ──
const hat = (d, h, mi = 0) => new Date(2026, 10, d, h, mi).getTime() / 1000
// [t, cap, ac, mode, status, event, power]
const HR = (t, cap, ac, status, event = null, power) => {
    const r = [t, cap, ac, ac ? "inhibit-charge" : "auto", status, event]
    if (power !== undefined) r.push(power)
    return r
}
const HNOW = hat(11, 9)
const HDAY = [
    HR(hat(10, 9), 80, false, "Discharging", "unplug", "eco"),
    HR(hat(10, 11), 66, false, "Discharging", null, "eco"),
    HR(hat(10, 12, 30), 52, true, "Charging", "plug", "eco"),
    HR(hat(10, 13, 40), 80, true, "Not charging", "stop", "eco"),
    HR(hat(10, 15), 80, true, "Not charging", null, "eco"),    // the service writes hourly at least
    HR(hat(10, 17), 80, true, "Not charging", null, "eco"),
    HR(hat(10, 19), 80, true, "Not charging", null, "eco"),
    HR(hat(10, 21), 80, true, "Not charging", null, "eco"),
    HR(hat(10, 22, 10), 80, true, "Not charging", "sleep", "eco"),
    HR(hat(11, 6), 80, true, "Not charging", "wake", "eco"),
    HR(hat(11, 8), 80, true, "Not charging", null, "eco"),
]
t("summaryFacts, 24 h", () => {
    assert.deepEqual(m.summaryFacts(m.batterySummary(HDAY, HNOW, 24, 80), 24, 80), [
        ["On battery", "3 h 30 min", "\u221228 %"],
        ["Charged", "52 \u2192 80 %", "in 1 h 10 min"],
        ["Asleep", "7 h 50 min on AC", "held at 80 %"],
        ["Held at 80 %", "11 h 30 min", "not charging"]]) })
t("summaryFacts, 168 h", () => {
    const sum = { onBattery: { secs: 17.5 * 3600, pct: 181 }, charged: { from: 52, to: 80, secs: 4200 },
                  asleep: { secs: 55 * 3600, ac: null, held: false, battSecs: 3600 },
                  held: { secs: 78 * 3600 } }
    assert.deepEqual(m.summaryFacts(sum, 168, 80), [
        ["On battery", "17 h 30 min", "\u2212181 % in 7 days"],
        ["Charged to 100 %", "never", "care held it"],
        ["Asleep", "55 h", "1 h on battery"],
        ["Held at 80 %", "78 h", "not charging"]]) })
t("empty history says none", () => {
    const f = m.summaryFacts(m.batterySummary([], HNOW, 24, 80), 24, 80)
    assert.deepEqual(f.map(r => r[1]), ["none", "none", "none", "none"]) })
t("spans: states and sleep", () => {
    const sp = m.batterySpans(HDAY, HNOW)
    assert.deepEqual(sp.map(s => s.state), ["battery", "battery", "charging", "held", "held", "held", "held", "held", "asleep", "held", "held"])
    const sl = sp.find(s => s.state === "asleep")
    assert.equal(sl.b - sl.a, 7 * 3600 + 3000) })
t("a gap is not battery time and not drain", () => {
    const rows = [HR(hat(10, 9), 80, false, "Discharging", null, "eco"),
                  HR(hat(10, 10), 74, false, "Discharging", null, "eco"),
                  HR(hat(10, 15), 40, false, "Discharging", null, "eco"),
                  HR(hat(10, 16), 34, false, "Discharging", null, "eco")]
    const sum = m.batterySummary(rows, hat(10, 16), 24, 80)
    assert.equal(sum.onBattery.secs, 2 * 3600)
    assert.equal(sum.onBattery.pct, 12)
    const d = m.drainPerMode(rows, hat(10, 16))
    assert.equal(d.eco.hours, 2)
    assert.equal(d.eco.pctPerHour, -6) })
t("before a service start a span ends an hour after its row at most", () => {
    // Shut down at 22:30 held at 80 %, booted at 00:00: the 1.5 h off are not held time.
    const rows = [HR(hat(10, 21, 30), 80, true, "Not charging", null, "eco"),
                  HR(hat(10, 22, 30), 80, true, "Not charging", null, "eco"),
                  HR(hat(11, 0), 79, true, "Not charging", "start", "eco"),
                  HR(hat(11, 1), 79, true, "Not charging", null, "eco")]
    const sp = m.batterySpans(rows, hat(11, 1))
    const cut = sp.find(s => s.a === hat(10, 22, 30))
    assert.equal(cut.b, hat(10, 23, 30))
    assert.equal(cut.capB, null, "no reading at its end: drawn flat")
    assert.deepEqual(m.spanLine(sp, hat(10, 22, 30), hat(11, 1)).map(l => [l.a, l.b, l.capA, l.capB]),
        [[hat(10, 22, 30), hat(10, 23, 30), 80, 80], [hat(11, 0), hat(11, 1), 79, 79]])
    assert.equal(m.batterySummary(rows, hat(11, 1), 24, 80).held.secs, 3 * 3600)
    // A start within the hour ends the span at the start, as any row does.
    const quick = [HR(hat(10, 22, 30), 80, true, "Not charging", null, "eco"),
                   HR(hat(10, 22, 50), 80, true, "Not charging", "start", "eco")]
    const q = m.batterySpans(quick, hat(10, 23))
    assert.equal(q[0].b, hat(10, 22, 50))
    assert.equal(q[0].capB, 80)
    // Three hours off: still the hour, where the gap rule alone drew nothing.
    const long = [HR(hat(10, 9), 70, false, "Discharging", null, "eco"),
                  HR(hat(10, 12), 60, false, "Discharging", "start", "eco")]
    const l = m.batterySpans(long, hat(10, 12))
    assert.equal(l.length, 1)
    assert.equal(l[0].b - l[0].a, 3600) })
t("damaged row and backwards clock are skipped", () => {
    const rows = [HR(hat(10, 9), 80, false, "Discharging", null, "eco"), null,
                  HR(hat(10, 10), 74, false, "Discharging", null, "eco"),
                  HR(hat(10, 8), 10, false, "Discharging", null, "eco"),
                  HR(hat(10, 11), 68, false, "Discharging", null, "eco")]
    const sp = m.batterySpans(rows, hat(10, 11))
    assert.equal(sp.length, 2)
    assert.equal(m.batterySummary(rows, hat(10, 11), 24, 80).onBattery.pct, 12) })
t("chartYMin", () => {
    assert.equal(m.chartYMin([HR(0, 52, true, "Charging"), HR(1, 80, true, "Charging")]), 40)
    assert.equal(m.chartYMin([HR(0, 5, false, "Discharging")]), 0)
    assert.equal(m.chartYMin([HR(0, 100, true, "Charging")]), 40)
    assert.equal(m.chartYMin([]), 0) })
t("chartEvents", () => {
    const ev = m.chartEvents(HDAY, HNOW)
    assert.deepEqual(ev.map(e => [e.kind, e.t]), [["unplug", hat(10, 9)], ["plug", hat(10, 12, 30)],
        ["low", hat(10, 12, 30)], ["stop", hat(10, 13, 40)], ["now", HNOW]].sort((a, b) => a[1] - b[1]))
    assert.equal(ev.find(e => e.kind === "low").label, "52 %")
    const mode = m.chartEvents([HR(hat(10, 9), 80, false, "Discharging", "mode", "max"),
                                HR(hat(10, 9, 5), 80, true, "Charging", "mode")], hat(10, 9, 6))
    assert.equal(mode.filter(e => e.kind === "mode").length, 1)
    assert.equal(m.chartEvents(HDAY, HNOW + 5 * 3600).some(e => e.kind === "now"), false) })
t("weekRows", () => {
    const w = m.weekRows(HDAY, HNOW)
    assert.equal(w.length, 7)
    assert.deepEqual(w.map(r => r.today), [false, false, false, false, false, false, true])
    assert.equal(w[5].label, ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][new Date(2026, 10, 10).getDay()])
    assert.equal(w[5].used, 28)
    assert.equal(w[5].series.length, 9)
    assert.equal(w[6].used, null)
    assert.equal(w[0].used, null)
    assert.deepEqual(w[0].spans, []) })
t("drainPerMode", () => {
    const rows = [HR(hat(10, 9), 80, false, "Discharging", null, "eco"),
                  HR(hat(10, 10), 74, false, "Discharging", null, "eco"),
                  HR(hat(10, 11), 68, false, "Discharging", null, "normal"),
                  HR(hat(10, 12), 60, false, "Discharging", "sleep", "normal"),
                  HR(hat(10, 14, 10), 55, false, "Discharging", "wake", "normal")]
    const d = m.drainPerMode(rows, hat(10, 14, 10))
    assert.equal(d.eco.pctPerHour, -6)
    assert.equal(d.eco.hours, 2)
    assert.equal(d.normal.pctPerHour, -8)
    assert.equal(d.max, null)
    assert.equal(m.drainText(d.asleep.pctPerHour), "\u22122.3 %/h") })
t("drainPerMode without power: no mode, asleep still counted", () => {
    const rows = [HR(hat(10, 9), 80, false, "Discharging", null),
                  HR(hat(10, 10), 74, false, "Discharging", "sleep"),
                  HR(hat(10, 13), 68, false, "Discharging", "wake")]
    const d = m.drainPerMode(rows, hat(10, 13))
    assert.equal(d.eco, null)
    assert.equal(d.asleep.pctPerHour, -2)
    assert.equal(d.asleep.hours, 3) })
t("168 h Charged row makes no claim without data", () => {
    const week = (rows) => m.summaryFacts(m.batterySummary(rows, HNOW, 168, 80), 168, 80)[1]
    assert.deepEqual(week([]), ["Charged to 100 %", "never", "no charging logged"])
    const noCharge = [HR(hat(10, 9), 80, true, "Not charging", null, "eco"),
                      HR(hat(10, 11), 80, true, "Not charging", null, "eco")]
    assert.deepEqual(week(noCharge), ["Charged to 100 %", "never", "no charging logged"])
    assert.deepEqual(week(HDAY), ["Charged to 100 %", "never", "care held it"])
    const noHold = [HR(hat(10, 9), 50, true, "Charging", null, "eco"),
                    HR(hat(10, 10), 70, false, "Discharging", null, "eco"),
                    HR(hat(10, 11), 65, false, "Discharging", null, "eco")]
    assert.deepEqual(week(noHold), ["Charged to 100 %", "never", ""]) })
t("a missing stop is not printed", () => {
    assert.equal(m.careLine(undefined), "")
    assert.equal(m.careLine("x"), "")
    assert.equal(m.careLine(NaN), "")
    const f = m.summaryFacts(m.batterySummary(HDAY, HNOW, 24, 80), 24, undefined)
    assert.equal(f[3][0], "Held on AC")
    assert.equal(f[2][2], "")
    assert.equal(m.summaryFacts(m.batterySummary(HDAY, HNOW, 24, 80), 24, null)[3][0], "Held on AC") })
t("drainText, drainHint, careLine", () => {
    assert.equal(m.drainText(-6.46), "\u22126.5 %/h")
    assert.equal(m.drainText(null), "")
    const hint = "Asleep on battery costs almost as much as Eco awake: this laptop sleeps in s2idle."
    assert.equal(m.drainHint({ eco: { pctPerHour: -5 }, asleep: { pctPerHour: -3 } }), hint)
    assert.equal(m.drainHint({ eco: { pctPerHour: -5 }, asleep: { pctPerHour: -2.9 } }), "")
    assert.equal(m.drainHint({ eco: null, asleep: { pctPerHour: -3 } }), "")
    assert.equal(m.careLine(80), "Stops charging at 80 %, resumes at 75 %, also while asleep on AC.") })

// ---- Task 4: GPU lanes, holders, fix command
const GCLK = (h, mn) => new Date(2026, 10, 27, h, mn).getTime() / 1000
const G_DAY = GCLK(0, 0), G_NOW = GCLK(13, 30)
const G_LOG = { now: G_NOW, boot: GCLK(0, 0), recording: true, events: [
    { t: GCLK(7, 30), awake: true, holders: [{ pid: 1, name: "firefox" }] },
    { t: GCLK(8, 10), awake: false },
    { t: GCLK(12, 0), awake: true, holders: [{ pid: 2, name: "blender" }, { pid: 1, name: "firefox" }] }] }
t("gpuLanes: segments, totals, live", () => {
    const L = m.gpuLanes(G_LOG, G_NOW, G_DAY)
    assert.equal(L.since, GCLK(7, 30))
    assert.equal(L.total, 40 * 60 + 90 * 60)
    const ff = L.lanes.find(l => l.name === "firefox"), bl = L.lanes.find(l => l.name === "blender")
    assert.deepEqual(ff.segs, [{ a: GCLK(7, 30), b: GCLK(8, 10), live: false },
                               { a: GCLK(12, 0), b: G_NOW, live: true }])
    assert.equal(ff.total, 130 * 60)
    assert.deepEqual(bl.segs, [{ a: GCLK(12, 0), b: G_NOW, live: true }])
    assert.deepEqual(m.gpuLanes(null, G_NOW, G_DAY), { since: null, total: 0, lanes: [] })
    assert.equal(m.gpuLanes(G_LOG, G_NOW, GCLK(9, 0)).since, GCLK(9, 0)) })
t("gpuLanes: a holder dropped while the GPU stays awake ends there", () => {
    const L = m.gpuLanes({ events: [
        { t: 100, awake: true, holders: [{ name: "a" }, { name: "b" }] },
        { t: 200, awake: true, holders: [{ name: "a" }] }] }, 300, 0)
    assert.deepEqual(L.lanes.find(l => l.name === "b").segs, [{ a: 100, b: 200, live: false }])
    assert.equal(L.total, 200) })
t("gpuLanes: card asleep with a stale awake log ends the open stretch at the last event, none live", () => {
    const log = { events: [
        { t: 100, awake: true, holders: [{ name: "a" }] },
        { t: 200, awake: true, holders: [{ name: "a" }] }] }
    const L = m.gpuLanes(log, 900, 0, false)
    assert.deepEqual(L.lanes[0].segs, [{ a: 100, b: 200, live: false }])
    assert.equal(L.total, 100)
    const A = m.gpuLanes(log, 900, 0)
    assert.equal(A.lanes[0].segs[0].live, true)
    assert.equal(A.total, 800) })
t("lastWoken", () => {
    assert.deepEqual(m.lastWoken(G_LOG, G_NOW), { names: ["firefox"], from: GCLK(7, 30), to: GCLK(8, 10) })
    assert.equal(m.lastWoken({ events: [{ t: 1, awake: true, holders: [] }] }, 5), null)
    assert.equal(m.lastWoken(null, 5), null) })
t("gpuAsleepSub", () => {
    const off = "Asleep. Turn on \"Show watts\" to record who wakes it."
    assert.equal(m.gpuAsleepSub(null, G_NOW), off)
    assert.equal(m.gpuAsleepSub({ recording: false, events: [] }, G_NOW), off)
    const log = { recording: true, events: [
        { t: GCLK(19, 12), awake: true, holders: [{ name: "firefox" }] },
        { t: GCLK(19, 30), awake: false }] }
    assert.equal(m.gpuAsleepSub(log, GCLK(20, 0)),
        "Asleep since 19:30. Last woken by firefox, 19:12\u201319:30. Awake 18 min today.")
    assert.equal(m.gpuAsleepSub({ recording: true, events: [] }, GCLK(20, 0)), "Asleep.") })
t("gpuAsleepSub: a stale log (last event awake, card asleep) counts nothing up to now", () => {
    const log = { recording: true, events: [
        { t: GCLK(19, 12), awake: true, holders: [{ name: "firefox" }] },
        { t: GCLK(19, 30), awake: false },
        { t: GCLK(19, 50), awake: true, holders: [{ name: "firefox" }] }] }
    // 18 min from the finished period; the open one ends at its own last event.
    assert.equal(m.gpuAsleepSub(log, GCLK(21, 0)),
        "Asleep. Last woken by firefox, 19:12\u201319:30. Awake 18 min today.")
    // Only a live period and nothing else: no invented number.
    assert.equal(m.gpuAsleepSub({ recording: true, events: [
        { t: GCLK(19, 50), awake: true, holders: [{ name: "firefox" }] }] }, GCLK(21, 0)), "Asleep.") })
t("keepers and keptAwakeTitle", () => {
    const hs = [{ name: "steam", awake: true }, { name: "blender", awake: true },
                { name: "firefox", awake: true }, { name: "Xwayland", awake: false },
                { name: "gamescope", awake: true, follower: true }]
    assert.equal(m.keepers(hs).length, 3)
    assert.equal(m.keptAwakeTitle(hs.slice(2, 3)), "Kept awake by firefox")
    assert.equal(m.keptAwakeTitle(hs.slice(1, 3)), "Kept awake by blender and firefox")
    assert.equal(m.keptAwakeTitle(hs), "Kept awake by blender, firefox and steam")
    assert.equal(m.keptAwakeTitle([]), "")
    assert.equal(m.gpuCause({ runtime_status: "active", holders: hs }), "For blender, firefox and steam") })
t("factoryPl1: Max does not report its own limit as factory", () => {
    assert.equal(m.factoryPl1({ mode: "max", cpu: { pl1_w: 130 } }), null)
    assert.equal(m.factoryPl1({ mode: "normal", cpu: { pl1_w: 130 } }), 130)
    assert.equal(m.modeTileSpec("normal", { mode: "max", cpu: { pl1_w: 130 } }, {}), "Factory limits") })
t("holderReason", () => {
    assert.equal(m.holderReason({ egl_nvidia: true, has_context: false }),
        "It loaded NVIDIA\u2019s EGL library but draws on the Intel GPU.")
    assert.equal(m.holderReason({ has_context: true, note: "x" }), "Rendering on the GPU.")
    assert.equal(m.holderReason({ note: "compute job" }), "Compute job.")
    assert.equal(m.holderReason({ note: "Already done." }), "Already done.")
    assert.equal(m.holderReason({}), "Holds the GPU open.") })
t("holderSub", () => {
    const h = { name: "firefox", started: GCLK(13, 0), egl_nvidia: true, has_context: false }
    const log = { events: [{ t: GCLK(13, 22), awake: true, holders: [{ name: "firefox" }] }] }
    const r = "It loaded NVIDIA\u2019s EGL library but draws on the Intel GPU."
    assert.equal(m.holderSub(h, log, G_NOW, 5.5, 50, true), "For 8 min. " + r + " About 11 % of the battery per hour.")
    assert.equal(m.holderSub(h, log, G_NOW, 5.5, 50, false), "For 8 min. " + r)
    assert.equal(m.holderSub(h, log, G_NOW, 5.5, null, true), "For 8 min. " + r)
    assert.equal(m.holderSub({ has_context: true, started: GCLK(13, 25) }, log, G_NOW, 0, 50, true), "For 5 min. Rendering on the GPU.")
    assert.equal(m.holderSub({ has_context: true }, null, G_NOW), "Rendering on the GPU.") })
t("holderSub: another holder joining does not reset the minutes", () => {
    const log = { events: [
        { t: GCLK(13, 0), awake: true, holders: [{ name: "firefox" }] },
        { t: GCLK(13, 5), awake: true, holders: [{ name: "firefox" }, { name: "blender" }] }] }
    assert.equal(m.holderSub({ name: "firefox", has_context: true }, log, G_NOW), "For 30 min. Rendering on the GPU.")
    assert.equal(m.holderSub({ name: "blender", has_context: true }, log, G_NOW), "For 25 min. Rendering on the GPU.")
    assert.equal(m.holderSub({ name: "steam", has_context: true }, log, G_NOW), "For 30 min. Rendering on the GPU.") })
t("withDeepGpu: a plain status takes the last --deep facts, keeps its own state", () => {
    const deep = { deep: true, runtime_status: "suspended", holders: [{ pid: 1, name: "Xwayland", awake: false }],
                   holders_complete: false, egl_overrides: ["org.a.b"], powerd: false, gpu: null, power_w: null,
                   displays: ["eDP-1"], suspended_ms: 1 }
    const plain = { mode: "eco", dgpu: { deep: false, runtime_status: "suspended", holders: [], gpu: null,
                                         power_w: null, powerd: null, displays: [], suspended_ms: 9 } }
    const out = m.withDeepGpu(plain, deep)
    assert.deepEqual(out.dgpu.holders, deep.holders)
    assert.deepEqual(out.dgpu.egl_overrides, ["org.a.b"])
    assert.equal(out.dgpu.powerd, false)
    assert.equal(out.dgpu.holders_complete, false)
    assert.equal(out.dgpu.deep, false, "still a plain status")
    assert.deepEqual(out.dgpu.displays, [], "sysfs facts stay the status's own")
    assert.equal(out.dgpu.suspended_ms, 9)
    assert.equal(out.mode, "eco")
    assert.equal(plain.dgpu.powerd, null, "the status itself is left alone") })
t("withDeepGpu: a --deep status, or nothing kept, is the status itself", () => {
    const st = { dgpu: { deep: true, holders: [{ name: "a" }] } }
    assert.deepEqual(m.withDeepGpu(st, { deep: true, holders: [] }), st)
    const plain = { dgpu: { deep: false, holders: [] } }
    assert.deepEqual(m.withDeepGpu(plain, null), plain)
    assert.deepEqual(m.withDeepGpu({}, { deep: true, holders: [] }), {})
    // A helper from before egl_overrides: the key stays out.
    assert.equal("egl_overrides" in m.withDeepGpu(plain, { deep: true, holders: [] }).dgpu, false) })
t("alsoOpen", () => {
    assert.equal(m.alsoOpen([{ name: "Xwayland", awake: false }, { name: "a", awake: true }]),
        "Xwayland (display only, does not keep it awake)")
    assert.equal(m.alsoOpen([{ name: "a", awake: true }]), "") })
t("validAppId rejects anything that is not a reverse-DNS id", () => {
    assert.equal(m.validAppId("org.mozilla.firefox"), true)
    for (const bad of ["org.foo.bar; rm -rf ~", "--reset", "-x.y.z", "org.mozilla", "org.9x.app",
                       "a.b." + "c".repeat(252), "", null, undefined, 5, "a.b.c\n", "a.b.c d"])
        assert.equal(m.validAppId(bad), false, String(bad)) })
t("flatpakFixable", () => {
    const f = { app: "org.mozilla.firefox", has_context: false, egl_nvidia: true, mesa_egl: "/x" }
    assert.equal(m.flatpakFixable(f), true)
    assert.equal(m.flatpakFixable({ ...f, mesa_egl: "" }), false)
    assert.equal(m.flatpakFixable({ ...f, has_context: null }), false)
    assert.equal(m.flatpakFixable({ ...f, app: "x; y" }), false) })
t("gpuFixCommand and GPU_LOG_COMMAND", () => {
    assert.equal(m.gpuFixCommand("/h", "set", "org.mozilla.firefox"), "/h --json gpu-fix set org.mozilla.firefox")
    assert.equal(m.gpuFixCommand("/h", "undo", "org.mozilla.firefox"), "/h --json gpu-fix undo org.mozilla.firefox")
    assert.equal(m.gpuFixCommand("/h", "rm", "org.mozilla.firefox"), null)
    assert.equal(m.gpuFixCommand("/h", "set", "org.foo.bar; rm -rf ~"), null)
    assert.equal(m.gpuFixCommand("/h", "set", "--reset"), null)
    assert.equal(m.GPU_LOG_COMMAND("/h"), "/h --json gpu-log --hours 24") })

// ---- Task 13: Battery section
const BAT = (o) => ({ capacity: 80, status: "Not charging", charge_mode: "inhibit-charge",
                      limit: { stop: 80 }, health_pct: 80, minutes_left: null, ...o })
t("batterySub: held, charging, discharging", () => {
    assert.equal(m.batterySub(BAT()), "Held at 80 %, running from the adapter. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ capacity: 77 })), "Held at 77 %, running from the adapter. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ status: "Charging", charge_mode: "auto", capacity: 50, minutes_left: 43 })),
                 "Charging, 43 min to 80 %. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ status: "Discharging", charge_mode: "auto", capacity: 64, minutes_left: 172 })),
                 "On battery, 2 h 52 min left. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ status: "Discharging", minutes_left: null, health_pct: null })), "On battery.") })
t("batterySub: care off never says held", () => {
    const off = { limit: null, charge_mode: "auto" }
    assert.equal(m.batterySub(BAT({ ...off, status: "Charging", capacity: 86 })), "Charging to 100 %. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ ...off, status: "Charging", minutes_left: 24 })), "Charging, 24 min to 100 %. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ ...off, status: "Full", capacity: 100 })), "Full, running from the adapter. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ ...off, status: "Not charging" })), "Not charging, running from the adapter. Health 80 % of design.")
    assert.equal(m.batterySub(BAT({ ...off, status: "", health_pct: undefined })), "")
    assert.equal(m.batterySub(null), "") })
t("batteryState colours the meter", () => {
    assert.equal(m.batteryState(BAT({ status: "Charging" })), "charging")
    assert.equal(m.batteryState(BAT({ status: "Discharging" })), "battery")
    assert.equal(m.batteryState(BAT()), "held")
    assert.equal(m.batteryState(BAT({ status: "Full", limit: null })), "held")
    assert.equal(m.batteryState(null), "held") })
t("drainHint stays quiet when nothing drains", () => {
    assert.equal(m.drainHint({ eco: { pctPerHour: 0 }, asleep: { pctPerHour: 0 } }), "")
    assert.equal(m.drainHint({ eco: { pctPerHour: -5 }, asleep: { pctPerHour: 0 } }), "")
    assert.equal(m.drainHint({ eco: { pctPerHour: 0 }, asleep: { pctPerHour: -1 } }), "")
    assert.equal(m.drainHint({ eco: null, asleep: null }), "") })
t("spanLine clips spans and interpolates the charge", () => {
    const sp = m.batterySpans(HDAY, HNOW)
    const line = m.spanLine(sp, hat(10, 10), hat(10, 13))
    assert.deepEqual(line[0], { a: hat(10, 10), b: hat(10, 11), capA: 73, capB: 66, asleep: false })
    assert.deepEqual(line[1], { a: hat(10, 11), b: hat(10, 12, 30), capA: 66, capB: 52, asleep: false })
    assert.equal(line[2].a, hat(10, 12, 30)); assert.equal(line[2].b, hat(10, 13))
    assert.equal(line.length, 3)
    const night = m.spanLine(sp, hat(10, 22), hat(11, 7))
    assert.deepEqual(night.map(s => s.asleep), [false, true, false])
    // The last span has no row after it: flat to its end.
    const last = m.spanLine(sp, hat(11, 8), HNOW)
    assert.deepEqual(last, [{ a: hat(11, 8), b: HNOW, capA: 80, capB: 80, asleep: false }])
    assert.deepEqual(m.spanLine([], 0, 1), []) })
t("stateBlocks merges what the strip shows as one", () => {
    const b = m.stateBlocks(m.batterySpans(HDAY, HNOW), HNOW - 86400, HNOW)
    assert.deepEqual(b.map(x => x.state), ["battery", "charging", "held", "asleep", "held"])
    assert.deepEqual([b[0].a, b[0].b], [hat(10, 9), hat(10, 12, 30)])
    assert.deepEqual([b[2].a, b[2].b], [hat(10, 13, 40), hat(10, 22, 10)])
    // A gap splits a state in two.
    const gap = [HR(hat(10, 9), 80, true, "Not charging"), HR(hat(10, 10), 80, true, "Not charging"),
                 HR(hat(10, 15), 80, true, "Not charging"), HR(hat(10, 16), 80, true, "Not charging")]
    assert.equal(m.stateBlocks(m.batterySpans(gap, hat(10, 16)), hat(10, 0), hat(10, 16)).length, 2)
    // Clipped to the window.
    const c = m.stateBlocks(m.batterySpans(HDAY, HNOW), hat(10, 10), hat(10, 11))
    assert.deepEqual(c, [{ a: hat(10, 10), b: hat(10, 11), state: "battery" }]) })
t("weekRows carry the day and its line", () => {
    const w = m.weekRows(HDAY, HNOW)
    assert.equal(w[5].a, hat(10, 0)); assert.equal(w[5].b, hat(11, 0))
    assert.equal(w[5].line[0].a, hat(10, 9))
    assert.equal(w[5].line[0].capA, 80)
    assert.ok(w[5].line.some(s => s.asleep))
    assert.deepEqual(w[0].line, []) })
t("weekUsedText", () => {
    assert.equal(m.weekUsedText({ used: 28, spans: [{}] }), "−28 %")
    assert.equal(m.weekUsedText({ used: 0, spans: [{}] }), "0 %")
    assert.equal(m.weekUsedText({ used: null, spans: [{}] }), "on AC")
    assert.equal(m.weekUsedText({ used: null, spans: [] }), "no data") })
t("drainRows: bars against the largest, a reason for nulls", () => {
    const r = m.drainRows({ eco: { pctPerHour: -6.5, hours: 2 }, normal: { pctPerHour: -13, hours: 1 },
                            max: null, asleep: { pctPerHour: -3.25, hours: 9 } })
    assert.deepEqual(r.map(x => x.id), ["eco", "normal", "max", "asleep"])
    assert.deepEqual(r.map(x => x.name), ["Eco", "Normal", "Max", "Asleep"])
    assert.deepEqual(r.map(x => x.frac), [0.5, 1, 0, 0.25])
    assert.deepEqual(r.map(x => x.text), ["−6.5 %/h", "−13.0 %/h", "not enough time on battery yet", "−3.3 %/h"])
    assert.equal(r[2].value, null)
    const z = m.drainRows({ eco: { pctPerHour: 0, hours: 1 }, normal: null, max: null, asleep: null })
    assert.equal(z[0].frac, 0)
    assert.equal(z[0].text, "0.0 %/h", "never −0")
    assert.deepEqual(m.drainRows(null).map(x => x.frac), [0, 0, 0, 0]) })
t("batteryTip: time, charge, state and mode, the event nearby", () => {
    const sp = m.batterySpans(HDAY, HNOW), ev = m.chartEvents(HDAY, HNOW)
    assert.equal(m.batteryTip(sp, ev, hat(10, 10), 600), "10:00\n73 % · on battery, Eco")
    assert.equal(m.batteryTip(sp, ev, hat(10, 12, 35), 600),
                 "12:35\n54 % · charging, Eco\nPlugged in at 52 %")
    assert.equal(m.batteryTip(sp, ev, hat(10, 13, 40), 600),
                 "13:40\n80 % · held on AC, Eco\nCharging stopped at 80 %")
    assert.equal(m.batteryTip(sp, ev, hat(10, 9, 2), 600),
                 "09:02\n80 % · on battery, Eco\nUnplugged at 80 %")
    assert.equal(m.batteryTip(sp, ev, hat(10, 22, 12), 600),
                 "22:12\n80 % · asleep on AC\nWent to sleep on AC at 80 %")
    assert.equal(m.batteryTip(sp, ev, hat(11, 5, 58), 600), "05:58\n80 % · asleep on AC\nWoke up at 80 %")
    assert.equal(m.batteryTip(sp, ev, hat(10, 8), 600), "08:00\nno readings")
    const drained = [HR(hat(10, 9), 80, false, "Discharging", "sleep", "eco"),
                     HR(hat(10, 12), 71, false, "Discharging", "wake", "eco")]
    assert.equal(m.batteryTip(m.batterySpans(drained, hat(10, 12)), [], hat(10, 10, 30), 60),
                 "10:30\n80 → 71 % · asleep on battery")
    const mode = [HR(hat(10, 9), 80, false, "Discharging", null, "normal"),
                  HR(hat(10, 10), 74, false, "Discharging", "mode", "eco"),
                  HR(hat(10, 11), 70, false, "Discharging", null, "eco")]
    assert.equal(m.batteryTip(m.batterySpans(mode, hat(10, 11)), m.chartEvents(mode, hat(10, 11)), hat(10, 10), 60),
                 "10:00\n74 % · on battery, Eco\nEco on at 74 %") })

// ── Fix wave (2026-11-28) ───────────────────────────────────────────────────
t("ringWindow: only the records of the last span before now", () => {
    const ring = [R(100, 5), R(400, 6), R(700, 7), R(1000, 8)]
    assert.deepEqual(m.ringWindow(ring, 1000, 600).map(e => e.at), [400, 700, 1000])
    assert.deepEqual(m.ringWindow(ring, 1300, 600).map(e => e.at), [700, 1000])
    // A ring 40 minutes old is no "last 10 min".
    assert.deepEqual(m.ringWindow(ring, 1000 + 2400, 600), [])
    assert.deepEqual(m.ringWindow(null, 1000, 600), [])
    assert.deepEqual(m.ringWindow([{ cpu_w: 3 }, null, R(990, 1)], 1000, 600).map(e => e.at), [990])
    assert.deepEqual(m.ringWindow(ring, NaN, 600), []) })
t("limits sub: an empty window says no fresh reading, off says how to turn it on", () => {
    assert.equal(m.limitsSub(null, 25, "", true), "No fresh reading")
    assert.equal(m.limitsSub(null, 25, "", false), "Turn on \"Show watts\" to see what holds the CPU back.")
    assert.equal(m.limitsSub(null, 25, "Paused on battery", true), "Paused on battery")
    assert.equal(m.limitsSub({ lo: 6, hi: 25, atLimitPct: null, n: 3 }, null, "", true), "Last 10 min 6–25 W.") })
t("cpu cause: the pause says why", () => {
    const P = (reason) => ({ max: { state: "paused", pause_reason: reason } })
    assert.equal(m.cpuCause(["PL1"], P("battery"), 50).text, "Paused on battery")
    assert.equal(m.cpuCause(null, P("fans settling"), 50).text, "Paused while the fans settle")
    assert.equal(m.cpuCause(null, P(null), 50).text, "Paused")
    assert.equal(m.cpuCause(null, P("on battery"), 50).text, "Paused") })
t("cpu cause: the rarer limits are named", () => {
    for (const [l, words] of [["electrical", "electrical design limit"], ["VR current", "voltage regulator current"],
                              ["turbo limit", "turbo ratio limit"], ["turbo attenuation", "turbo attenuation"],
                              ["residency", "C-state residency"], ["new thing", "new thing"]])
        assert.deepEqual(m.cpuCause([l], {}, 50), { text: "Held by " + words, strong: true })
    assert.equal(m.cpuCause(["PL1", "electrical"], { cpu: { pl1_w: 55 } }, 50).text, "At the 55 W limit")
    assert.deepEqual(m.cpuCause([], {}, 50), { text: "Running free", strong: false }) })
t("heat sub at and past the throttle point", () => {
    assert.equal(m.heatSub({ pkg_temp_c: 99, cpu: { tjmax_c: 100 } }), "1 °C below throttling.")
    assert.equal(m.heatSub({ pkg_temp_c: 100, cpu: { tjmax_c: 100 } }), "At the throttling point.")
    assert.equal(m.heatSub({ board: "8BAB", pkg_temp_c: 100, cpu: { tjmax_c: 100 } }), "At the throttling point.")
    assert.equal(m.heatSub({ pkg_temp_c: 99.6, cpu: { tjmax_c: 100 } }), "At the throttling point.") })
t("heat sub skips rpm entries that are not numbers", () => {
    assert.equal(m.heatSub({ fans: { rpm: [null, 3100] } }), "Fans 3100 rpm.")
    assert.equal(m.heatSub({ fans: { rpm: [null, "x"] } }), "")
    assert.equal(m.heatSub({ fans: { rpm: [0, null] } }), "Fans stopped.") })
t("alert: a live fan stall wins over an action or a status error", () => {
    for (const state of ["checking", "stalled"]) {
        const st = { fan_stall: { state, temp_c: 90, at: 0 } }
        assert.equal(m.alertFor({ actionError: "Busy", pendingMode: "max", mode: "eco", st }).kind, "stall")
        assert.equal(m.alertFor({ statusError: "timeout", mode: "eco", st }).kind, "stall")
    }
    // The watch's history does not.
    for (const state of ["released", "unreadable"]) {
        const st = { fan_stall: { state, temp_c: 90, at: 0 } }
        assert.equal(m.alertFor({ actionError: "Busy", pendingMode: "max", mode: "eco", st }).kind, "error")
        assert.equal(m.alertFor({ statusError: "timeout", mode: "eco", st }).kind, "error")
    } })
t("fan watch alert: only while checking or stalled", () => {
    const A = (state) => m.alertFor({ mode: "eco", st: { fan_stall: { state, temp_c: 90, at: 0 } } })
    assert.equal(A("checking").kind, "stall")
    assert.equal(A("stalled").kind, "stall")
    assert.equal(A("released"), null)
    assert.equal(A("unreadable"), null)
    assert.equal(A("other"), null) })
t("alert: a Python traceback shows only its last line", () => {
    const tb = "Traceback (most recent call last):\n  File \"/usr/local/bin/ecomode\", line 3209, in <module>\n" +
               "    sys.exit(main())\nPermissionError: [Errno 13] Permission denied: '/sys/x'\n\n"
    assert.equal(m.alertFor({ statusError: tb, mode: "eco" }).text,
                 "Status could not be read: PermissionError: [Errno 13] Permission denied: '/sys/x'")
    assert.equal(m.alertFor({ actionError: tb, mode: "eco" }).text,
                 "The change didn't apply: PermissionError: [Errno 13] Permission denied: '/sys/x'.")
    assert.equal(m.errorTail("line one\nline two"), "line one\nline two")
    assert.equal(m.errorTail(tb), "PermissionError: [Errno 13] Permission denied: '/sys/x'") })
t("alert: the error tail says nothing changed only when nothing did", () => {
    const E = (o) => m.alertFor(Object.assign({ actionError: "Busy", st: {} }, o)).text
    assert.equal(E({ pendingMode: "eco", mode: "normal", from: "normal" }),
        "Eco didn't turn on: busy. Nothing changed. Normal is still on.")
    // Not a mode switch: Battery care, Wi-Fi, gpu-fix, the sampler.
    assert.equal(E({ pendingMode: "", mode: "eco" }), "The change didn't apply: busy.")
    // Half applied: max off went through, eco on did not.
    assert.equal(E({ pendingMode: "eco", mode: "normal", from: "max", partial: true }), "Eco didn't turn on: busy.")
    // The mode moved under the failure (Eco restored, then Max failed).
    assert.equal(E({ pendingMode: "max", mode: "normal", from: "eco" }), "Max didn't start: busy.") })
t("alert: acronyms keep their capitals", () => {
    const E = (err) => m.alertFor({ actionError: err, pendingMode: "", mode: "eco", st: {} }).text
    assert.equal(E("RAPL is locked"), "The change didn't apply: RAPL is locked.")
    assert.equal(E("NVIDIA driver busy"), "The change didn't apply: NVIDIA driver busy.")
    assert.equal(E("Permission denied"), "The change didn't apply: permission denied.")
    assert.equal(E("X"), "The change didn't apply: X.") })
t("AMD Deep tile: the ceiling Eco applies", () => {
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deep", maxPct: 60 }), "Clock ceiling 60 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deep", maxPct: "x" }), "Clock ceiling 40 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deep" }), "Clock ceiling 40 %")
    assert.equal(m.modeTileSpec("eco", { cpu_eco: "freq" }, { level: "deep", maxPct: 5 }), "Clock ceiling 20 %") })
t("durations under a minute read <1 min", () => {
    assert.equal(m.sleepDuration(20), "<1 min")
    assert.equal(m.sleepDuration(0), "0 min")
    assert.equal(m.sleepDuration(29), "<1 min")
    assert.equal(m.sleepDuration(31), "1 min")
    assert.equal(m.holderSub({ has_context: true, started: G_NOW - 20 }, null, G_NOW), "For <1 min. Rendering on the GPU.") })
t("watts setting named as in Settings", () => {
    assert.equal(m.gpuAsleepSub(null, G_NOW), "Asleep. Turn on \"Show watts\" to record who wakes it.") })
t("wake log: a gap line ends the awake period at the last round", () => {
    const log = { events: [
        { t: 1000, awake: true, start: true, holders: [{ name: "firefox" }] },
        { t: 5000, awake: false, gap: true },
        { t: 40000, awake: true, holders: [{ name: "firefox" }] }] }
    assert.deepEqual(m.awakePeriods(log, 40600).map(p => [p.a, p.b, p.live]), [[1000, 5000, false], [40000, 40600, true]])
    const L = m.gpuLanes(log, 40600, 0)
    assert.deepEqual(L.lanes[0].segs, [{ a: 1000, b: 5000, live: false }, { a: 40000, b: 40600, live: true }])
    assert.equal(L.total, 4600) })
t("wake log: a restart while awake closes the old period at its last event", () => {
    const log = { events: [
        { t: 1000, awake: true, start: true, holders: [{ name: "firefox" }] },
        { t: 1600, awake: true, holders: [{ name: "firefox" }, { name: "blender" }] },
        { t: 30000, awake: true, start: true, holders: [{ name: "firefox" }] }] }
    assert.deepEqual(m.awakePeriods(log, 30300).map(p => [p.a, p.b, p.live]), [[1000, 1600, false], [30000, 30300, true]])
    const L = m.gpuLanes(log, 30300, 0)
    assert.deepEqual(L.lanes.find(l => l.name === "firefox").segs,
        [{ a: 1000, b: 1600, live: false }, { a: 30000, b: 30300, live: true }])
    // Seen only in the last event before the restart: nothing to draw.
    assert.equal(L.lanes.find(l => l.name === "blender"), undefined)
    assert.equal(L.total, 600 + 300)
    // A stop line ends it as well.
    const S = { events: [{ t: 1000, awake: true, start: true, holders: [{ name: "a" }] },
                         { t: 1300, awake: false, stop: true },
                         { t: 9000, awake: false, start: true }] }
    assert.deepEqual(m.awakePeriods(S, 9100).map(p => [p.a, p.b]), [[1000, 1300]])
    assert.equal(m.holderSub({ name: "firefox", has_context: true }, log, 30300), "For 5 min. Rendering on the GPU.") })
t("wake log: a log starting awake counts from its first event", () => {
    const log = { events: [{ t: 2000, awake: true, start: true, holders: [{ name: "steam" }] }] }
    assert.deepEqual(m.awakePeriods(log, 2600).map(p => [p.a, p.b, p.live]), [[2000, 2600, true]])
    const L = m.gpuLanes(log, 2600, 1000)
    assert.equal(L.since, 2000)
    assert.equal(L.total, 600)
    assert.deepEqual(L.lanes[0].segs, [{ a: 2000, b: 2600, live: true }]) })
t("eglOverrides: the overrides Undo can take back, valid ids only", () => {
    const d = { egl_overrides: ["org.telegram.desktop", "bad; id", "org.mozilla.firefox", "org.telegram.desktop", 7] }
    assert.deepEqual(m.eglOverrides(d), ["org.mozilla.firefox", "org.telegram.desktop"])
    assert.deepEqual(m.eglOverrides(d, "org.mozilla.firefox"), ["org.telegram.desktop"])
    assert.deepEqual(m.eglOverrides({}), [])
    assert.deepEqual(m.eglOverrides(null), []) })
t("knobWas: the value Eco found, only while Eco is on, known and different", () => {
    const eco = { mode: "eco" }
    assert.equal(m.knobWas(eco, { current_human: "25 W", saved_human: "55 W" }), "was 55 W")
    assert.equal(m.knobWas(eco, { current_human: "auto", saved_human: "auto" }), "")
    assert.equal(m.knobWas(eco, { current_human: "25 W", saved_human: null }), "")
    assert.equal(m.knobWas(eco, { current_human: "25 W" }), "")
    assert.equal(m.knobWas(eco, { current_human: "25 W", saved_human: "" }), "")
    assert.equal(m.knobWas({ mode: "normal" }, { current_human: "25 W", saved_human: "55 W" }), "")
    assert.equal(m.knobWas(null, null), "") })
t("ecTone: the 44 W fallback line held off is positive, not held off neutral", () => {
    assert.equal(m.ecTone({ board: "8BAB", mode: "max", max: { state: "active" } }), "positive")
    assert.equal(m.ecTone({ board: "8BAB", mode: "max", max: { state: "paused" } }), "neutral")
    assert.equal(m.ecTone({ board: "8A17", mode: "max", max: { state: "active" } }), "")
    assert.equal(m.ecTone({ board: "8BAB", mode: "eco" }), "") })
t("gpuHot: the GPU's temperature from 85 °C", () => {
    assert.equal(m.gpuHot({ temp_c: 85 }), true)
    assert.equal(m.gpuHot({ temp_c: 84 }), false)
    assert.equal(m.gpuHot({}), false)
    assert.equal(m.gpuHot(null), false) })

console.log(`\n${passed} passed`)
