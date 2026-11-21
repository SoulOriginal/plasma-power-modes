.pragma library
// SPDX-License-Identifier: GPL-2.0-or-later

// Pure helpers for the QML files. No QML types in here, so node can test
// them: see tests/test_modes.mjs.

// Fan modes inside Max, as ecomode-max takes them. The value ends up in a
// shell command line, so anything else falls back to the firmware's curve.
var FAN_MODES = ["auto", "max", "boost", "early"]
// The temperature-led fan modes, as ecomode-max's BOOST_MODES: full speed
// at or above the first, automatic again after 3 minutes at or below the second.
var BOOST_TEMPS = { boost: [85, 65], early: [75, 60] }
var LEVELS = ["gentle", "deep", "deepest"]

// Shell commands taking the machine from one mode to another, in order.
// Both helpers run through pkexec, and polkit lets the active local session
// run them without a password. Every value is checked here as well: the
// command is a shell line.
function commandsFor(from, to, o) {
    var level = LEVELS.indexOf(o.level) >= 0 ? o.level : "gentle"
    var pct = Math.max(20, Math.min(100, Math.round(Number(o.maxPct)) || 40))
    var ecoOn = "pkexec " + o.helper + " --json on --level " + level +
                " --max-pct " + pct
    var ecoOff = "pkexec " + o.helper + " --json off"
    var fans = FAN_MODES.indexOf(o.fans) >= 0 ? o.fans : "auto"
    // Full speed the board cannot leave safely (fans.full_speed_blocked):
    // Max runs with the firmware's curve instead of failing to start.
    if (o.status && o.status.fans && o.status.fans.full_speed_ok === false) fans = "auto"
    var maxOn = "pkexec " + o.maxHelper + " --json on --fans " + fans +
                (o.gpuBoost ? " --gpu-boost" : "")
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

// Whether the status shows Eco on with exactly this level and ceiling, and
// every knob of the level still at Eco's value (a profile change makes the
// firmware rewrite the power limits under it).
function ecoApplied(st, o) {
    if (!st || st.mode !== "eco" || st.level !== o.level || st.max_pct !== o.maxPct)
        return false
    return !ecoDrifted(st)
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
            res = { text: m.fans === "max" ? "MAX·F" : m.fans === "boost" ? "MAX·B"
                          : m.fans === "early" ? "MAX·B+" : "MAX",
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

// The level descriptions, shared by the popup and the settings. cpuEco is
// the status's cpu_eco: "freq" where the CPU offers no power limit to write
// (AMD), so Eco has only a clock ceiling; anything else reads as Intel.
function levelText(level, maxPct, cpuEco) {
    if (cpuEco === "freq") {
        if (level === "deepest")
            return "CPU ceiling " + Math.min(maxPct, 30) + " % of the boost clock; " +
                   "dGPU ≤ 900 MHz with its memory at the lowest clock. " +
                   "Everything still works, slowly. For a machine left alone " +
                   "or a battery that has to last."
        if (level === "deep")
            return "CPU ceiling " + maxPct + " % of the boost clock; dGPU ≤ 1500 MHz. " +
                   "Nothing breaks, heavy work runs slower."
        return "This CPU has no power limit Eco can write, so Gentle leaves " +
               "it as it is and only lets the dGPU sleep when idle. Deep caps " +
               "the clock."
    }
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

// The radio labels in the settings.
function levelLabel(level, cpuEco) {
    if (level === "deepest") return "Deepest: as low as it goes"
    if (level === "deep")
        return cpuEco === "freq" ? "Deep: also cap the clock and the GPU"
                                 : "Deep: also cap bursts, frequency and the GPU"
    return "Gentle: invisible to running apps"
}

// hp-wmi after 6.18 on a Victus-S board (status fans.zeroes_fans) sets the
// fan targets to 0 as "automatic"; every power-profile change restarts the
// EC's 120 s manual-fan countdown with them, so the fans can stand still.
function fanDriverWarning(st) {
    var fans = (st && st.fans) || {}
    if (fans.zeroes_fans !== true) return ""
    return "This kernel's hp-wmi driver can stop the fans for up to 2 minutes " +
           "after every power-profile change (KDE slider, Follow and Sync here " +
           "too), also under load. Max is off for that reason."
}

// What Boost and Early do with the fans, for the popup; "" for other modes.
// autoWritable: the board takes "automatic" back at once (fans.auto_writable);
// elsewhere Max falls silent while the controller takes the fans back.
function boostHint(fans, autoWritable) {
    var t = BOOST_TEMPS[fans]
    if (!t) return ""
    var s = "Full speed from " + t[0] + " °C" +
            (fans === "early" ? ", before the CPU gets hot, for long heavy jobs" : "")
    return autoWritable
        ? s + "; automatic again after 3 minutes at or below " + t[1] + " °C."
        : s + "; after 3 minutes at or below " + t[1] + " °C, Max pauses about " +
          "2 minutes while the fans hand back to automatic."
}

// What the fan watch (ecomode-fanwatch.service) found, from status.fan_stall;
// "" when it found nothing. It runs the fans at full speed when they read
// 0 rpm on a hot CPU outside Max, and checks the tachometers at full speed.
function fanStallText(st) {
    var r = st && st.fan_stall
    if (!r) return ""
    var when = r.at ? " (" + clockText(r.at) + ")" : ""
    if (r.state === "checking")
        return "Fans read 0 rpm at " + r.temp_c + " °C" + when +
               ": set to full speed, checking the tachometers"
    if (r.state === "stalled")
        return "Fans had stopped at " + r.temp_c + " °C" + when +
               "; the fan watch runs them at full speed"
    if (r.state === "released")
        return "Fans had stopped at " + r.temp_c + " °C" + when +
               "; full speed until the CPU cooled, automatic again"
    if (r.state === "unreadable")
        return "This kernel cannot read the fans (0 rpm even at full speed" + when +
               "): the fan watch is off until reboot"
    return ""
}

// The hint under the settings' ceiling spin box.
function ceilingHint(cpuEco) {
    if (cpuEco === "freq")
        return "Percent of the highest boost clock. At or below base ÷ boost " +
               "(44 % on a Ryzen 9 8940HX) it already does what turning boost " +
               "off would. Deepest never goes above 30 %."
    return "Percent of the highest turbo P-state, not of base clock. " +
           "At or below base ÷ max turbo (42 % on an i9-13900HX) it already " +
           "does what disabling Turbo Boost would. Deepest never goes " +
           "above 30 %."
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
    // hp-wmi after 6.18 on a Victus-S board: it re-sends full speed itself
    // and nothing here may write automatic (fans.full_speed_blocked).
    if (fans.full_speed_ok === false && fans.full_speed_blocked)
        return "Full speed, held by the kernel driver until a reboot: " +
               fans.full_speed_blocked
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
    var f = st.fans || {}
    out.fans = { available: f.available, rpm: [], pwm_enable: null }
    // Whether full speed is offered does not change with Max.
    if (f.full_speed_ok !== undefined) out.fans.full_speed_ok = f.full_speed_ok
    if (f.full_speed_blocked !== undefined) out.fans.full_speed_blocked = f.full_speed_blocked
    out.pkg_temp_c = null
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

// ── Wi-Fi power save ────────────────────────────────────────────────────────
// status.wifi: null without Wi-Fi, else { iw, interfaces: [{ name, power_save }] }
// with power_save true, false or null (unreadable).
function wifiCommand(helper, on) {
    return "pkexec " + helper + " --json wifi " + (on === true ? "on" : "off")
}

// On while any interface saves, so one press turns them all off.
function wifiPowerSaveOn(wifi) {
    return !!wifi && wifi.interfaces.some(function(i) { return i.power_save === true })
}

function wifiHint(wifi) {
    if (!wifi) return "No Wi-Fi card found"
    if (!wifi.iw) return "Needs the iw tool (package iw)"
    if (wifiPowerSaveOn(wifi))
        return "On: the card sleeps between packets, so the first request after a pause can wait 100 ms or more"
    if (wifi.interfaces.some(function(i) { return i.power_save === false }))
        return "Off: no wake-up delay, about 1 W more on battery. Back on after a reboot"
    return "State unknown: iw could not read it"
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

