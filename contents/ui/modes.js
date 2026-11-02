.pragma library
// SPDX-License-Identifier: GPL-2.0-or-later

// Pure helpers for the QML files. No QML types in here, so node can test
// them: see tests/test_modes.mjs.

// Fan modes inside Max, as ecomode-max takes them. The value ends up in a
// shell command line, so anything else falls back to the firmware's curve.
var FAN_MODES = ["auto", "max", "boost"]
var LEVELS = ["gentle", "deep", "deepest"]
// The power limits from the settings (ecoPl1W, ecoPl2W, ecoTauS), as the
// helper bounds them; 0 means "the level's own". Anything outside is left
// unsaid rather than sent.
var PL_RANGE_W = [5, 250]
var TAU_RANGE_S = [1, 120]
// The levels' own PL1, the floor a burst limit alone is checked against.
var LEVEL_PL1 = { gentle: 35, deep: 25, deepest: 20 }

// A string as one shell word: LACT profile names are the user's own and go
// through the executable engine's shell.
function shellQuote(s) {
    return "'" + String(s).replace(/'/g, "'\\''") + "'"
}

// {pl1, pl2, tau} from the settings, only the values in range; the same
// numbers the helper's status reports back as `limits`.
function limitsOf(o) {
    var out = {}
    var pl1 = Math.round(Number(o.pl1)) || 0, pl2 = Math.round(Number(o.pl2)) || 0
    var tau = Math.round(Number(o.tau)) || 0
    if (pl1 >= PL_RANGE_W[0] && pl1 <= PL_RANGE_W[1]) out.pl1 = pl1
    if (pl2 >= PL_RANGE_W[0] && pl2 <= PL_RANGE_W[1]) out.pl2 = pl2
    // The helper refuses a burst limit under the sustained one, yours or
    // the level's.
    var floor = out.pl1 !== undefined ? out.pl1 : (LEVEL_PL1[o.level] || LEVEL_PL1.gentle)
    if (out.pl2 !== undefined && out.pl2 < floor) delete out.pl2
    if (tau >= TAU_RANGE_S[0] && tau <= TAU_RANGE_S[1]) out.tau = tau
    return out
}

function limitFlags(limits) {
    var s = ""
    if (limits.pl1 !== undefined) s += " --pl1 " + limits.pl1
    if (limits.pl2 !== undefined) s += " --pl2 " + limits.pl2
    if (limits.tau !== undefined) s += " --tau " + limits.tau
    return s
}

// The LACT profile Max selects: "" leaves the dGPU alone, "default" is
// LACT's own, anything else a profile name (the helper checks it exists).
function gpuProfileFlag(name) {
    name = String(name || "")
    return name === "" ? "" : " --gpu-profile " + shellQuote(name)
}

// Shell commands taking the machine from one mode to another, in order.
// Both helpers run through pkexec, and polkit lets the active local session
// run them without a password. Every value is checked here as well: the
// command is a shell line.
function commandsFor(from, to, o) {
    var level = LEVELS.indexOf(o.level) >= 0 ? o.level : "gentle"
    var pct = Math.max(20, Math.min(100, Math.round(Number(o.maxPct)) || 40))
    var ecoOn = "pkexec " + o.helper + " --json on --level " + level +
                " --max-pct " + pct + limitFlags(limitsOf(o))
    var ecoOff = "pkexec " + o.helper + " --json off"
    var fans = FAN_MODES.indexOf(o.fans) >= 0 ? o.fans : "auto"
    var maxOn = "pkexec " + o.maxHelper + " --json on --fans " + fans +
                (o.gpuBoost ? " --gpu-boost" : "") + gpuProfileFlag(o.gpuProfile)
    var maxOff = "pkexec " + o.maxHelper + " --json off"

    if (from === to) {
        // Re-selecting the current mode re-applies it with the current
        // settings; both helpers treat an unchanged request as a no-op, and
        // Eco puts back whatever the firmware undid. An Eco known to be
        // applied as asked (o.status) needs no call at all - unless the
        // caller knows better (o.force: the profile just changed, and the
        // firmware may rewrite the limits after the status was read).
        if (to === "eco") return !o.force && ecoApplied(o.status, o) ? [] : [ecoOn]
        if (to === "max") return [maxOn]
        return []
    }
    if (to === "normal") return from === "eco" ? [ecoOff] : [maxOff]
    if (to === "max") return [maxOn]              // ecomode-max restores Eco itself
    return from === "max" ? [maxOff, ecoOn] : [ecoOn]
}

// Whether the status shows Eco on with exactly this level, ceiling and
// settings' limits, and every knob of the level still at Eco's value (a
// profile change makes the firmware rewrite the power limits under it).
function ecoApplied(st, o) {
    if (!st || st.mode !== "eco" || st.level !== o.level || st.max_pct !== o.maxPct)
        return false
    if (!sameLimits(st.limits || {}, limitsOf(o))) return false
    return !ecoDrifted(st)
}

function sameLimits(a, b) {
    var keys = ["pl1", "pl2", "tau"]
    for (var i = 0; i < keys.length; i++) {
        var x = a[keys[i]], y = b[keys[i]]
        if ((x === undefined || x === null) !== (y === undefined || y === null)) return false
        if (x !== undefined && x !== null && Number(x) !== Number(y)) return false
    }
    return true
}

function ecoDrifted(st) {
    var knobs = (st && st.knobs) || []
    for (var i = 0; i < knobs.length; i++) {
        var k = knobs[i]
        if (k.in_level && !k.managed && k.eco_target !== null &&
                k.eco_target !== undefined && !k.at_eco)
            return true
    }
    return false
}

// Following the KDE power profile: the mode the widget should be in for
// `profile`, or null to leave things as they are. `st` is a full status read
// after the change settled.
var PROFILE_MODES = { "power-saver": "eco", "balanced": "normal", "performance": "max" }

// Two-way sync, the other direction: the KDE profile a mode picked in the
// widget puts the slider on. Max needs none - its own hold sets performance,
// and the profile underneath (what Max returns to) stays the user's.
var MODE_PROFILES = { eco: "power-saver", normal: "balanced" }

// The step that moves the KDE slider for a mode, or null: sync off, the
// slider already there, or nothing to set. No root; it answers in JSON
// like every step of a sequence, so a failure shows like any other.
function profileCommand(helper, target, current, sync) {
    var p = MODE_PROFILES[target]
    if (!sync || !p || p === current) return null
    return helper + " --json set-profile " + p
}

// Where the slider step goes in a mode change. A manual profile set makes
// power-profiles-daemon drop every hold, Max's too - so leaving Max it comes
// after "max off", or Max would end as if the user had moved the slider.
// It always comes before "eco on": a profile write makes the firmware reset
// the CPU limits Eco has just set.
function withProfile(cmds, profileCmd, from) {
    if (!profileCmd) return cmds
    if (from === "max") return cmds.slice(0, 1).concat([profileCmd], cmds.slice(1))
    return [profileCmd].concat(cmds)
}

function followTarget(profile, st) {
    var target = PROFILE_MODES[profile]
    if (!target || !st) return null
    var mode = st.mode || (st.on === true ? "eco" : "normal")
    if (mode === "max") {
        var m = st.max || {}
        // Paused on battery Max has let go of its hold, and the profile
        // underneath shows through; that must not end it.
        if (m.state === "paused") return null
        // performance while Max runs is Max's own hold.
        if (target === "max") return null
    }
    if (target === "max" && st.max_supported !== true) target = "normal"
    // Eco again on a profile change: the firmware has likely undone it.
    if (target === mode && target !== "eco") return null
    return target
}

// What the panel shows. `color` is a key the QML maps to a real colour.
function compactLabel(st, hasError) {
    var mode = st.mode || (st.on === true ? "eco" : "normal")
    var res = { text: "off", color: "off", dim: false }
    if (mode === "eco") {
        res = { text: "ECO", color: "eco", dim: false }
    } else if (mode === "max") {
        var m = st.max || {}
        if (m.state === "paused")
            res = { text: "MAX ⏸", color: "max", dim: true }
        else
            res = { text: m.fans === "max" ? "MAX·F" : m.fans === "boost" ? "MAX·B" : "MAX",
                    color: "max", dim: false }
    }
    if (hasError) res.color = "error"
    return res
}

// Middle click flips between Normal and one other mode.
function middleClickTarget(mode, pref, lastMode) {
    if (mode !== "normal") return "normal"
    if (pref === "eco" || pref === "max") return pref
    return lastMode === "eco" ? "eco" : "max"
}

function maxLine(st, nowSec) {
    var m = st.max
    if (!m) return ""
    if (m.state === "paused") {
        if (m.pause_reason !== "fans settling") return "paused: on battery, resumes on AC"
        // Max stays silent until the EC's own timeout hands the fans back.
        var left = typeof m.settle_until === "number"
                   ? " (~" + Math.max(0, Math.round(m.settle_until - nowSec)) + " s)" : ""
        return "paused: fans returning to automatic" + left
    }
    var parts = ["holding performance"]
    if (m.fans_state === "max") parts.push("fans max")
    if (m.last_tick)
        parts.push("keep-alive " + Math.max(0, Math.round(nowSec - m.last_tick)) + " s ago")
    var f = st.fans || {}
    if (f.rpm && f.rpm.length) parts.push("fans " + f.rpm.join("/") + " RPM")
    if (st.pkg_temp_c !== null && st.pkg_temp_c !== undefined)
        parts.push(st.pkg_temp_c + " °C")
    var line = parts.join(" · ")
    if (m.last_tick_ok === false && m.last_error) line += ": " + m.last_error
    return line
}

function endedLine(last, nowSec) {
    if (!last || !last.reason) return ""
    // Only a missing timestamp means "now"; 0 is a real one.
    var endedAt = last.ended_at !== null && last.ended_at !== undefined
                  ? last.ended_at : nowSec
    var minutes = Math.round((nowSec - endedAt) / 60)
    var when = minutes < 1 ? "just now" : minutes + " min ago"
    return "Max ended " + when + ": " + last.reason
}

// A watts record goes stale once the sampler has missed a few rounds: it
// stopped, crashed or the machine slept. An old number shown as current
// would be worse than none.
var STALE_ROUNDS = 3

function wattsFresh(entry, nowSec) {
    if (!entry || entry.cpu_w === null || entry.cpu_w === undefined) return false
    var interval = entry.interval || 3
    return nowSec - (entry.at || 0) <= STALE_ROUNDS * interval + 1
}

function formatWatts(w) {
    return Math.round(w) + "W"
}

// The GPU's draw from a fresh sampler record, or null: the sampler reads it
// only while another process keeps the GPU awake anyway.
function gpuWatts(entry, nowSec) {
    if (!wattsFresh(entry, nowSec)) return null
    var g = entry.gpu
    if (!g || g.held !== true || typeof g.power_w !== "number") return null
    return g.power_w
}

// The panel label with watts on: the number replaces the mode text, the
// dot's colour still tells the mode, and "—" stands in for a missing reading.
// With withGpu, an awake and busy dGPU adds its draw: "21·19W".
function withWatts(label, showWatts, entry, nowSec, withGpu) {
    if (!showWatts) return label
    var text = "—"
    if (wattsFresh(entry, nowSec)) {
        var gpu = withGpu ? gpuWatts(entry, nowSec) : null
        text = gpu === null ? formatWatts(entry.cpu_w)
                            : Math.round(entry.cpu_w) + "·" + formatWatts(gpu)
    }
    return { text: text, color: label.color, dim: label.dim }
}

// ── Popup text ─────────────────────────────────────────────────────────────

var CPU_LIMIT_WORDS = {
    "PL1": "sustained power limit (PL1)",
    "PL2": "burst power limit (PL2)",
    "thermal": "temperature",
    "PROCHOT": "PROCHOT (platform asked to slow down)",
    "avg thermal": "average temperature",
    "VR thermal": "voltage regulator temperature",
    "VR current": "voltage regulator current",
    "electrical": "electrical design limit",
    "turbo limit": "turbo ratio limit",
    "turbo attenuation": "turbo attenuation",
    "residency": "C-state residency"
}

// What holds the CPU back, from the sampler's MSR reading: null when there
// is no reading (sampler off), "nothing" when nothing does.
function cpuLimitText(limits) {
    if (limits === null || limits === undefined) return null
    if (!limits.length) return "nothing, running free"
    return limits.map(function(l) { return CPU_LIMIT_WORDS[l] || l }).join(", ")
}

// Share of the uptime the dGPU spent powered down, e.g. "asleep 2 % of the time".
function sleepShare(g) {
    if (!g || typeof g.suspended_ms !== "number" || typeof g.active_ms !== "number")
        return ""
    var total = g.suspended_ms + g.active_ms
    if (total <= 0) return ""
    var pct = 100 * g.suspended_ms / total
    return "asleep " + (pct > 0 && pct < 1 ? "<1" : Math.round(pct)) + " % of the time"
}

function gpuStateText(g) {
    if (!g || !g.present) return "not found"
    if (g.runtime_status === "suspended") return "asleep (D3cold)"
    if (g.runtime_status === "active") return "awake"
    return g.runtime_status || "?"
}

// The Eco clock cap as the popup shows it.
function gpuCapText(caps, runtime) {
    if (!caps) return ""
    var s = "≤ " + caps.gr + " MHz" + (caps.mem ? ", VRAM " + caps.mem + " MHz" : "")
    if (caps.error) return s + ": " + caps.error
    // A sleeping card may have dropped the lock; the guard sets it on wake.
    if (runtime === "suspended") return s + ": set again when the GPU wakes"
    if (caps.applied) return s + ": locked"
    if (caps.pending) return s + ": applied when the GPU wakes"
    return s
}

// The level descriptions, shared by the popup and the settings.
function levelText(level, maxPct) {
    if (level === "deepest")
        return "CPU 20 W sustained, 25 W bursts, ceiling " + Math.min(maxPct, 30) +
               " %; dGPU ≤ 900 MHz with its memory at the lowest clock. " +
               "Everything still works, slowly. For a machine left alone " +
               "or a battery that has to last."
    if (level === "deep")
        return "CPU 25 W sustained, 35 W bursts, ceiling " + maxPct +
               " %; dGPU ≤ 1500 MHz. Nothing breaks, heavy work runs slower."
    return "Caps sustained CPU power only (35 W). Bursts keep their full " +
           "budget, so interactive work feels unchanged. The dGPU is untouched."
}

// Why the fans run at full speed when no Max with "max" fans asks for it:
// on a Victus-S board the EC holds full speed until two minutes pass
// without a Max change; elsewhere (fans.auto_writable) nothing holds them
// and automatic is simply written back. "" when they are not at full
// speed, or Max asks for it right now.
function fanHoldText(st, nowSec) {
    var fans = (st && st.fans) || {}
    if (fans.pwm_enable !== "0") return ""
    var m = st.max
    if (m && m.fans_state === "max") return ""
    if (fans.auto_writable === true)
        return m ? "Full speed: Max puts the fans back to automatic within 30 s"
                 : "Full speed, not set by this widget: pkexec ecomode-max fans auto "
                   + "puts them back"
    var armed = (m && m.fans_armed_until) || (st.max_last && st.max_last.fans_armed_until)
    var left = typeof armed === "number" ? Math.ceil(armed - nowSec) : -1
    if (left > 0)
        return "Left at full speed after Max: back to auto in about " + left + " s"
    // No time to give: say only what is known.
    if (m || st.max_last)
        return "Full speed, held by the laptop: it usually goes back to auto "
            + "about 2 min after the last Max change"
    return "Full speed, not set by this widget"
}

// Collapsed with Max on, the widget reads the keeper's own max.json with
// `cat` every 30 s instead of running the Python status. The keeper rewrites
// it every 30 s, so a last tick older than three rounds and a bit means it
// is dead or stuck.
var MAX_STALE_SECS = 3 * 30 + 5
var MAX_KEYS = ["state", "pause_reason", "fans", "since", "last_tick",
                "last_tick_ok", "last_error", "fans_state", "settle_until",
                "fans_armed_until"]

// The file's text as status.max (what ecomode's max_public() gives), or null
// when it is missing, unparsable or stale: then only a full status can tell
// what happened.
function maxFromFile(text, nowSec) {
    var st = null
    try { st = JSON.parse(text) } catch (e) { return null }
    if (!st || typeof st !== "object" || Array.isArray(st)) return null
    if (typeof st.last_tick !== "number" || nowSec - st.last_tick > MAX_STALE_SECS)
        return null
    var out = { active: true }
    for (var i = 0; i < MAX_KEYS.length; i++) {
        var v = st[MAX_KEYS[i]]
        out[MAX_KEYS[i]] = v === undefined ? null : v
    }
    return out
}

// A new status with Max taken from the file; a new object, so bindings
// notice. The file has no fan speeds and no temperature, and the last full
// status's would only grow older, so they are dropped rather than shown as
// current; opening the popup brings the full status back.
function statusWithMax(st, max) {
    var out = {}
    for (var k in st) out[k] = st[k]
    out.mode = "max"
    out.max = max
    out.fans = { available: (st.fans || {}).available, rpm: [], pwm_enable: null }
    out.pkg_temp_c = null
    return out
}

// The current reading of one knob from status.knobs, "" if absent.
function knobValue(st, id) {
    var ks = (st && st.knobs) || []
    for (var i = 0; i < ks.length; i++)
        if (ks[i].id === id) return ks[i].current_human || ""
    return ""
}

function isNum(v) { return typeof v === "number" && !isNaN(v) }

// The settings' limits as a line: "PL1 30 W · PL2 40 W · Tau 28 s", "" with none.
function limitsText(limits) {
    if (!limits) return ""
    var p = []
    if (isNum(limits.pl1)) p.push("PL1 " + limits.pl1 + " W")
    if (isNum(limits.pl2)) p.push("PL2 " + limits.pl2 + " W")
    if (isNum(limits.tau)) p.push("Tau " + limits.tau + " s")
    return p.join(" · ")
}

// ── The dGPU through LACT ─────────────────────────────────────────────────
// "+100 MHz", "−50 MHz", "0 MHz"; "" without a number.
function offsetText(n) {
    if (!isNum(n)) return ""
    return (n > 0 ? "+" : n < 0 ? "−" : "") + Math.abs(n) + " MHz"
}

// The LACT profile's display name: LACT's own unnamed profile is "default".
function lactProfileName(name) {
    return name === null || name === undefined || name === "" ? "default" : name
}

// The GPU clocks card's subtitle: the profile in force and the offsets, when read.
function lactSummary(l) {
    if (!l || !l.available) return l && l.error ? l.error : ""
    var p = ["profile " + lactProfileName(l.current) + (l.auto_switch ? " (auto)" : "")]
    var c = l.clocks || {}
    if (c.core && isNum(c.core.current)) p.push("core " + offsetText(c.core.current))
    if (c.mem && isNum(c.mem.current)) p.push("memory " + offsetText(c.mem.current))
    return p.join(" · ")
}

// Why the offsets are not shown, "" when they are.
function lactClocksNote(l, dgpu) {
    if (!l || !l.available) return ""
    var c = l.clocks
    if (c && !c.error && (c.core || c.mem)) return ""
    if (c && c.error) return c.error
    if (!l.device)
        return "LACT lists no NVIDIA card here: the profiles still apply, the offsets "
               + "on this card are not read."
    if (dgpu && dgpu.runtime_status === "suspended")
        return "The offsets are read while the GPU is awake; it is asleep now."
    return "Offsets not read yet."
}

// The power limit the vBIOS holds, from the driver's reading: "115 W, set
// by the vBIOS · Dynamic Boost to 140 W".
function gpuLimitText(q) {
    if (!q || !isNum(q.limit_w)) return ""
    var s = Math.round(q.limit_w) + " W, set by the vBIOS"
    if (isNum(q.max_limit_w) && q.max_limit_w > q.limit_w)
        s += " · Dynamic Boost to " + Math.round(q.max_limit_w) + " W"
    return s
}

// The choices for the Max "GPU profile" row: leave alone, LACT's default,
// each named profile.
function gpuProfileChoices(l) {
    var out = [{ id: "", text: "Leave as is" }, { id: "default", text: "LACT default" }]
    var names = (l && l.profiles) || []
    for (var i = 0; i < names.length; i++)
        if (names[i] !== "" && names[i] !== "default") out.push({ id: names[i], text: names[i] })
    return out
}

// ── Battery ─────────────────────────────────────────────────────────────────

var CHARGE_STOPS = [60, 70, 80, 90]

// The command for the charge limit; any other stop level falls back to 80.
// `log`: true/false sets the Battery care log, anything else keeps it.
function chargeCommand(helper, on, stop, log) {
    var l = log === true ? " --log on" : log === false ? " --log off" : ""
    if (!on) return "pkexec " + helper + " --json charge off" + l
    var s = CHARGE_STOPS.indexOf(stop) >= 0 ? stop : 80
    return "pkexec " + helper + " --json charge on --stop " + s + l
}

// No root: the history file is world-readable.
function chargeHistoryCommand(helper, hours) {
    return helper + " --json charge-history --hours " + (hours === 168 ? 168 : 24)
}

// ── Battery care chart ──────────────────────────────────────────────────────
// History rows are [t, capacity, ac, mode, status, event], one per change.
// What the line shows at each moment: charging, held/idle on AC, on battery.
function chargeState(row) {
    if (row[4] === "Charging") return "charging"
    if (row[2] === false || row[4] === "Discharging") return "battery"
    return "held"
}

var CHARGE_STATE_TEXT = {
    charging: "charging",
    held: "on AC, not charging",
    battery: "on battery"
}

var CHARGE_EVENT_TEXT = {
    start: "service started", stop: "charging stopped at the limit",
    resume: "charging resumed", clear: "hold cleared on battery",
    plug: "AC plugged in", unplug: "AC unplugged", sleep: "went to sleep",
    wake: "woke up", outside: "mode changed outside the service", off: "limit switched off"
}

// The chart, already laid out in time: steps (the charge holds until the
// next change), sleep bands, and the events worth a marker. A step never
// runs on into a service start - the machine or the log was off before it,
// and a flat line through that would claim readings nobody took.
function chargeSeries(points, now, hours) {
    var from = now - hours * 3600
    var rows = (points || []).filter(function(r) {
        return r && typeof r[0] === "number" && typeof r[1] === "number"
    })
    var steps = [], sleeps = [], marks = []
    var asleepSince = null
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i], next = rows[i + 1]
        if (r[5] === "sleep") asleepSince = r[0]
        if (r[5] === "wake" || r[5] === "start") {
            if (asleepSince !== null) sleeps.push({ t0: asleepSince, t1: r[0] })
            asleepSince = null
        }
        var end = next ? next[0] : now
        // The service writes a point at least hourly, so before a restart
        // the last reading is good for an hour at most.
        if (next && next[5] === "start") end = Math.min(next[0], r[0] + 3600)
        if (r[5] === "sleep") end = next ? next[0] : now
        if (end > r[0] && end > from && r[5] !== "sleep")
            steps.push({ t0: Math.max(r[0], from), t1: end, cap: r[1], state: chargeState(r) })
        if ((r[5] === "stop" || r[5] === "resume") && r[0] >= from)
            marks.push({ t: r[0], cap: r[1], event: r[5], state: chargeState(r) })
    }
    if (asleepSince !== null) sleeps.push({ t0: asleepSince, t1: now })
    sleeps = sleeps.filter(function(b) { return b.t1 > from })
        .map(function(b) { return { t0: Math.max(b.t0, from), t1: b.t1 } })
    return { from: from, to: now, steps: steps, sleeps: sleeps, marks: marks }
}

// Sleeps from the history: pairs of a "sleep" row and the "wake" after it,
// as { t, secs, from, to, ac, acEnd } (on AC when it went to sleep / woke).
function chargeSleeps(points) {
    var rows = points || [], out = [], start = null
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i]
        if (r[5] === "sleep") start = r
        else if (r[5] === "start") start = null      // never woke: no pair
        else if (r[5] === "wake" && start) {
            out.push({ t: start[0], secs: r[0] - start[0], from: start[1], to: r[1],
                       ac: start[2] === true, acEnd: r[2] === true })
            start = null
        }
    }
    return out
}

function sleepDuration(secs) {
    var m = Math.round(secs / 60), h = Math.floor(m / 60)
    return h > 0 ? h + " h " + (m % 60 < 10 ? "0" : "") + m % 60 + " min" : m + " min"
}

// "8 h 45 min on AC, 80 % → 80 %" or "40 min on battery, −1 % (1.5 %/h)".
// A rate only from 30 min up: the charge moves in whole percent.
function lastSleepText(points) {
    var sl = chargeSleeps(points)
    if (!sl.length) return ""
    var s = sl[sl.length - 1]
    // Plugged in or unplugged while asleep: levels only, no drain to give.
    if (s.ac !== s.acEnd)
        return sleepDuration(s.secs) + (s.ac ? " on AC, then battery, " : " on battery, then AC, ")
            + s.from + " % \u2192 " + s.to + " %"
    var text = sleepDuration(s.secs) + (s.ac ? " on AC, " : " on battery, ")
    if (s.ac) return text + s.from + " % \u2192 " + s.to + " %"
    var lost = s.from - s.to
    text += (lost > 0 ? "\u2212" + lost : lost < 0 ? "+" + (-lost) : "\u00b10") + " %"
    if (s.secs >= 1800) text += " (" + (Math.round(lost / (s.secs / 3600) * 10) / 10) + " %/h)"
    return text
}

// Average drain over the sleeps on battery in the history, weighted by time:
// "1.4 %/h over 3 sleeps on battery", or "" with under an hour of them.
function sleepDrainText(points) {
    var secs = 0, lost = 0, n = 0
    chargeSleeps(points).forEach(function(s) {
        if (s.ac || s.acEnd) return       // only sleeps on battery all through
        secs += s.secs; lost += s.from - s.to; n++
    })
    if (secs < 3600) return ""
    return (Math.round(lost / (secs / 3600) * 10) / 10) + " %/h over " + n
        + (n === 1 ? " sleep" : " sleeps") + " on battery"
}

// The reading at time t for the hover line, or null outside the data.
function chargeAt(points, t) {
    var rows = points || [], hit = null
    for (var i = 0; i < rows.length && rows[i][0] <= t; i++) hit = rows[i]
    return hit
}

function clockText(t) {
    var d = new Date(t * 1000)
    var hh = d.getHours(), mm = d.getMinutes()
    return (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm
}

// "21:09 · 80 % · on AC, not charging · charging stopped at the limit"
function chargeHoverText(row, hours) {
    if (!row) return ""
    var d = new Date(row[0] * 1000)
    var when = (hours > 24 ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()] + " " : "")
        + clockText(row[0])
    var parts = [when, row[1] + " %", CHARGE_STATE_TEXT[chargeState(row)]]
    if (row[5] && CHARGE_EVENT_TEXT[row[5]]) parts.push(CHARGE_EVENT_TEXT[row[5]])
    return parts.join(" · ")
}

function minutesText(m) {
    if (typeof m !== "number" || m < 0) return ""
    var h = Math.floor(m / 60), mm = m % 60
    return h > 0 ? h + " h " + (mm < 10 ? "0" : "") + mm + " min" : mm + " min"
}

// "50 % · charging, 43 min to 80 %" and the like.
function batteryLine(b) {
    if (!b) return "no battery"
    var parts = [b.capacity + " %"]
    var left = minutesText(b.minutes_left)
    if (b.status === "Discharging") parts.push("on battery" + (left ? ", " + left + " left" : ""))
    else if (b.status === "Charging")
        parts.push("charging" + (left ? ", " + left + " to " +
                                 (b.limit ? b.limit.stop : 100) + " %" : ""))
    else if (b.charge_mode === "inhibit-charge") parts.push("held, not charging (Battery care)")
    else if (b.status) parts.push(b.status.toLowerCase())
    return parts.join(" · ")
}

// Capacity as the battery's controller estimated it over time, rows of
// [t, full Wh, design Wh]: "\u22120.4 % of design since Oct 26", or "" before
// a day of records. Only the rows of the battery fitted now (same design
// capacity) count, so a replaced battery starts its own trend.
function healthTrend(rows) {
    if (!rows || rows.length < 2) return ""
    var last = rows[rows.length - 1]
    var mine = rows.filter(function(r) { return r[2] === last[2] })
    var first = mine[0]
    if (last[0] - first[0] < 86400 || !(last[2] > 0)) return ""
    var d = new Date(first[0] * 1000)
    var since = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct",
                 "Nov", "Dec"][d.getMonth()] + " " + d.getDate()
    var raw = (last[1] - first[1]) / last[2] * 100
    var pct = Math.round(Math.abs(raw) * 10) / 10       // the same rounding both ways
    if (pct === 0) return "no change since " + since
    return (raw > 0 ? "+" : "\u2212") + pct + " % of design since " + since
}

function healthText(b) {
    if (!b || typeof b.health_pct !== "number") return ""
    return b.health_pct + " % of design (" + b.full_wh + " / " + b.design_wh + " Wh)" +
           (typeof b.cycles === "number" ? " · " + b.cycles + " cycles" : "")
}

