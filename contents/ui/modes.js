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
    var res = { text: "Normal", mode: "normal", color: "off", dim: false }
    if (mode === "eco") {
        res = { text: "Eco", mode: "eco", color: "eco", dim: false }
    } else if (mode === "max") {
        var m = st.max || {}
        if (m.state === "paused")
            res = { text: "Max ⏸", mode: "max", color: "max", dim: true }
        else
            res = { text: m.fans === "max" ? "Max·F" : m.fans === "boost" ? "Max·B"
                          : m.fans === "early" ? "Max·B+" : "Max",
                    mode: "max", color: "max", dim: false }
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
    // The fan mode, not their speed: only the --deep status (popup open)
    // reads the fans, so any speed here would be an old one.
    var parts = ["holding performance"]
    var fans = FAN_MODES.indexOf(m.fans) >= 0 ? m.fans : null
    if (m.fans_state === "max")
        parts.push(fans && fans !== "max" ? "fans " + fans + ", full speed" : "fans max")
    else if (fans) parts.push("fans " + fans)
    if (m.last_tick)
        parts.push("keep-alive " + Math.max(0, Math.round(nowSec - m.last_tick)) + " s ago")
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
    return Math.round(w) + " W"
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
// glyph still tells the mode, and "—" stands in for a missing reading.
// With withGpu, an awake and busy dGPU adds its draw: "21 W · 19 W".
function withWatts(label, showWatts, entry, nowSec, withGpu) {
    if (!showWatts) return label
    var text = "—"
    if (wattsFresh(entry, nowSec)) {
        var gpu = withGpu ? gpuWatts(entry, nowSec) : null
        text = gpu === null ? formatWatts(entry.cpu_w)
                            : formatWatts(entry.cpu_w) + " \u00b7 " + formatWatts(gpu)
    }
    return { text: text, mode: label.mode, color: label.color, dim: label.dim }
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

// Popup chart and hero colours: [dark, light].
var PALETTE = {
    cpu: ["#3987e5", "#2a78d6"], gpu: ["#d55181", "#b8406f"],
    charging: ["#199e70", "#14855c"], battery: ["#d95926", "#c2501f"],
    held: ["#4a5259", "#b9c0c7"], eco: ["#3cb878", "#17784a"],
    normal: ["#9aa5b1", "#5d6b78"], max: ["#f5a524", "#a35300"]
}

function palette(dark) {
    var out = {}
    for (var k in PALETTE) out[k] = PALETTE[k][dark ? 0 : 1]
    return out
}

// The last RING_SECS of sampler records, kept for the watts chart.
var RING_SECS = 600

// A new ring with rec appended. A null rec, one without a numeric `at`, and
// one not newer than the last entry (the same record read twice) are ignored.
function ringPush(ring, rec, spanSec) {
    var out = ring ? ring.slice() : []
    if (!rec || typeof rec.at !== "number") return out
    if (out.length && rec.at <= out[out.length - 1].at) return out
    out.push(rec)
    var from = rec.at - spanSec
    return out.filter(function(e) { return e.at >= from })
}

// The ring's records from the last spanSec before now. The ring is trimmed
// against its own newest record, so once the sampler stops (or the laptop
// sleeps) an old ring would still pass for "the last 10 min"; this does not.
function ringWindow(ring, now, spanSec) {
    if (typeof now !== "number" || !isFinite(now)) return []
    var from = now - spanSec
    return (ring || []).filter(function(e) { return e && typeof e.at === "number" && e.at >= from })
}

// Lowest and highest CPU watts in the ring and the share of samples at the
// PL1 limit (null without PL1); null for an empty ring.
function ringStats(ring, pl1) {
    var w = (ring || []).filter(function(e) { return typeof e.cpu_w === "number" })
    if (!w.length) return null
    var lo = Infinity, hi = -Infinity, at = 0
    w.forEach(function(e) {
        lo = Math.min(lo, e.cpu_w); hi = Math.max(hi, e.cpu_w)
        if (typeof pl1 === "number" && e.cpu_w >= pl1 - 1.5) at++
    })
    return {
        lo: Math.round(lo), hi: Math.round(hi), n: w.length,
        atLimitPct: typeof pl1 === "number" ? Math.round(100 * at / w.length) : null
    }
}

// [[t, value or null]] for one chart line; null is a gap (GPU asleep,
// old sampler without temperatures).
function ringSeries(ring, key) {
    return (ring || []).map(function(e) {
        var v = null
        if (key === "cpu") v = e.cpu_w
        else if (key === "temp") v = e.temp_c
        else if (key === "gpu" && e.gpu && e.gpu.state === "active")
            v = e.gpu.power_w
        return [e.at, typeof v === "number" ? v : null]
    })
}

function num(v) { return typeof v === "number" ? v : null }

// The CPU chart's axis: Intel up to PL2, otherwise a round number above the
// recent peak.
function cpuScale(cpu, cpuEco, peak) {
    var c = cpu || {}
    var pl1 = num(c.eff_pl1_w) !== null ? c.eff_pl1_w : num(c.pl1_w)
    var pl2 = num(c.eff_pl2_w) !== null ? c.eff_pl2_w : num(c.pl2_w)
    if (cpuEco === "freq" || pl1 === null || pl2 === null) {
        var max = Math.ceil(Math.max(peak || 0, 20) * 1.2 / 10) * 10
        return { max: max, pl1: null, pl2: null, end: max + " W" }
    }
    return { max: pl2, pl1: pl1, pl2: pl2, end: pl1 < pl2 ? "PL2 " + pl2 + " W" : pl2 + " W" }
}

// The dGPU chart's axis: 131 W with Dynamic Boost, the base limit marked.
function gpuScale(reading) {
    var base = reading && num(reading.limit_w) !== null ? reading.limit_w : 80
    return { max: Math.max(131, base), base: base, end: "of 131 W" }
}

// Why the CPU draws what it draws, for the hero line.
function cpuCause(limits, st, tempC) {
    st = st || {}
    if (st.max && st.max.state === "paused") {
        var why = st.max.pause_reason
        return { text: why === "battery" ? "Paused on battery"
                     : why === "fans settling" ? "Paused while the fans settle" : "Paused",
                 strong: false }
    }
    if (limits === null || limits === undefined) return { text: "", strong: false }
    var heat = ["thermal", "PROCHOT", "avg thermal", "VR thermal"]
    if (limits.some(function(l) { return heat.indexOf(l) >= 0 }))
        return { text: isFinite(tempC) && typeof tempC === "number"
            ? "Held by heat, " + Math.round(tempC) + " °C" : "Held by heat", strong: true }
    var c = st.cpu || {}
    var which = limits.indexOf("PL1") >= 0 ? "PL1" : limits.indexOf("PL2") >= 0 ? "PL2" : ""
    if (which) {
        var w = which === "PL1"
            ? (num(c.eff_pl1_w) !== null ? c.eff_pl1_w : num(c.pl1_w))
            : (num(c.eff_pl2_w) !== null ? c.eff_pl2_w : num(c.pl2_w))
        return { text: w !== null ? "At the " + w + " W limit" : "At the power limit", strong: true }
    }
    if (limits.length)
        return { text: "Held by " + (CPU_LIMIT_WORDS[limits[0]] || limits[0]), strong: true }
    return { text: "Running free", strong: false }
}

// Why the dGPU is awake, for the hero line.
function gpuCause(dgpu) {
    if (!dgpu || dgpu.runtime_status !== "active") return "Nothing holds it"
    var names = keepers(dgpu.holders).map(function(h) { return h.name }).sort()
    if (!names.length) return "Nothing holds it"
    return "For " + joinNames(names)
}

// "a", "a and b", "a, b and c".
function joinNames(names) {
    if (names.length < 2) return names.join("")
    return names.slice(0, -1).join(", ") + " and " + names[names.length - 1]
}

// The holders that keep the dGPU awake: awake and not just following (keeps_awake).
function keepers(holders) {
    return (holders || []).filter(function(h) { return h && h.awake && !h.follower })
}

function heroBatteryLine(onAc, batteryW, minutesLeft) {
    if (onAc || typeof batteryW !== "number" || !isFinite(batteryW)) return ""
    var s = "Whole laptop " + Math.round(batteryW) + " W from the battery"
    var left = minutesText(minutesLeft)
    return left ? s + ", " + left + " left" : s
}

// The hero chart's GPU legend, from the window's last record; with no record
// in the last ten minutes it says nothing about the GPU (the GPU column, from
// the status, may say it is awake).
function chartLegendGpu(lastRec) {
    if (!lastRec) return "No fresh reading"
    var g = lastRec.gpu
    return g && g.state === "active" ? "GPU" : "GPU asleep, no reading"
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
    out.fans = { available: f.available, live: false, rpm: [], pwm_enable: null }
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

// No root: the history file is world-readable. With gpuLog the GPU wake log
// (gpu-log's answer for 24 h) comes with it, as "gpu_log".
function chargeHistoryCommand(helper, hours, gpuLog) {
    return helper + " --json charge-history --hours " + (hours === 168 ? 168 : 24)
        + (gpuLog === true ? " --gpu-log" : "")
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
    if (secs > 0 && secs < 30) return "<1 min"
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

// ── Battery summary, week rows and drain per mode ───────────────────────────
// Rows are [t, cap, ac, mode, status, event, power]; power is "eco" | "normal"
// | "max" | null, and missing on rows from before it was logged.
// A row-to-row gap longer than this is unlogged (shutdown or logged off): it
// counts as nothing and breaks lines and drains.
var GAP_SECS = 2 * 3600 + 600
// Before a service start the gap is the shutdown: a row counts an hour at most.
var START_GAP_SECS = 3600

// The usable rows: damaged ones (not a row, no time, no capacity) and rows
// older than the one before them (clock set back) are dropped.
function batteryRows(points) {
    var out = [], last = -Infinity
    for (var i = 0; i < (points || []).length; i++) {
        var r = points[i]
        if (!r || typeof r !== "object" || typeof r[0] !== "number" || typeof r[1] !== "number") continue
        if (r[0] < last) continue
        last = r[0]
        out.push(r)
    }
    return out
}

// The history as spans { a, b, state, power, ac, capA, capB, nextAc }: what the
// machine was doing from a to b. capB / nextAc are null where no row follows
// or a boot cut the span.
// "asleep" runs from a sleep row to the next wake/start (it may be long: the
// gap rule does not apply), with ac null when AC changed meanwhile and held
// when it went to sleep on AC without charging.
function batterySpans(points, now) {
    var rows = batteryRows(points), out = []
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i], power = r[6] || null
        if (r[5] === "sleep") {
            var j = i + 1
            while (j < rows.length && rows[j][5] !== "wake" && rows[j][5] !== "start") j++
            var end = j < rows.length ? rows[j] : null
            var woke = end && end[5] === "wake"
            var ac = typeof r[2] === "boolean" ? r[2] : null
            if (woke && end[2] !== r[2]) ac = null
            out.push({ a: r[0], b: end ? end[0] : now, state: "asleep", power: power, ac: ac,
                       held: ac === true && chargeState(r) === "held",
                       capA: r[1], capB: woke ? end[1] : null, nextAc: woke ? end[2] : null })
            i = j - 1
            continue
        }
        var next = rows[i + 1], to = next ? next[0] : now
        // The service writes a row at least hourly, so before its start (a
        // boot) the last row is good for an hour at most: what follows was
        // off, and no reading ends the span (it is drawn flat).
        var cut = !!next && next[5] === "start" && next[0] - r[0] > START_GAP_SECS
        if (cut) to = r[0] + START_GAP_SECS
        if (to <= r[0] || to - r[0] > GAP_SECS) continue
        out.push({ a: r[0], b: to, state: chargeState(r), power: power, ac: r[2],
                   capA: r[1], capB: next && !cut ? next[1] : null, nextAc: next && !cut ? next[2] : null })
    }
    return out
}

function spanOverlap(s, a, b) { return Math.max(0, Math.min(s.b, b) - Math.max(s.a, a)) }

// Percent points the span lost inside [a, b] (never negative), pro rata when
// it is cut by the window.
function spanDrop(s, a, b) {
    var len = s.b - s.a
    if (s.capB === null || len <= 0) return 0
    return Math.max(0, s.capA - s.capB) * spanOverlap(s, a, b) / len
}

// What the last `hours` hours were spent on. `stop` is the charge limit; the
// numbers here do not depend on it.
function batterySummary(points, now, hours, stop) {
    var from = now - hours * 3600
    var spans = batterySpans(points, now)
    var sum = { onBattery: { secs: 0, pct: 0 }, charged: null,
                asleep: { secs: 0, ac: null, held: false, battSecs: 0 }, held: { secs: 0 } }
    var drop = 0, acSecs = 0, unknown = 0, held = false
    spans.forEach(function(s) {
        var secs = spanOverlap(s, from, now)
        if (secs <= 0) return
        if (s.state === "battery") {
            sum.onBattery.secs += secs
            drop += spanDrop(s, from, now)
        } else if (s.state === "charging") {
            if (!sum.charged) sum.charged = { from: s.capA, to: s.capA, secs: 0 }
            sum.charged.secs += secs
            sum.charged.to = Math.max(sum.charged.to, s.capB === null ? s.capA : s.capB)
        } else if (s.state === "held") {
            sum.held.secs += secs
        } else {
            sum.asleep.secs += secs
            if (s.ac === true) { acSecs += secs; if (s.held) held = true }
            else if (s.ac === false) sum.asleep.battSecs += secs
            else unknown += secs
        }
    })
    sum.onBattery.pct = Math.round(drop)
    if (sum.asleep.secs > 0 && unknown === 0)
        sum.asleep.ac = sum.asleep.battSecs === 0 ? true : acSecs === 0 ? false : null
    sum.asleep.held = sum.asleep.ac === true && held
    return sum
}

// "3 h 30 min", "55 h", "40 min"
function spanText(secs) {
    var m = Math.round(secs / 60)
    return m >= 60 && m % 60 === 0 ? m / 60 + " h" : sleepDuration(secs)
}

// Four [label, value, note] rows under the Battery chart.
function summaryFacts(sum, hours, stop) {
    var week = hours > 24, s = sum || {}
    var known = typeof stop === "number" && isFinite(stop)
    var ob = s.onBattery || { secs: 0, pct: 0 }, ch = s.charged, as = s.asleep || { secs: 0 }
    var hd = s.held || { secs: 0 }
    var drop = ob.pct > 0 ? "−" + ob.pct + " %" : "0 %"
    var onBat = ["On battery", ob.secs > 0 ? spanText(ob.secs) : "none",
                 ob.secs > 0 ? drop + (week ? " in 7 days" : "") : ""]
    var charged
    if (week) {
        var full = ch && ch.to >= 100
        charged = ["Charged to 100 %", full ? ch.from + " → 100 %" : "never",
                   full ? "in " + spanText(ch.secs)
                   : !ch ? "no charging logged" : hd.secs > 0 ? "care held it" : ""]
    } else {
        charged = ["Charged", ch ? ch.from + " → " + ch.to + " %" : "none",
                   ch ? "in " + spanText(ch.secs) : ""]
    }
    var asleep = ["Asleep", "none", ""]
    if (as.secs > 0) {
        if (as.ac === true) asleep = ["Asleep", spanText(as.secs) + " on AC", as.held && known ? "held at " + stop + " %" : ""]
        else if (as.ac === false) asleep = ["Asleep", spanText(as.secs) + " on battery", ""]
        else asleep = ["Asleep", spanText(as.secs),
                       as.battSecs > 0 ? spanText(as.battSecs) + " on battery" : ""]
    }
    var held = [known ? "Held at " + stop + " %" : "Held on AC", hd.secs > 0 ? spanText(hd.secs) : "none",
                hd.secs > 0 ? "not charging" : ""]
    return [onBat, charged, asleep, held]
}

// The chart's lower edge: the lowest reading less 10 points, to a multiple
// of 10, between 0 and 40.
function chartYMin(points) {
    var rows = batteryRows(points)
    if (!rows.length) return 0
    var low = Math.min.apply(null, rows.map(function(r) { return r[1] }))
    return Math.min(40, Math.max(0, Math.floor((low - 10) / 10) * 10))
}

// Markers for the chart: unplug / plug / mode change on battery / the first
// held row after charging ("stop") / the lowest point / now.
function chartEvents(points, now) {
    var rows = batteryRows(points), out = [], low = null
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i], prev = rows[i - 1]
        var kind = null
        if (r[5] === "unplug") kind = "unplug"
        else if (r[5] === "plug") kind = "plug"
        else if (r[5] === "mode" && chargeState(r) === "battery") kind = "mode"
        else if (prev && chargeState(prev) === "charging" && chargeState(r) === "held") kind = "stop"
        if (kind) out.push({ t: r[0], cap: r[1], kind: kind })
        if (!low || r[1] < low[1]) low = r
    }
    if (low) out.push({ t: low[0], cap: low[1], kind: "low", label: low[1] + " %" })
    var last = rows[rows.length - 1]
    if (last && now - last[0] <= GAP_SECS) out.push({ t: now, cap: last[1], kind: "now" })
    return out.sort(function(a, b) { return a.t - b.t })
}

// Seven rows of the last seven local days, oldest first: the day's readings,
// its spans cut to the day, the percent used on battery (null: none), the
// day's bounds a..b and its charge line (spanLine).
function weekRows(points, now) {
    var rows = batteryRows(points), spans = batterySpans(points, now)
    var today = new Date(now * 1000), out = []
    for (var k = 6; k >= 0; k--) {
        var d0 = new Date(today.getFullYear(), today.getMonth(), today.getDate() - k)
        var d1 = new Date(today.getFullYear(), today.getMonth(), today.getDate() - k + 1)
        var a = d0.getTime() / 1000, b = d1.getTime() / 1000
        var daySpans = [], used = 0, battery = 0
        spans.forEach(function(s) {
            var secs = spanOverlap(s, a, b)
            if (secs <= 0) return
            daySpans.push({ a: Math.max(s.a, a), b: Math.min(s.b, b), state: s.state, power: s.power })
            if (s.state === "battery") { battery += secs; used += spanDrop(s, a, b) }
        })
        out.push({
            label: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d0.getDay()],
            today: k === 0,
            used: battery > 0 ? Math.round(used) : null,
            series: rows.filter(function(r) { return r[0] >= a && r[0] < b })
                        .map(function(r) { return [r[0], r[1]] }),
            spans: daySpans, a: a, b: b, line: spanLine(spans, a, b) })
    }
    return out
}

// Percent per hour (negative: draining) for each power mode awake on battery,
// and asleep on battery, each { pctPerHour, hours } or null under half an hour.
// Pairs of rows both on battery (ac === false), not across a sleep or a gap;
// the earlier row's power gets the pair. Rows without power feed no mode.
function drainPerMode(points, now) {
    var acc = { eco: [0, 0], normal: [0, 0], max: [0, 0], asleep: [0, 0] }   // [secs, lost]
    batterySpans(points, now).forEach(function(s) {
        if (s.capB === null || s.ac !== false) return
        var key = null
        if (s.state === "asleep") key = "asleep"
        else if (s.state === "battery" && s.nextAc === false && acc[s.power]) key = s.power
        if (!key) return
        acc[key][0] += s.b - s.a
        acc[key][1] += s.capA - s.capB
    })
    var out = {}
    for (var k in acc) {
        var h = acc[k][0] / 3600
        out[k] = h >= 0.5 ? { pctPerHour: -acc[k][1] / h, hours: h } : null
    }
    return out
}

// "−6.5 %/h"; a drain that rounds to nothing is "0.0 %/h", never "−0.0".
function drainText(v) {
    if (typeof v !== "number") return ""
    var a = Math.abs(v).toFixed(1)
    return (a === "0.0" ? "" : "−") + a + " %/h"
}

// Only when both drain: nothing against nothing is no finding.
function drainHint(d) {
    if (!d || !d.asleep || !d.eco) return ""
    var asleep = Math.abs(d.asleep.pctPerHour), eco = Math.abs(d.eco.pctPerHour)
    if (!(asleep > 0) || !(eco > 0)) return ""
    return asleep >= 0.6 * eco
        ? "Asleep on battery costs almost as much as Eco awake: this laptop sleeps in s2idle." : ""
}

var MODE_NAMES = { eco: "Eco", normal: "Normal", max: "Max" }
var BATTERY_STATE_TEXT = { charging: "charging", battery: "on battery", held: "held on AC", asleep: "asleep" }

// The bars under "On battery, per hour": one row per mode and asleep, each a
// share of the largest drain; a mode without half an hour on battery says so.
function drainRows(d) {
    var src = d || {}, ids = ["eco", "normal", "max", "asleep"], top = 0
    ids.forEach(function(id) {
        var v = src[id] ? src[id].pctPerHour : null
        if (typeof v === "number") top = Math.max(top, Math.abs(v))
    })
    return ids.map(function(id) {
        var v = src[id] && typeof src[id].pctPerHour === "number" ? src[id].pctPerHour : null
        return { id: id, name: MODE_NAMES[id] || "Asleep", value: v,
                 frac: v !== null && top > 0 ? Math.abs(v) / top : 0,
                 text: v !== null ? drainText(v) : "not enough time on battery yet" }
    })
}

// The charge a span shows at time t: a straight line from capA to capB, or
// flat where no row follows it.
function spanCapAt(s, t) {
    if (s.capB === null || s.capB === undefined || !(s.b > s.a)) return s.capA
    var f = Math.max(0, Math.min(1, (t - s.a) / (s.b - s.a)))
    return s.capA + (s.capB - s.capA) * f
}

// The charge line inside [a, b]: one piece per span, cut to the window,
// dashed (asleep) where nothing was read. Gaps between spans stay empty.
function spanLine(spans, a, b) {
    var out = []
    var list = spans || []
    list.forEach(function(s) {
        var lo = Math.max(s.a, a), hi = Math.min(s.b, b)
        if (!(hi > lo)) return
        out.push({ a: lo, b: hi, capA: spanCapAt(s, lo), capB: spanCapAt(s, hi), asleep: s.state === "asleep" })
    })
    return out
}

// The state strip inside [a, b]: back-to-back spans of one state are one
// block (the hourly rows would otherwise cut it into slivers).
function stateBlocks(spans, a, b) {
    var out = []
    var list = spans || []
    list.forEach(function(s) {
        var lo = Math.max(s.a, a), hi = Math.min(s.b, b)
        if (!(hi > lo)) return
        var last = out[out.length - 1]
        if (last && last.state === s.state && last.b === lo) last.b = hi
        else out.push({ a: lo, b: hi, state: s.state })
    })
    return out
}

// A week row's right-hand column.
function weekUsedText(row) {
    var r = row || {}
    if (typeof r.used === "number") return r.used > 0 ? "−" + r.used + " %" : "0 %"
    return (r.spans || []).length > 0 ? "on AC" : "no data"
}

// What the meter's colour says: charging, on battery, or neither (on AC).
function batteryState(b) {
    if (!b) return "held"
    if (b.status === "Charging") return "charging"
    if (b.status === "Discharging") return "battery"
    return "held"
}

// The Battery section's caption: what the battery does, then its health.
function batterySub(b) {
    if (!b) return ""
    var left = minutesText(b.minutes_left), lead = ""
    var target = b.limit && typeof b.limit.stop === "number" ? b.limit.stop : 100
    if (b.status === "Discharging") lead = "On battery" + (left ? ", " + left + " left" : "")
    else if (b.status === "Charging")
        lead = left ? "Charging, " + left + " to " + target + " %" : "Charging to " + target + " %"
    else if (b.charge_mode === "inhibit-charge" && typeof b.capacity === "number")
        lead = "Held at " + b.capacity + " %, running from the adapter"
    else if (b.status) lead = capitalised(String(b.status).toLowerCase()) + ", running from the adapter"
    var parts = []
    if (lead) parts.push(lead + ".")
    if (typeof b.health_pct === "number") parts.push("Health " + b.health_pct + " % of design.")
    return parts.join(" ")
}

// A chart marker in words, for the tooltip.
function chartEventText(e, spans) {
    var at = " at " + e.cap + " %"
    if (e.kind === "unplug") return "Unplugged" + at
    if (e.kind === "plug") return "Plugged in" + at
    if (e.kind === "stop") return "Charging stopped" + at
    if (e.kind === "wake") return "Woke up" + at
    if (e.kind === "sleep")
        return "Went to sleep" + (e.ac === true ? " on AC" : e.ac === false ? " on battery" : "") + at
    if (e.kind === "mode") {
        var s = (spans || []).filter(function(x) { return x.a === e.t })[0]
        return s && MODE_NAMES[s.power] ? MODE_NAMES[s.power] + " on" + at : "Mode changed" + at
    }
    return ""
}

// The chart's tooltip at time t: "10:00", then "73 % · on battery, Eco",
// then the marker within `slack` seconds, if any (sleeps and wakes count).
function batteryTip(spans, events, t, slack) {
    var list = spans || [], s = null
    for (var i = 0; i < list.length; i++) {
        if (t >= list[i].a && t < list[i].b) { s = list[i]; break }
        if (t === list[i].b) s = list[i]
    }
    var head = clockText(t)
    if (!s) return head + "\nno readings"
    var line
    if (s.state === "asleep") {
        var gone = s.capB !== null && s.capB !== s.capA
        line = (gone ? s.capA + " → " + s.capB : s.capA) + " % · asleep"
            + (s.ac === true ? " on AC" : s.ac === false ? " on battery" : "")
    } else {
        line = Math.round(spanCapAt(s, t)) + " % · " + BATTERY_STATE_TEXT[s.state]
            + (MODE_NAMES[s.power] ? ", " + MODE_NAMES[s.power] : "")
    }
    var marks = (events || []).filter(function(e) {
        return e.kind === "unplug" || e.kind === "plug" || e.kind === "mode" || e.kind === "stop"
    })
    list.forEach(function(x) {
        if (x.state !== "asleep") return
        marks.push({ t: x.a, cap: x.capA, kind: "sleep", ac: x.ac })
        if (x.capB !== null) marks.push({ t: x.b, cap: x.capB, kind: "wake" })
    })
    var near = null
    marks.forEach(function(e) {
        var d = Math.abs(e.t - t)
        if (d <= slack && (near === null || d < Math.abs(near.t - t))) near = e
    })
    var ev = near ? chartEventText(near, list) : ""
    return head + "\n" + line + (ev ? "\n" + ev : "")
}

function careLine(stop) {
    if (typeof stop !== "number" || !isFinite(stop)) return ""
    return "Stops charging at " + stop + " %, resumes at " + (stop - 5) + " %, also while asleep on AC."
}


// Sustained CPU watts Eco writes per level (Intel); the same numbers as levelText.
var ECO_PL1 = { gentle: 35, deep: 25, deepest: 20 }

function capitalised(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : "" }

// The factory PL1 in watts, for the Normal tile. In Eco: the value Eco saved
// before it wrote its own (the first readable path of the rapl_pl1 knob). In
// Normal: the live value, which is the factory one there. In Max (its own
// limit) and in Eco without a saved knob: null.
function factoryPl1(st) {
    var c = (st && st.cpu) || {}
    if (st && st.mode === "eco") {
        var knobs = st.knobs || []
        for (var i = 0; i < knobs.length; i++) {
            if (knobs[i].id !== "rapl_pl1" || !knobs[i].saved) continue
            for (var p in knobs[i].saved) {
                var uw = Number(knobs[i].saved[p])
                if (isFinite(uw) && uw > 0) return Math.round(uw / 1000000)
            }
        }
    }
    return st && st.mode === "normal" ? num(c.pl1_w) : null
}

// The small print under a mode tile.
function modeTileSpec(mode, st, o) {
    o = o || {}
    st = st || {}
    if (mode === "eco") {
        if (st.cpu_eco === "freq") {
            if (o.level === "deepest")
                return "Clock ceiling " + (isFinite(o.maxPct) && typeof o.maxPct === "number"
                                           ? Math.min(o.maxPct, 30) : 30) + " %"
            // The ceiling Eco applies at Deep: the same clamp as commandsFor.
            if (o.level === "deep")
                return "Clock ceiling " + Math.max(20, Math.min(100, Math.round(Number(o.maxPct)) || 40)) + " %"
            return "No CPU cap"
        }
        return (ECO_PL1[o.level] || ECO_PL1.gentle) + " W limit"
    }
    if (mode === "normal") {
        var w = factoryPl1(st)
        return w !== null ? w + " W, factory" : "Factory limits"
    }
    if (st.max && st.max.state === "paused") return "Paused"
    var pl1 = st.cpu ? num(st.cpu.pl1_w) : null
    return st.mode === "max" && pl1 !== null ? pl1 + " W held" : "Full power"
}

function maxUnsupportedText(st) {
    if (!st || st.max_supported !== false) return ""
    return st.max_unsupported_reason || ""
}

// The limits section's one-liner; cause is cpuCause().text. With nothing
// to say: no fresh reading while "Show watts" is on, else how to get one.
function limitsSub(stats, pl1, cause, showWatts) {
    cause = cause || ""
    if (!stats) return cause || (showWatts ? "No fresh reading"
                                           : "Turn on \"Show watts\" to see what holds the CPU back.")
    var s = (cause ? cause + ". " : "") + "Last 10 min " + stats.lo + "–" + stats.hi + " W"
    if (num(pl1) !== null && num(stats.atLimitPct) !== null)
        s += ", at the limit " + stats.atLimitPct + " % of the time"
    return s + "."
}

function heatSeverity(tempC, tjC) {
    if (num(tempC) === null || num(tjC) === null) return "normal"
    if (tempC >= tjC - 5) return "negative"
    if (tempC >= tjC - 15) return "warning"
    return "normal"
}

// Where the CPU starts throttling: the 8BAB's TCC offset is 3 °C; the other
// boards have no known offset, so TjMax itself. null without TjMax.
function throttleAt(st) {
    var tj = st && st.cpu ? num(st.cpu.tjmax_c) : null
    if (tj === null) return null
    return st.board === "8BAB" ? tj - 3 : tj
}

function heatSub(st) {
    st = st || {}
    var parts = []
    var rpm = ((st.fans && st.fans.rpm) || []).filter(function(r) { return num(r) !== null })
    if (rpm.length) {
        var stopped = rpm.every(function(r) { return r === 0 })
        parts.push(stopped ? "Fans stopped." : "Fans " + rpm.join(" / ") + " rpm.")
    }
    var tj = throttleAt(st), t = num(st.pkg_temp_c)
    if (tj !== null && t !== null) {
        var d = Math.round(tj - t)
        parts.push(d > 0 ? d + " °C below throttling." : "At the throttling point.")
    }
    if (fanDriverWarning(st) !== "") parts.push("Fans may stop after profile changes.")
    // The only guard against 0 rpm under load where the driver can stop the
    // fans: that it is gone shows without opening the section.
    if (st.fan_stall && st.fan_stall.state === "unreadable") parts.push("Fan watch off until reboot.")
    return parts.join(" ")
}

// The Heat caption's height in lines: two where a warning joins the reading.
function heatSubLines(st) {
    st = st || {}
    return fanDriverWarning(st) !== "" || (st.fan_stall && st.fan_stall.state === "unreadable") ? 2 : 1
}

// The share of the ring's records each limit was active in, biggest first.
// Records without a cpu_limit list (older sampler) are not counted.
function limitShares(ring) {
    var recs = (ring || []).filter(function(e) { return e && Array.isArray(e.cpu_limit) })
    if (!recs.length) return []
    var count = {}, order = []
    recs.forEach(function(e) {
        e.cpu_limit.forEach(function(n) {
            if (!(n in count)) { count[n] = 0; order.push(n) }
            count[n]++
        })
    })
    return order.map(function(n) { return { name: n, pct: Math.round(100 * count[n] / recs.length) } })
        .sort(function(a, b) { return b.pct - a.pct })
}

function percentText(s) {
    var m = /^\s*(\d+)\s*%?\s*$/.exec(String(s === null || s === undefined ? "" : s))
    return m ? m[1] + " %" : null
}

function knobById(st, id) {
    var ks = (st && st.knobs) || []
    for (var i = 0; i < ks.length; i++) if (ks[i].id === id) return ks[i]
    return null
}

// The CPU's clock ceiling: intel_pstate's percent (max_pct) or, where there
// is none (amd-pstate on a Ryzen), cpufreq's scaling_max_freq (max_freq).
function ceilingKnob(st) {
    return knobById(st, "max_pct") || knobById(st, "max_freq")
}

// A clock speed as the helper writes it ("2154 MHz"), or null.
function mhzText(s) {
    var m = /^\s*(\d+)\s*MHz\s*$/.exec(String(s === null || s === undefined ? "" : s))
    return m ? m[1] + " MHz" : null
}

// The Limits section's value: PL1 on Intel, the clock ceiling on AMD.
function limitsValue(st) {
    st = st || {}
    var c = st.cpu || {}
    if (st.cpu_eco === "freq") {
        var k = ceilingKnob(st)
        var p = k ? percentText(k.current_human) || mhzText(k.current_human) : null
        return p !== null ? "Ceiling " + p : ""
    }
    var pl1 = num(c.eff_pl1_w) !== null ? c.eff_pl1_w : num(c.pl1_w)
    return pl1 !== null ? "PL1 " + pl1 + " W" : ""
}

// The limit knobs, now and as Eco found them (what they are without Eco).
function limitRows(st) {
    st = st || {}
    var eco = st.mode === "eco"
    var rows = []
    function first(saved) {
        for (var p in saved || {}) return saved[p]
        return null
    }
    function add(label, k, found) {
        if (!k || !k.current_human) return
        var now = percentText(k.current_human) || k.current_human
        var without = now
        if (eco) {
            var f = found(first(k.saved), k)
            if (f !== null) without = f
        }
        rows.push({ label: label, now: now, without: without })
    }
    function watts(v) {
        var uw = Number(v)
        return v !== null && isFinite(uw) && uw > 0 ? Math.round(uw / 1000000) + " W" : null
    }
    add("Sustained", knobById(st, "rapl_pl1"), watts)
    add("Bursts", knobById(st, "rapl_pl2"), watts)
    add("Clock ceiling", ceilingKnob(st), function(v, k) {
        if (k.id === "max_pct") return v !== null ? percentText(v) : null
        // max_freq: kHz. The helper says it when every CPU had the same.
        var was = mhzText(k.saved_human)
        if (was !== null) return was
        var khz = Number(v)
        return v !== null && isFinite(khz) && khz > 0 ? Math.round(khz / 1000) + " MHz" : null
    })
    return rows
}

var EC_8A17_NOTE = "On this laptop the embedded controller caps the CPU at 45 W " +
    "after 20 to 40 s of full load, whatever the profile; the GPU " +
    "keeps its full limit. Max keeps the profile and the fans where " +
    "you put them and cannot lift that cap."

// The EC's power cap: the 8A17's own (no keep-alive holds it off), or, in
// Max on the other boards, whether the keep-alive holds the 120 s 44 W
// fallback off. "" elsewhere.
function ecLine(st, nowSec) {
    st = st || {}
    if (st.board === "8A17") return EC_8A17_NOTE
    if (st.mode !== "max") return ""
    var m = st.max
    if (!m || m.state !== "active") return "EC 44 W fallback: not held off while paused"
    return "EC 44 W fallback: held off" + (m.last_tick
        ? ", keep-alive " + Math.max(0, Math.round(nowSec - m.last_tick)) + " s ago" : "")
}

// The ecLine's colour: the 44 W fallback held off by the keep-alive reads
// positive, not held off (paused) neutral; the 8A17's note and "" stay muted.
function ecTone(st) {
    st = st || {}
    if (st.board === "8A17" || st.mode !== "max") return ""
    return st.max && st.max.state === "active" ? "positive" : "neutral"
}

// The dGPU runs hot from 85 °C: its temperature reads in the warning colour.
function gpuHot(g) {
    return !!g && typeof g.temp_c === "number" && g.temp_c >= 85
}

// Who runs the fans: Max with a fan choice, else the firmware.
function fanControlText(st) {
    st = st || {}
    var own = "the laptop's own curve"
    var m = st.max
    if (st.mode !== "max" || !m || m.state !== "active") return own
    if (m.fans_state === "max") return "Max: fans at full speed"
    if (m.fans === "boost") return "Max: fans on Boost"
    if (m.fans === "early") return "Max: fans on Early"
    return "Max: " + own
}

// A helper's stderr for the alert: of a Python traceback only its last
// line (the exception and its message), anything else as it is.
function errorTail(text) {
    var s = String(text === null || text === undefined ? "" : text)
    if (s.indexOf("Traceback (most recent call last)") < 0) return s.trim()
    var lines = s.split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
    return lines.length ? lines[lines.length - 1] : s.trim()
}

// The one alert the popup shows: a fan stall that is going on, else an
// action error, else a status error. retry is for the action error with a
// known target. "Nothing changed" is said only of a mode switch that touched
// nothing: o.partial when a step went through (max off before a failed eco
// on, knobs Eco could set), and o.from, the mode it started from, when the
// mode moved anyway.
function alertFor(o) {
    o = o || {}
    var current = capitalised(o.mode)
    // Released and unreadable are history: the Heat section shows them; the
    // record stays in /run until a reboot.
    var fs = o.st && o.st.fan_stall
    var stall = fs && (fs.state === "checking" || fs.state === "stalled") ? fanStallText(o.st) : ""
    if (stall) {
        var text = stall.replace(/[;:] (.)/, function(_, c) { return ". " + c.toUpperCase() })
        return { kind: "stall", retry: false, text: text + (/[.!?]$/.test(text) ? "" : ".") }
    }
    if (o.actionError) {
        var reason = errorTail(o.actionError)
        // "Busy" reads "busy"; "RAPL", "NVIDIA" and "PermissionError" keep
        // their capitals.
        if (/^[A-Z][a-z]+(?![A-Za-z])/.test(reason)) reason = reason.charAt(0).toLowerCase() + reason.slice(1)
        if (!/[.!?]$/.test(reason)) reason += "."
        var target = capitalised(o.pendingMode)
        var head = !target ? "The change didn't apply"
            : target + (o.pendingMode === "max" ? " didn't start"
                        : o.pendingMode === "eco" ? " didn't turn on" : " didn't apply")
        var unchanged = !!target && !o.partial && (!o.from || o.from === o.mode)
        return { kind: "error", retry: !!target,
                 text: head + ": " + reason + (unchanged ? " Nothing changed. " + current + " is still on." : "") }
    }
    if (o.statusError)
        return { kind: "error", retry: false, text: "Status could not be read: " + errorTail(o.statusError) }
    return null
}

function modeForKey(text) {
    return { "1": "eco", "2": "normal", "3": "max" }[text] || null
}

var SECTION_IDS = ["gpuHolder", "limits", "heat", "gpu", "battery", "eco"]

function openSet(str) {
    return String(str || "").split(",").filter(function(id) { return SECTION_IDS.indexOf(id) >= 0 })
}

function toggleOpen(str, id) {
    if (SECTION_IDS.indexOf(id) < 0) return openSet(str).join(",")
    var set = openSet(str), at = set.indexOf(id)
    if (at >= 0) set.splice(at, 1); else set.push(id)
    return set.join(",")
}

// "was 55 W": the value a knob had before Eco (status' saved_human), while
// Eco is on and the value now is another one; "" otherwise.
function knobWas(st, k) {
    if (!st || st.mode !== "eco" || !k) return ""
    var was = k.saved_human
    if (typeof was !== "string" || was === "" || was === k.current_human) return ""
    return "was " + was
}

// "5 in place": the knobs of the level Eco holds right now.
function ecoChangesValue(st) {
    var n = 0
    var knobs = (st && st.knobs) || []
    for (var i = 0; i < knobs.length; i++) {
        var k = knobs[i]
        if (k.in_level && !k.managed && k.eco_target !== null &&
                k.eco_target !== undefined && k.at_eco) n++
    }
    return n + " in place"
}


// ---- dGPU lanes, holders and the Flatpak fix --------------------------------

function holderNames(ev) {
    var out = []
    ;(ev.holders || []).forEach(function(h) {
        if (h && h.name && out.indexOf(h.name) < 0) out.push(h.name)
    })
    return out
}

// Awake periods [{a, b, names, live}] from the events; b is now while still awake.
// A `start` event is the sampler starting again: a period it left open (it
// died, or the session ended without a stop line) ends at the last event
// before, the last time it was seen.
function awakePeriods(log, now) {
    var out = [], cur = null
    var evs = (log && log.events) || []
    for (var i = 0; i < evs.length; i++) {
        var ev = evs[i]
        if (ev.start && cur) { cur.b = evs[i - 1].t; cur.live = false; cur = null }
        if (ev.awake) {
            if (!cur) { cur = { a: ev.t, b: now, names: [], live: true }; out.push(cur) }
            holderNames(ev).forEach(function(n) { if (cur.names.indexOf(n) < 0) cur.names.push(n) })
        } else if (cur) {
            cur.b = ev.t; cur.live = false; cur = null
        }
    }
    return out
}

// Per holder name the stretches it was seen holding the GPU awake.
// cardAwake === false: the card reads asleep, so a stretch the log still has
// open ended at its last event, not now, and nothing is live (a stale log).
function gpuLanes(log, now, dayStart, cardAwake) {
    var evs = log && log.events
    if (!evs || !evs.length) return { since: null, total: 0, lanes: [] }
    var stale = cardAwake === false && evs[evs.length - 1].awake
    if (stale) now = Math.min(now, evs[evs.length - 1].t)
    var since = Math.max(dayStart || 0, evs[0].t)
    var open = {}, order = [], segs = {}
    function close(n, t) {
        var a = Math.max(open[n], since), b = Math.min(t, now)
        if (b > a) segs[n].push({ a: a, b: b, live: false })
        delete open[n]
    }
    evs.forEach(function(ev, i) {
        // The sampler started again: what it left open ended unseen.
        if (ev.start && i > 0) for (var o in open) close(o, evs[i - 1].t)
        var names = ev.awake ? holderNames(ev) : []
        for (var n in open) if (names.indexOf(n) < 0) close(n, ev.t)
        names.forEach(function(n) {
            if (open[n] === undefined) {
                open[n] = ev.t
                if (!segs[n]) { segs[n] = []; order.push(n) }
            }
        })
    })
    for (var n in open) {
        var a = Math.max(open[n], since)
        if (now > a) segs[n].push({ a: a, b: now, live: true })
    }
    var total = 0
    awakePeriods(log, now).forEach(function(p) {
        var a = Math.max(p.a, since)
        if (p.b > a) total += p.b - a
    })
    var lanes = order.filter(function(n) { return segs[n].length }).map(function(n) {
        var t = 0
        segs[n].forEach(function(s) { t += s.b - s.a })
        if (stale) segs[n].forEach(function(sg) { sg.live = false })
        return { name: n, total: t, segs: segs[n] }
    })
    return { since: since, total: total, lanes: lanes }
}

// The last finished awake period: who held it and when.
function lastWoken(log, now) {
    var done = awakePeriods(log, now).filter(function(p) { return !p.live })
    if (!done.length) return null
    var p = done[done.length - 1]
    return { names: p.names.slice().sort(), from: p.a, to: p.b }
}

function gpuAsleepSub(log, now) {
    var none = "Asleep. Turn on \"Show watts\" to record who wakes it."
    if (!log || log.recording === false) return none
    var evs = log.events || []
    var last = evs.length ? evs[evs.length - 1] : null
    var parts = []
    parts.push(last && !last.awake ? "Asleep since " + clockText(last.t) + "." : "Asleep.")
    var lw = lastWoken(log, now)
    if (lw && lw.names.length)
        parts.push("Last woken by " + joinNames(lw.names) + ", " + clockText(lw.from)
                   + "\u2013" + clockText(lw.to) + ".")
    var d = new Date(now * 1000)
    d.setHours(0, 0, 0, 0)
    // The card reads asleep: a period the log still has open ended at its last
    // event, not now (a stale log must not count the time since).
    var awake = gpuLanes(log, now, d.getTime() / 1000, false).total
    if (awake >= 30) parts.push("Awake " + sleepDuration(awake) + " today.")
    return parts.join(" ")
}

function keptAwakeTitle(holders) {
    var names = keepers(holders).map(function(h) { return h.name }).sort()
    return names.length ? "Kept awake by " + joinNames(names) : ""
}

function holderReason(h) {
    h = h || {}
    if (h.egl_nvidia === true && h.has_context === false)
        return "It loaded NVIDIA\u2019s EGL library but draws on the Intel GPU."
    if (h.has_context === true) return "Rendering on the GPU."
    var note = typeof h.note === "string" ? h.note.trim() : ""
    if (!note) return "Holds the GPU open."
    note = capitalised(note)
    return /[.!?]$/.test(note) ? note : note + "."
}

function holderSub(h, log, now, gpuW, fullWh, onBattery) {
    h = h || {}
    // From when this holder was first seen in the current awake period; the
    // wake event's time when no event lists it. Others joining do not reset it.
    var t = null, seen = null
    ;((log && log.events) || []).forEach(function(ev) {
        if (!ev.awake || ev.start) { t = null; seen = null }
        if (!ev.awake) return
        if (seen === null) { t = ev.t; seen = {} }
        holderNames(ev).forEach(function(n) { if (seen[n] === undefined) seen[n] = ev.t })
    })
    if (seen !== null && h.name && seen[h.name] !== undefined) t = seen[h.name]
    if (num(h.started) !== null && (t === null || h.started > t)) t = h.started
    var s = t !== null && now >= t ? "For " + sleepDuration(now - t) + ". " : ""
    s += holderReason(h)
    if (onBattery && num(gpuW) !== null && gpuW > 0 && num(fullWh) !== null && fullWh > 0)
        s += " About " + Math.round(gpuW / fullWh * 100) + " % of the battery per hour."
    return s
}

// What a plain status (no --deep) lacks of the dGPU: who has it open, the
// Flatpak overrides, Dynamic Boost and the card's reading.
var DEEP_GPU_KEYS = ["holders", "holders_complete", "egl_overrides", "powerd", "gpu", "power_w"]

// The status with the deep-only dGPU facts of `deep` (the last --deep
// status's dgpu) when it was read without --deep; the status itself
// otherwise. The rest (state, displays, caps, sleep times) stays its own.
function withDeepGpu(st, deep) {
    st = st || {}
    var g = st.dgpu
    if (!g || g.deep === true || !deep || deep.deep !== true) return st
    var out = {}, gpu = {}
    for (var k in st) out[k] = st[k]
    for (var j in g) gpu[j] = g[j]
    DEEP_GPU_KEYS.forEach(function(key) {
        if (key in deep) gpu[key] = deep[key]
    })
    out.dgpu = gpu
    return out
}

// Holders open on the GPU that do not keep it awake.
function alsoOpen(holders) {
    var names = []
    ;(holders || []).forEach(function(h) {
        if (h && !h.awake && h.name && names.indexOf(h.name) < 0) names.push(h.name)
    })
    return names.length ? joinNames(names.sort()) + " (display only, does not keep it awake)" : ""
}

// Flatpak app ids go onto a command line: only the reverse-DNS shape passes.
function validAppId(id) {
    return typeof id === "string" && id.length <= 255
        && /^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*){2,}$/.test(id)
}

// The apps the user's Flatpak overrides keep on the Intel GPU (status --deep
// lists them): valid ids only, once each, sorted; `except` is the app the fix
// block above already shows with its own Undo.
function eglOverrides(dgpu, except) {
    var out = []
    ;((dgpu && dgpu.egl_overrides) || []).forEach(function(id) {
        if (validAppId(id) && id !== except && out.indexOf(id) < 0) out.push(id)
    })
    return out.sort()
}

function flatpakFixable(h) {
    return !!h && validAppId(h.app) && h.has_context === false
        && h.egl_nvidia === true && !!h.mesa_egl
}

function gpuFixCommand(helper, action, appId) {
    if (action !== "set" && action !== "undo") return null
    if (!validAppId(appId)) return null
    return helper + " --json gpu-fix " + action + " " + appId
}

function GPU_LOG_COMMAND(helper) { return helper + " --json gpu-log --hours 24" }
