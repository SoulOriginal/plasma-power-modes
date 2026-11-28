// SPDX-License-Identifier: GPL-2.0-or-later
// The popup as a whole, property-driven, loaded with the fixtures in
// fixtures/ ({status, watts, wattsRing, chargeHistory, gpuLog}, built from a
// real `ecomode --json status` and the mockup's states). Fixture times are
// seconds relative to the moment a test loads them (0 = now); rebase() adds
// the clock, so "fresh" and "N min ago" behave as they would live.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../contents/ui"
import "../../contents/ui/modes.js" as Modes

Item {
    id: harness
    width: 460
    height: 830

    // Keys the popup leaves alone reach its parent, as they would reach
    // Plasma (which closes the popup on Esc).
    property var passedKeys: []
    Keys.onPressed: function(event) { harness.passedKeys.push(event.key) }

    PopupView {
        id: view
        anchors.fill: parent
        expanded: true
    }

    SignalSpy { id: modeSpy; target: view; signalName: "modeRequested" }
    SignalSpy { id: retrySpy; target: view; signalName: "retryRequested" }
    SignalSpy { id: wattsSpy; target: view; signalName: "showWattsRequested" }
    SignalSpy { id: sectionSpy; target: view; signalName: "sectionToggled" }
    SignalSpy { id: followSpy; target: view; signalName: "followRequested" }
    SignalSpy { id: syncSpy; target: view; signalName: "syncRequested" }
    SignalSpy { id: middleSpy; target: view; signalName: "middleClickRequested" }
    SignalSpy { id: configureSpy; target: view; signalName: "configureRequested" }
    SignalSpy { id: levelSpy; target: view; signalName: "levelRequested" }
    SignalSpy { id: fansSpy; target: view; signalName: "fansRequested" }
    SignalSpy { id: wifiSpy; target: view; signalName: "wifiRequested" }
    SignalSpy { id: selfTestSpy; target: view; signalName: "selfTestRequested" }
    SignalSpy { id: logSpy; target: view; signalName: "chargeLogRequested" }
    SignalSpy { id: limitSpy; target: view; signalName: "chargeLimitRequested" }
    SignalSpy { id: fixSpy; target: view; signalName: "gpuFixRequested" }
    SignalSpy { id: rangeSpy; target: view; signalName: "chargeRangeRequested" }

    readonly property var fixtureNames: [
        "eco-ac", "busy", "normal-gpu-awake", "max", "max-paused", "max-unsupported",
        "on-battery", "care-off", "log-off", "no-battery", "sampler-off", "amd-freq",
        "gpu-absent", "fan-stall"]

    function fixture(name) {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("fixtures/" + name + ".json"), false)
        xhr.send()
        return rebase(JSON.parse(xhr.responseText), Date.now() / 1000)
    }

    // Relative fixture times → epoch seconds.
    function rebase(f, now) {
        const add = function(o, keys) {
            if (!o) return
            for (const k of keys) if (typeof o[k] === "number") o[k] += now
        }
        const st = f.status
        add(st, ["since"])
        add(st.max, ["since", "last_tick", "settle_until", "fans_armed_until"])
        add(st.max_last, ["ended_at", "fans_armed_until"])
        add(st.fan_stall, ["at"])
        for (const h of (st.dgpu && st.dgpu.holders) || []) add(h, ["started"])
        add(f.watts, ["at"])
        for (const r of f.wattsRing || []) add(r, ["at"])
        if (f.gpuLog) {
            add(f.gpuLog, ["now", "boot"])
            for (const e of f.gpuLog.events || []) add(e, ["t"])
        }
        if (f.chargeHistory) {
            add(f.chargeHistory, ["now"])
            for (const k of ["points", "sleeps", "health"])
                for (const row of f.chargeHistory[k] || []) row[0] += now
        }
        return f
    }

    // The fixture on the popup, everything else at its default; `props`
    // overrides single properties. One assignment each, so a section open
    // before and after stays open (its body is not rebuilt).
    function show(name, props) {
        const f = fixture(name)
        const p = {
            settingsOpen: false, busy: false, pendingMode: "", lastTarget: "",
            actionError: "", statusError: "", gpuBoostError: "", lastTest: null,
            openSections: [], showWatts: true, followProfile: false, syncProfile: false,
            canFollow: true, kdeProfile: f.status.ppd_profile || "", chargeHours: 24, pendingStop: 0,
            deepAt: -1, deepGpu: null, actionFrom: "", actionPartial: false,
            status: f.status, watts: f.watts, wattsRing: f.wattsRing,
            chargeHistory: f.chargeHistory, gpuLog: f.gpuLog, level: f.status.level || "gentle"
        }
        for (const k in props || {}) p[k] = props[k]
        for (const k in p) view[k] = p[k]
        settle()
        return f
    }
    // Layouts place their items lazily: let them, before anything is
    // measured or clicked.
    function settle() { tc.verify(tc.waitForPolish(harness.Window.window)) }
    // One rendered frame: every pending Canvas paint has run after it.
    Rectangle { id: ticker; width: 1; height: 1 }
    function frame() {
        ticker.color = Qt.rgba(Math.random(), 0, 0, 1)
        tc.waitForRendering(ticker)
    }

    // The same fixture with the card asleep: the log ends asleep, the sampler
    // reads no GPU, and nothing holds it.
    function asleep(f) {
        const st = JSON.parse(JSON.stringify(f.status))
        st.dgpu.runtime_status = "suspended"
        st.dgpu.holders = []
        st.dgpu.gpu = null
        const w = JSON.parse(JSON.stringify(f.watts))
        w.gpu = { state: "suspended" }
        const log = JSON.parse(JSON.stringify(f.gpuLog))
        log.events[log.events.length - 1] = { t: log.events[log.events.length - 1].t, awake: false }
        return { status: st, watts: w, gpuLog: log }
    }

    // The status as a plain `status` call (no --deep, run while the popup is
    // closed) gives it: none of the deep-only GPU facts, no fan reads.
    function plain(st) {
        const p = JSON.parse(JSON.stringify(st))
        if (p.dgpu) {
            p.dgpu.deep = false
            p.dgpu.holders = []
            p.dgpu.gpu = null
            p.dgpu.power_w = null
            p.dgpu.powerd = null
            delete p.dgpu.holders_complete
            delete p.dgpu.egl_overrides
        }
        if (p.fans) { p.fans.rpm = []; p.fans.pwm_enable = null; p.fans.live = false }
        return p
    }
    // Xwayland as the helper lists it while the card sleeps.
    readonly property var xwayland: ({ pid: 2210, name: "Xwayland", count: 1, awake: false, follower: false,
                                       note: "the desktop: holds the card but lets it sleep", app: null,
                                       has_context: null, egl_nvidia: null, mesa_egl: null,
                                       egl_override: null, started: null })

    function el(name, parent) { return tc.findChild(parent || view, name) }
    // Every item called `name` under `parent`, in tree order.
    function els(parent, name, out) {
        out = out || []
        for (let i = 0; i < parent.children.length; i++) {
            const c = parent.children[i]
            if (c.objectName === name) out.push(c)
            els(c, name, out)
        }
        return out
    }
    function flick() { return el("accordion").flickable }
    function maxY() { const f = flick(); return Math.max(0, f.contentHeight - f.height) }
    function yIn(item) { return item.mapToItem(view, 0, 0).y }
    // Where the rows of the scrolling area are on screen.
    function rowYs() {
        return [tile("eco"), section("battery").headerItem, section("eco").headerItem, el("wifiRow")]
            .map(function(i) { return yIn(i) })
    }
    function findSwitch(row) { return tc.findChild(row, "switch") }
    // Opening a section on a popup already shown reveals it; finish that,
    // then put the scroll position where the test wants it.
    function scrollTo(y) {
        tc.wait(0)
        const anim = el("revealAnim", el("accordion"))
        if (anim.running) anim.complete()
        flick().contentY = y
        tc.verify(!anim.running)
    }
    // Scroll so that `item` sits in the middle of the viewport, clear of a
    // sticky header, before it is clicked.
    function reveal(item) {
        scrollTo(0)
        const acc = el("accordion")
        const want = item.mapToItem(acc, 0, 0).y + item.height / 2 - acc.height / 2
        scrollTo(Math.max(0, Math.min(maxY(), want)))
        tc.verify(insideViewport(item), "revealed")
    }
    function insideViewport(item) {
        const acc = el("accordion"), p = item.mapToItem(acc, 0, 0)
        return item.visible && p.y >= 0 && p.y + item.height <= acc.height
            && p.x >= 0 && p.x + item.width <= acc.width
    }
    function column(which) { return el(which + "Column") }
    function tile(mode) { return el("tile-" + mode) }
    function section(id) { return el("section-" + id) }

    // Every Text showing something under `item` (loaded items included).
    // Buttons are not entered: their labels are constants (Segments, "Try
    // again"), and the style draws them; the mode tiles' own labels are
    // checked in test_tiles_specs_and_selection.
    function isButton(item) { return item.autoRepeat !== undefined && item.checkable !== undefined }
    function texts(item, out) {
        if (item.textFormat !== undefined && typeof item.text === "string" && item.text !== "")
            out.push(item)
        if (isButton(item)) return out
        for (let i = 0; i < item.children.length; i++) texts(item.children[i], out)
        return out
    }
    function shownText(item) {
        return texts(item, []).filter(function(t) { return t.visible }).map(function(t) { return t.text })
    }

    TestCase {
        id: tc
        name: "Popup"
        when: windowShown

        function init() {
            failOnWarning(/.?/)
            harness.passedKeys = []
        }
        function cleanup() {
            view.expanded = true
            for (const s of [modeSpy, retrySpy, wattsSpy, sectionSpy, followSpy, syncSpy,
                             middleSpy, configureSpy, levelSpy, fansSpy, wifiSpy, selfTestSpy, logSpy, limitSpy, fixSpy,
                             rangeSpy])
                s.clear()
        }

        // The same margin on both sides, scrolled or pinned: the scroll bar
        // floats over the right margin instead of keeping a strip free.
        function test_margins_match_on_both_sides() {
            harness.show("eco-ac", { openSections: ["battery"] })
            verify(harness.maxY() > 0, "the content scrolls, the bar is there")
            const right = function(name) {
                const it = harness.el(name)
                return view.width - (it.mapToItem(view, 0, 0).x + it.width)
            }
            const left = harness.el("hero").mapToItem(view, 0, 0).x
            compare(right("hero"), left, "hero")
            compare(right("modeOptions"), left, "mode options, in the scrolled part")
            // Sections run edge to edge and pad their content by the same.
            const sec = harness.el("section-battery")
            compare(right("section-battery"), 0, "a section reaches the right edge")
            compare(sec.mapToItem(view, 0, 0).x, 0)
            compare(sec.padX, left, "and pads like the rest")
        }

        // ── The fixtures from the brief ──────────────────────────────────────
        function test_eco_ac_hero() {
            harness.show("eco-ac")
            const cpu = harness.column("cpu"), gpu = harness.column("gpu")
            compare(harness.el("value", cpu).text, "25")
            compare(harness.el("cause", cpu).text, "At the 25 W limit")
            compare(harness.el("end", cpu).text, "PL2 35 W")
            verify(harness.el("word", gpu).visible)
            compare(harness.el("word", gpu).text, "Asleep")
            verify(!harness.el("value", gpu).visible)
            compare(harness.el("cause", gpu).text, "Nothing holds it")
            verify(harness.el("meter", gpu).dotted, "an asleep GPU has a dotted meter")
            // The meter: zones to PL1 and PL1..PL2, the PL1 tick, the peak.
            const m = harness.el("meter", cpu)
            compare(m.to, 35)
            compare(m.value, 25)
            compare(m.ticks, [25])
            compare(m.zones.length, 2)
            compare(m.zones[0].to, 25)
            compare(m.peak, 25)
            compare(m.peakText, "Peak in the last 10 min: 25 W")
            // The chart: PL1 threshold, CPU and GPU lines, the legend.
            const chart = harness.el("heroChart")
            verify(chart.visible)
            compare(chart.threshold.label, "PL1 25 W")
            compare(chart.series.length, 2)
            compare(chart.height, 84)
            compare(harness.el("legendGpu").text, "GPU asleep, no reading")
            compare(harness.el("batteryLine").text, "", "on AC the battery line says nothing")
        }
        function test_max_paused_chip_and_tile() {
            harness.show("max-paused")
            const chip = harness.el("pausedChip")
            verify(chip.visible)
            compare(harness.el("pausedTip").text, "paused: on battery, resumes on AC")
            compare(harness.el("spec", harness.tile("max")).text, "Paused")
            compare(harness.el("cause", harness.column("cpu")).text, "Paused on battery")
            // Max options carry the pause reason as their description.
            compare(harness.el("fansText").text, "paused: on battery, resumes on AC")
            harness.show("max")
            verify(!harness.el("pausedChip").visible)
        }
        function test_max_unsupported() {
            harness.show("max-unsupported")
            verify(!harness.tile("max").enabled)
            verify(harness.tile("eco").enabled)
            const why = harness.el("maxUnsupported")
            verify(why.visible)
            compare(why.text, "Max unavailable: hp-wmi offers no performance profile")
            harness.show("eco-ac")
            verify(!harness.el("maxUnsupported").visible)
        }
        function test_sampler_off_hint() {
            harness.show("sampler-off", { showWatts: false })
            compare(harness.el("value", harness.column("cpu")).text, "—")
            verify(!harness.el("heroChart").visible, "no chart without the sampler")
            const hint = harness.el("wattsHint")
            verify(hint.visible)
            compare(hint.text, "Turn on \"Show watts\" to see CPU and GPU power")
            mouseClick(harness.el("wattsButton"))
            compare(wattsSpy.count, 1)
            compare(wattsSpy.signalArguments[0][0], true)
            compare(harness.el("cause", harness.column("cpu")).text, "", "the hint says it")
            // Watts on but no record yet: "—" too, never an old number, and why.
            harness.show("sampler-off", { showWatts: true })
            compare(harness.el("value", harness.column("cpu")).text, "—")
            compare(harness.el("cause", harness.column("cpu")).text, "No fresh reading")
            verify(!harness.el("wattsHint").visible)
        }
        function test_stale_record_is_not_shown() {
            const f = harness.show("eco-ac")
            const old = JSON.parse(JSON.stringify(f.watts))
            old.at -= 60
            view.watts = old
            compare(harness.el("value", harness.column("cpu")).text, "—")
        }
        // The sampler stopped 40 minutes ago: its ring is no "last 10 min".
        function test_an_old_ring_is_not_the_last_10_minutes() {
            const f = harness.fixture("eco-ac")
            for (const r of f.wattsRing) r.at -= 2400
            f.watts.at -= 2400
            harness.show("eco-ac", { openSections: ["limits"], watts: f.watts, wattsRing: f.wattsRing })
            const sec = harness.section("limits")
            compare(sec.sub, "No fresh reading")
            compare(harness.el("meter", sec).range, null)
            const cpu = harness.column("cpu")
            compare(harness.el("cause", cpu).text, "No fresh reading")
            compare(harness.el("meter", cpu).peak, null)
            compare(harness.el("meter", cpu).peakText, "")
            compare(harness.els(sec, "limitShare").length, 0)
            compare(harness.el("sharesNote", sec).text, "No fresh reading")
            compare(harness.el("limitsEmpty", sec).text, "No fresh reading")
            compare(harness.el("heroChart").series[0].points.length, 0)
            compare(harness.el("legendGpu").text, "No fresh reading")
            // Fresh again: the window is back.
            harness.show("eco-ac", { openSections: ["limits"] })
            verify(harness.els(sec, "limitShare").length > 0)
        }
        function test_amd_meter_without_limits() {
            harness.show("amd-freq")
            const m = harness.el("meter", harness.column("cpu"))
            compare(m.ticks.length, 0)
            compare(harness.el("tick", m), null, "no tick drawn")
            verify(m.zones.every(function(z) { return z.from === 0 && z.to === m.to }),
                   "only the track, no PL1/PL2 zones")
            compare(harness.el("spec", harness.tile("eco")).text, "Clock ceiling 40 %")
            compare(harness.el("level", harness.el("header")).text, "Deep")
            verify(harness.el("heroChart").threshold === null, "no PL1 line")
        }
        function test_fan_stall_alert() {
            harness.show("fan-stall")
            const bar = harness.el("alertBar")
            verify(bar.visible)
            const want = Modes.alertFor({ st: view.status, mode: "eco" }).text
            verify(want.indexOf("Fans had stopped at 78 °C") === 0)
            compare(bar.text, want)
            compare(harness.el("alertHead", bar).text + " " + harness.el("alertRest", bar).text, want)
            verify(!harness.el("retryButton", bar).visible, "a stall has nothing to retry")
            compare(bar.kind, "stall")
            harness.show("eco-ac")
            verify(!harness.el("alertBar").visible)
        }
        function test_busy_switching() {
            harness.show("busy", { busy: true, pendingMode: "max" })
            const max = harness.tile("max")
            compare(harness.el("spec", max).text, "Switching…")
            verify(harness.el("spinner", max).visible)
            verify(harness.el("spinner", max).running)
            verify(!harness.tile("eco").enabled)
            verify(!harness.tile("normal").enabled)
            verify(!harness.el("spinner", harness.tile("eco")).visible)
            view.expanded = false
            verify(!harness.el("spinner", max).running, "no animation in the hidden popup")
            view.expanded = true
            harness.show("busy")
            compare(harness.el("spec", harness.tile("max")).text, "Full power")
            verify(!harness.el("spinner", harness.tile("max")).running, "no spinner animation when idle")
        }
        function test_gpu_absent() {
            harness.show("gpu-absent")
            const gpu = harness.column("gpu")
            compare(harness.el("word", gpu).text, "No GPU")
            verify(harness.el("word", gpu).visible)
            for (const id of ["gpu", "gpuHolder"]) {
                const s = harness.section(id)
                verify(s === null || !s.visible, "no " + id + " section")
            }
        }
        function test_no_battery_section() {
            harness.show("eco-ac")
            verify(harness.section("battery").visible)
            harness.show("no-battery")
            const s = harness.section("battery")
            verify(s === null || !s.visible)
        }

        // ── Keyboard ─────────────────────────────────────────────────────────
        function test_keys_pick_a_mode() {
            harness.show("eco-ac")
            view.forceActiveFocus()
            keyClick(Qt.Key_3)
            compare(modeSpy.count, 1)
            compare(modeSpy.signalArguments[0][0], "max")
            keyClick(Qt.Key_2)
            compare(modeSpy.signalArguments[1][0], "normal")
            keyClick(Qt.Key_1)
            compare(modeSpy.signalArguments[2][0], "eco")
            compare(modeSpy.count, 3)
        }
        function test_keys_respect_busy_disabled_and_settings() {
            harness.show("busy", { busy: true, pendingMode: "max" })
            view.forceActiveFocus()
            keyClick(Qt.Key_2)
            compare(modeSpy.count, 0, "not while an action runs")
            harness.show("max-unsupported")
            view.forceActiveFocus()
            keyClick(Qt.Key_3)
            compare(modeSpy.count, 0, "not a disabled tile")
            harness.show("eco-ac", { settingsOpen: true })
            view.forceActiveFocus()
            keyClick(Qt.Key_3)
            compare(modeSpy.count, 0, "not on the settings page")
        }
        function test_escape_leaves_settings_then_passes() {
            harness.show("eco-ac")
            view.forceActiveFocus()
            mouseClick(harness.el("settingsButton"))
            verify(view.settingsOpen)
            compare(harness.el("stack").currentIndex, 1)
            keyClick(Qt.Key_Escape)
            verify(!view.settingsOpen, "Esc goes back to the main page")
            compare(harness.el("stack").currentIndex, 0)
            compare(harness.passedKeys.indexOf(Qt.Key_Escape), -1, "and is used up")
            // The keyboard lands on the settings button, with its ring.
            const gear = harness.el("settingsButton")
            verify(gear.activeFocus, "focus on the settings button")
            verify(gear.visualFocus, "with the focus ring")
            keyClick("2")
            compare(modeSpy.count, 1, "1 / 2 / 3 still pick a mode")
            keyClick(Qt.Key_Escape)
            verify(harness.passedKeys.indexOf(Qt.Key_Escape) >= 0, "on page 0 Esc is left to Plasma")
            // Back with the mouse: the focus is there too, no ring.
            mouseClick(gear)
            verify(view.settingsOpen)
            mouseClick(harness.el("backButton"))
            verify(!view.settingsOpen)
            verify(gear.activeFocus && !gear.visualFocus, "mouse: focus, no ring")
            // Back with the keyboard (Space on the Back button): the ring.
            mouseClick(gear)
            verify(harness.el("backButton").activeFocus)
            keyClick(Qt.Key_Space)
            verify(!view.settingsOpen)
            verify(gear.activeFocus && gear.visualFocus, "keyboard: the ring")
        }
        function test_settings_resets_on_close() {
            harness.show("eco-ac", { settingsOpen: true })
            view.expanded = false
            verify(!view.settingsOpen)
            view.expanded = true
        }

        // ── Header, tiles, alert ─────────────────────────────────────────────
        function test_header_per_mode() {
            harness.show("eco-ac")
            const head = harness.el("header")
            compare(harness.el("modeName", head).text, "Eco")
            compare(harness.el("level", head).text, "Deep")
            compare(harness.el("glyph", head).mode, "eco")
            compare(harness.el("glyph", head).color, view.pal.eco)
            harness.show("max")
            compare(harness.el("modeName", head).text, "Max")
            verify(!harness.el("level", head).visible)
            // An error does not recolour the glyph: it lives in the alert bar.
            harness.show("eco-ac", { actionError: "authentication cancelled", lastTarget: "max" })
            compare(harness.el("glyph", head).color, view.pal.eco)
            compare(harness.el("settingsButton").Accessible.name, "Settings")
        }
        function test_tiles_specs_and_selection() {
            harness.show("eco-ac")
            compare(harness.el("spec", harness.tile("eco")).text, "25 W limit")
            compare(harness.el("spec", harness.tile("normal")).text, "55 W, factory")
            compare(harness.el("spec", harness.tile("max")).text, "Full power")
            verify(harness.tile("eco").selected)
            verify(!harness.tile("max").selected)
            const w = harness.tile("eco").width
            verify(w > 0)
            fuzzyCompare(harness.tile("normal").width, w, 1)     // whole pixels
            fuzzyCompare(harness.tile("max").width, w, 1)
            mouseClick(harness.tile("max"))
            compare(modeSpy.count, 1)
            compare(modeSpy.signalArguments[0][0], "max")
            for (const m of ["eco", "normal", "max"]) {
                compare(harness.el("spec", harness.tile(m)).textFormat, Text.PlainText)
                compare(harness.el("name", harness.tile(m)).textFormat, Text.PlainText)
            }
            compare(harness.tile("eco").Accessible.role, Accessible.RadioButton)
            harness.show("max")
            compare(harness.el("spec", harness.tile("max")).text, "130 W held")
            verify(harness.tile("max").selected)
        }
        function test_alert_action_error_and_retry() {
            harness.show("eco-ac", { actionError: "authentication cancelled", lastTarget: "max" })
            const bar = harness.el("alertBar")
            verify(bar.visible)
            compare(bar.text, "Max didn't start: authentication cancelled. Nothing changed. Eco is still on.")
            compare(harness.el("alertHead", bar).text, "Max didn't start: authentication cancelled.")
            compare(bar.kind, "error")
            const retry = harness.el("retryButton", bar)
            verify(retry.visible)
            compare(retry.text, "Try again")
            mouseClick(retry)
            compare(retrySpy.count, 1)
            // Without a mode to retry (a Wi-Fi or charge action failed).
            harness.show("eco-ac", { actionError: "authentication cancelled" })
            verify(!harness.el("retryButton").visible)
            // A status error, one at a time with the action error.
            harness.show("eco-ac", { statusError: "bad JSON from helper" })
            compare(harness.el("alertBar").text, "Status could not be read: bad JSON from helper")
        }
        // "Nothing changed" only for a switch that changed nothing.
        function test_alert_says_nothing_changed_only_when_true() {
            harness.show("normal-gpu-awake", { actionError: "busy", lastTarget: "eco",
                                               actionFrom: "max", actionPartial: true })
            compare(harness.el("alertBar").text, "Eco didn't turn on: busy.")
            harness.show("normal-gpu-awake", { actionError: "busy", lastTarget: "eco",
                                               actionFrom: "normal", actionPartial: false })
            compare(harness.el("alertBar").text, "Eco didn't turn on: busy. Nothing changed. Normal is still on.")
            harness.show("eco-ac", { actionError: "could not start the charge service", lastTarget: "",
                                     actionFrom: "", actionPartial: false })
            compare(harness.el("alertBar").text, "The change didn't apply: could not start the charge service.")
        }
        // A traceback is one line; a long message stays within 2 + 3 lines,
        // all of it in the tooltip, as plain text.
        function test_alert_keeps_its_height() {
            const tb = "Traceback (most recent call last):\n" +
                Array(30).join("  File \"/usr/local/bin/ecomode\", line 1, in <module>\n") +
                "OSError: [Errno 5] Input/output error\n"
            harness.show("eco-ac", { statusError: tb })
            const bar = harness.el("alertBar")
            compare(bar.text, "Status could not be read: OSError: [Errno 5] Input/output error")
            const one = bar.height
            const long = Array(40).join("<b>word</b> and more words ")
            harness.show("eco-ac", { statusError: "Line one. " + long + "\nsecond line\nthird\nfourth" })
            const head = harness.el("alertHead", bar), rest = harness.el("alertRest", bar)
            compare(head.text, "Status could not be read: Line one.")
            verify(rest.lineCount <= 3, rest.lineCount)
            verify(rest.truncated)
            verify(bar.height < one + 4 * rest.font.pixelSize * 1.6, bar.height)
            const tip = harness.el("alertTip", bar)
            compare(tip.text, bar.text)
            compare(tip.textFormat, Text.PlainText)
            compare(head.textFormat, Text.PlainText)
            compare(rest.textFormat, Text.PlainText)
        }
        // Released and unreadable are history, no alert; the watch being off
        // until reboot is in the Heat caption, two lines high.
        function test_fan_watch_history_is_no_alert() {
            for (const state of ["released", "unreadable"]) {
                const f = harness.fixture("fan-stall")
                f.status.fan_stall.state = state
                harness.show("fan-stall", { status: f.status })
                verify(!harness.el("alertBar").visible, state)
                const heat = harness.section("heat")
                compare(heat.sub.indexOf("Fan watch off until reboot.") >= 0, state === "unreadable", heat.sub)
                compare(heat.subLines, state === "unreadable" ? 2 : 1)
            }
            harness.show("fan-stall")
            verify(harness.el("alertBar").visible)
        }
        // A stall going on stays in sight when an action or the status fails.
        function test_fan_stall_wins_over_errors() {
            harness.show("fan-stall", { actionError: "Busy", lastTarget: "max" })
            const bar = harness.el("alertBar")
            compare(bar.kind, "stall")
            verify(bar.text.indexOf("Fans had stopped at 78 °C") === 0, bar.text)
            harness.show("fan-stall", { statusError: "status exited 1" })
            compare(bar.kind, "stall")
            harness.show("eco-ac", { actionError: "Busy", lastTarget: "max" })
            compare(bar.kind, "error")
        }

        // ── The alert floats over the bottom of the scrolling area ──────────
        // (a) Unscrolled: showing or hiding it moves nothing, and it is in view.
        function test_alert_floats_unscrolled() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const f = harness.flick()
            harness.scrollTo(0)
            verify(harness.maxY() > 0, "the content scrolls")
            const before = harness.rowYs()
            view.lastTarget = "max"
            view.actionError = "authentication cancelled"
            harness.settle()
            const bar = harness.el("alertBar")
            verify(harness.insideViewport(bar), "the alert is in view")
            compare(f.contentY, 0)
            compare(harness.rowYs(), before, "Δ 0")
            view.actionError = ""
            harness.settle()
            verify(!bar.visible)
            compare(f.contentY, 0)
            compare(harness.rowYs(), before, "Δ 0 when it goes")
        }
        // (b) Scrolled to the bottom: the same; (c) the last row can still be
        // scrolled above it; (d) when it goes, a position past the new end
        // is clamped at once, without animation.
        function test_alert_floats_scrolled_to_the_bottom() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const f = harness.flick()
            harness.scrollTo(harness.maxY())
            verify(f.contentY > 0, "something to scroll")
            const y = f.contentY
            const before = harness.rowYs()
            view.lastTarget = "max"
            view.actionError = "authentication cancelled"
            harness.settle()
            const bar = harness.el("alertBar")
            verify(harness.insideViewport(bar))
            compare(f.contentY, y)
            compare(harness.rowYs(), before, "Δ 0")
            // (c)
            f.contentY = harness.maxY()
            const wifi = harness.el("wifiRow")
            verify(harness.yIn(wifi) + wifi.height <= harness.yIn(bar),
                   "the last row ends above the alert")
            // (d)
            view.actionError = ""
            harness.settle()
            compare(f.contentY, harness.maxY(), "clamped to the new end")
            verify(!harness.el("revealAnim", harness.el("accordion")).running)
            verify(!f.moving && !f.flicking, "at once")
        }
        // A click on the alert never reaches the row under it.
        function test_alert_takes_its_own_clicks() {
            harness.show("eco-ac", { openSections: ["battery"],
                                    actionError: "authentication cancelled", lastTarget: "max" })
            const bar = harness.el("alertBar")
            // Put the Eco changes header (a click anywhere on it toggles)
            // right under the alert's text.
            const head = harness.section("eco").headerItem
            harness.scrollTo(0)
            harness.scrollTo(Math.max(0, harness.yIn(head) + head.height / 2
                                         - (harness.yIn(bar) + bar.height / 2)))
            const text = harness.el("alertRest", bar)
            const p = text.mapToItem(view, 4, text.height / 2)
            const h = head.mapToItem(view, 0, 0)
            verify(p.y > h.y && p.y < h.y + head.height && p.x > h.x && p.x < h.x + head.width,
                   "the header is under the alert's text")
            mouseClick(view, p.x, p.y)
            compare(sectionSpy.count, 0)
            compare(retrySpy.count, 0)
        }

        // ── Busy without a mode switch: a spinner in the header ──────────────
        function test_header_spinner_for_other_actions() {
            harness.show("eco-ac")
            const spin = harness.el("headerSpinner", harness.el("header"))
            verify(!spin.visible && !spin.running)
            const x = harness.el("settingsButton").mapToItem(view, 0, 0).x
            harness.show("eco-ac", { busy: true })          // Wi-Fi, charge, log, self-test…
            verify(spin.visible)
            verify(spin.running)
            for (const m of ["eco", "normal", "max"])
                verify(!harness.el("spinner", harness.tile(m)).visible, m)
            compare(harness.el("settingsButton").mapToItem(view, 0, 0).x, x, "a fixed slot: nothing moves")
            view.expanded = false
            verify(!spin.running, "not while collapsed")
            view.expanded = true
            harness.show("eco-ac", { busy: true, pendingMode: "max" })
            verify(!spin.visible, "a mode switch has the tile's spinner")
            verify(harness.el("spinner", harness.tile("max")).visible)
        }

        // ── Mode options ─────────────────────────────────────────────────────
        function test_eco_options() {
            harness.show("eco-ac")
            harness.scrollTo(0)             // an earlier test may leave it scrolled
            const opts = harness.el("modeOptions")
            const seg = harness.el("levelSegments", opts)
            verify(seg.visible)
            compare(seg.current, "deep")
            compare(harness.el("levelText", opts).text, Modes.levelText("deep", 40, "rapl"))
            mouseClick(harness.el("segment-deepest", seg))
            compare(levelSpy.count, 1)
            compare(levelSpy.signalArguments[0][0], "deepest")
            verify(!harness.el("fansSegments", opts).visible)
        }
        function test_max_options() {
            harness.show("max")
            const opts = harness.el("modeOptions")
            const fans = harness.el("fansSegments", opts)
            verify(fans.visible)
            // The fan choice says what it is about (a fan option called Max
            // in the Max mode).
            const cap = harness.el("fansCaption", opts)
            verify(cap.visible)
            compare(cap.text, "Fans")
            compare(cap.textFormat, Text.PlainText)
            verify(harness.yIn(cap) + cap.height <= harness.yIn(fans), "above the segments")
            compare(fans.current, "boost")
            compare(harness.el("fansText", opts).text, Modes.boostHint("boost", false))
            const boost = harness.el("boostToggle", opts)
            verify(boost.visible)
            verify(boost.on)
            verify(boost.hint.indexOf("nvidia-powerd runs: the GPU may draw past its base limit") === 0)
            verify(boost.hint.indexOf("keep-alive 12 s ago") > 0, "the keep-alive status: " + boost.hint)
            verify(!boost.hintError)
            compare(harness.el("maxEnds", opts).text,
                    "Ends on logout, reboot, or if you switch the power profile.")
            verify(!harness.el("keepAliveError", opts).visible)
            // A reveal left running by an earlier test can still move the list
            // between press and release: stop it and start from the top.
            harness.scrollTo(0)
            harness.settle()
            const sent = fansSpy.count
            mouseClick(harness.el("segment-early", fans))
            tryVerify(function() { return fansSpy.count > sent }, 2000, "the click reached the segment")
            compare(fansSpy.signalArguments[sent][0], "early")
            // Why Max runs without Dynamic Boost: in the hint, in the error colour.
            view.gpuBoostError = "nvidia-powerd failed to start"
            compare(boost.hint, "nvidia-powerd failed to start")
            verify(boost.hintError)
            // A failed keep-alive: its own line in the error colour.
            const st = JSON.parse(JSON.stringify(view.status))
            st.max.last_tick_ok = false
            st.max.last_error = "profile write failed"
            view.status = st
            const err = harness.el("keepAliveError", opts)
            verify(err.visible)
            compare(err.text, "keep-alive 12 s ago: profile write failed")
            compare(err.color, Kirigami.Theme.negativeTextColor)
        }
        function test_normal_options_ended_line() {
            harness.show("normal-gpu-awake")
            const line = harness.el("endedLine")
            verify(line.visible)
            compare(line.text, "Max ended 25 min ago: you moved the KDE slider")
            harness.show("gpu-absent")
            verify(!harness.el("endedLine").visible, "nothing when Max never ended")
        }

        // ── Hero with the GPU awake, on battery ──────────────────────────────
        function test_hero_gpu_awake() {
            harness.show("normal-gpu-awake")
            const gpu = harness.column("gpu")
            compare(harness.el("value", gpu).text, "7")
            compare(harness.el("cause", gpu).text, "For firefox")
            compare(harness.el("end", gpu).text, "of 131 W")
            const m = harness.el("meter", gpu)
            verify(!m.dotted)
            compare(m.to, 131)
            compare(m.zones[0].to, 80)
            compare(harness.el("legendGpu").text, "GPU")
            compare(harness.el("cause", harness.column("cpu")).text, "Running free")
        }
        function test_hero_on_battery() {
            harness.show("on-battery")
            const line = harness.el("batteryLine")
            verify(line.visible)
            compare(line.text, "Whole laptop 19 W from the battery, 2 h 52 min left")
        }
        // Nothing moves when the GPU wakes, sleeps or is missing, or when a
        // number turns into "—": the hero keeps its height on AC.
        function test_hero_keeps_its_height() {
            harness.show("eco-ac")
            const parts = [harness.el("hero"), harness.column("cpu"), harness.column("gpu")]
            const h = parts.map(function(p) { return p.height })
            verify(h[0] > 0 && h[1] > 0 && h[2] > 0)
            for (const name of ["normal-gpu-awake", "gpu-absent", "max", "amd-freq", "fan-stall", "sampler-off"]) {
                harness.show(name)
                for (let i = 0; i < parts.length; i++)
                    compare(parts[i].height, h[i], name + ": " + parts[i].objectName)
            }
            // On battery the line stays whether or not the reading is fresh.
            const f = harness.show("on-battery")
            const line = harness.el("batteryLine")
            const hb = parts[0].height
            compare(line.text, "Whole laptop 19 W from the battery, 2 h 52 min left")
            const stale = JSON.parse(JSON.stringify(f.watts))
            stale.at -= 60
            view.watts = stale
            harness.settle()
            compare(parts[0].height, hb, "stale: the hero keeps its height")
            verify(line.visible)
            compare(line.text, "Whole laptop: no reading yet")
            compare(line.color, Kirigami.Theme.disabledTextColor)
            compare(harness.el("cause", harness.column("cpu")).text, "No fresh reading")
            compare(harness.el("value", harness.column("cpu")).text, "—")
            const fresh = JSON.parse(JSON.stringify(f.watts))
            fresh.at = Date.now() / 1000
            view.watts = fresh
            harness.settle()
            compare(parts[0].height, hb, "fresh again")
            compare(line.text, "Whole laptop 19 W from the battery, 2 h 52 min left")
            compare(harness.el("cause", harness.column("cpu")).text, "Running free")
            // Plugged in and out: the line's row stays (empty on AC), so
            // nothing under the hero moves.
            const acc = harness.yIn(harness.el("accordion"))
            const ac = JSON.parse(JSON.stringify(view.status))
            ac.on_ac = true
            view.status = ac
            harness.settle()
            compare(parts[0].height, hb, "on AC: the same height")
            compare(harness.yIn(harness.el("accordion")), acc, "the accordion stays")
            compare(line.text, "")
            ac.on_ac = false
            view.status = JSON.parse(JSON.stringify(ac))
            harness.settle()
            compare(parts[0].height, hb)
            // Without "Show watts" the row is not kept: the hint replaces all of it.
            view.showWatts = false
            harness.settle()
            verify(!line.visible)
        }
        function test_chart_live_only_while_shown() {
            harness.show("eco-ac")
            const chart = harness.el("heroChart")
            verify(chart.live)
            view.settingsOpen = true
            verify(!chart.live, "not behind the settings page")
            view.settingsOpen = false
            view.expanded = false
            verify(!chart.live, "not while collapsed")
            view.expanded = true
            verify(chart.live)
        }

        // ── Sections ─────────────────────────────────────────────────────────
        function test_sections_follow_the_open_set() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const bat = harness.section("battery")
            verify(bat.open)
            compare(bat.value, "80 %")
            mouseClick(bat.headerItem)
            compare(sectionSpy.count, 1)
            compare(sectionSpy.signalArguments[0][0], "battery")
            verify(bat.open, "the owner closes it, through openSections")
            view.openSections = []
            verify(!bat.open)
        }
        // ── Battery ──────────────────────────────────────────────────────────
        function test_battery_header_and_body() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const s = harness.section("battery")
            compare(s.value, "80 %")
            compare(s.sub, "Held at 80 %, running from the adapter. Health 80 % of design.")
            compare(s.subLines, 2, "the header keeps its height")
            const meter = harness.el("meter", s)
            verify(Qt.colorEqual(meter.fillColor, Kirigami.Theme.highlightColor), "held: the accent")
            compare(meter.ticks, [80])
            const band = meter.zones.filter(function(z) { return z.from === 75 && z.to === 80 })
            compare(band.length, 1, "the care band on the meter")
            compare(Math.round(band[0].color.a * 100), 30)
            // Care on top.
            const care = harness.el("careToggle", s)
            verify(care.visible && care.on)
            compare(harness.el("stopSegments", s).current, "80")
            compare(harness.el("careLine", s).text,
                    "Stops charging at 80 %, resumes at 75 %, also while asleep on AC.")
            // Range, summary, the day's chart, drain, health, footer.
            compare(harness.el("rangeTitle", s).text, "Last 24 hours")
            compare(harness.el("rangeSegments", s).current, "24")
            const facts = harness.els(s, "summaryFact")
            compare(facts.length, 4)
            compare(facts.map(function(f) { return f.label }), ["On battery", "Charged", "Asleep", "Held at 80 %"])
            const chart = harness.el("batteryChart24", s)
            verify(chart.visible && chart.live)
            harness.frame()
            verify(chart.paintCount > 0)
            verify(!harness.el("batteryWeek", s), "one chart at a time")
            compare(harness.el("bandLabel", chart).text, "75–80")
            compare(harness.el("stopLabel", chart).text, "stop")
            compare(harness.el("unitLabel", chart).text, "%")
            compare(harness.el("lowLabel", chart).text, "53 %")
            verify(harness.els(chart, "stripBlock").length >= 3, "the state strip")
            const legend = shownText(harness.el("legend", chart))
            compare(legend, ["Charging", "On battery", "Held on AC", "Asleep"])
            const tip = chart.tipAt(view.chargeHistory.now - 46800)
            verify(/^\d\d:\d\d\n\d+ % · on battery, Eco/.test(tip), tip)
            const drain = harness.els(s, "drainRow")
            compare(drain.map(function(r) { return r.name }), ["Eco", "Normal", "Max", "Asleep"])
            // Square at the start, round at the tip, without Qt 6.7's
            // per-corner radii: the rounded bar is clipped on its left.
            const bar = harness.el("drainBar", drain[0]), barFill = harness.el("drainBarFill", drain[0])
            verify(bar.clip)
            compare(barFill.radius, 4)
            compare(barFill.x, -4)
            compare(barFill.width, bar.width + 4)
            compare(bar.height, 10)
            // The summary values one point over the body text (the mockup's 14 px over 13).
            for (const v of harness.els(s, "factValue"))
                compare(v.font.pointSize, Kirigami.Theme.defaultFont.pointSize + 1)
            compare(harness.el("drainText", drain[2]).text, "not enough time on battery yet")
            verify(/^−\d+\.\d %\/h$/.test(harness.el("drainText", drain[0]).text))
            compare(harness.el("drainTitle", s).text, "On battery, per hour, last 24 hours")
            compare(harness.el("capacityFact", s).text, "80 % of design (66.5 / 83 Wh)")
            compare(harness.el("cyclesFact", s).text, "not reported by this battery")
            compare(harness.el("trendFact", s).text, Modes.healthTrend(view.chargeHistory.health))
            compare(harness.el("lastSleepFact", s).text, Modes.lastSleepText(view.chargeHistory.sleeps))
            compare(harness.el("journalFooter", s).text,
                    "Every decision, with its reason: journalctl -t ecomode-charge")
            verify(!harness.el("batteryEmpty", s).visible)
        }
        // One row like the mockup: the switch, "Battery care", the stop
        // levels at the right edge; the care line under it.
        function test_battery_care_row_order() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const s = harness.section("battery")
            const body = harness.el("batteryBody", s)
            const row = harness.el("careToggle", s)
            const at = function(item) { return item.mapToItem(body, 0, 0) }
            const sw = harness.el("switch", row), label = harness.el("careLabel", row)
            verify(harness.el("switchKnob", sw), "the pill switch here too")
            const segs = harness.el("stopSegments", s)
            compare(label.text, "Battery care")
            verify(at(sw).x < at(label).x && at(label).x < at(segs).x, "switch, label, levels")
            compare(at(sw).x, 0)
            compare(Math.round(at(segs).x + segs.width), Math.round(body.width), "levels at the right edge")
            verify(Math.abs(segs.width - 176) <= 4, "about 176 px: " + segs.width)
            const line = harness.el("careLine", s)
            verify(at(line).y >= at(row).y + row.height, "the care line under the row")
            compare(at(line).x, 0)
            compare(line.width, body.width)
        }
        function test_battery_log_off_empty_state() {
            harness.show("log-off", { openSections: ["battery"] })
            const s = harness.section("battery")
            const empty = harness.el("batteryEmpty", s)
            verify(empty.visible)
            const words = shownText(empty)
            verify(words.indexOf("No history yet") >= 0, words)
            verify(words.indexOf("The Battery care log records every change of charge and power source. "
                                 + "Turn it on to see the last day and week here.") >= 0, words)
            verify(!harness.el("batteryChart24", s), "no chart")
            verify(!harness.el("rangeTitle", s).visible)
            verify(!harness.el("journalFooter", s).visible)
            const button = harness.el("logButton", s)
            verify(button.visible)
            harness.reveal(button)
            mouseClick(button)
            compare(logSpy.count, 1)
            compare(logSpy.signalArguments[0][0], true)
        }
        // The log is on, nothing in the window yet: the same slot, today's
        // text, no button.
        function test_battery_empty_history_while_logging() {
            const f = harness.fixture("eco-ac")
            f.chargeHistory.points = []
            harness.show("eco-ac", { openSections: ["battery"], chargeHistory: f.chargeHistory })
            const s = harness.section("battery")
            const empty = harness.el("batteryEmpty", s)
            verify(empty.visible)
            const words = shownText(empty)
            verify(words.indexOf("No history yet") >= 0, words)
            verify(words.indexOf("It fills in as the battery changes.") >= 0, words)
            verify(!harness.el("logButton", s).visible)
            verify(harness.el("rangeSegments", s).visible, "the week may still hold something")
            verify(!harness.el("batteryChart24", s))
            view.chargeHistory = null
            verify(empty.visible, "not read yet: the same")
        }
        function test_battery_week_rows() {
            const f = harness.fixture("eco-ac")
            f.chargeHistory.hours = 168
            harness.show("eco-ac", { openSections: ["battery"], chargeHours: 168, chargeHistory: f.chargeHistory })
            const s = harness.section("battery")
            compare(harness.el("rangeTitle", s).text, "Last 7 days")
            compare(harness.el("rangeSegments", s).current, "168")
            verify(!harness.el("batteryChart24", s))
            const week = harness.el("batteryWeek", s)
            verify(week.live)
            const rows = harness.els(week, "weekRow")
            compare(rows.length, 7)
            const today = rows[6]
            compare(harness.el("dayLabel", today).text, "Today")
            compare(harness.el("dayLabel", today).font.weight, Font.DemiBold)
            compare(harness.el("dayLabel", rows[5]).font.weight, Font.Normal)
            compare(harness.el("usedText", rows[0]).text, "no data")
            compare(harness.el("drainTitle", s).text, "On battery, per hour, last 7 days")
            // The switch asks; the data decides what is drawn.
            harness.reveal(harness.el("rangeSegments", s))
            mouseClick(harness.el("segment-24", harness.el("rangeSegments", s)))
            const spy = rangeSpy
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0], 24)
            verify(harness.el("batteryWeek", s), "still the week until the day arrives")
        }
        // The 60 s history push keeps the seven rows (no rebuild); a row's
        // line repaints only when its own day changed.
        function test_battery_week_updates_in_place() {
            const f = harness.fixture("eco-ac")
            f.chargeHistory.hours = 168
            harness.show("eco-ac", { openSections: ["battery"], chargeHours: 168, chargeHistory: f.chargeHistory })
            const week = harness.el("batteryWeek", harness.section("battery"))
            harness.frame()
            const rows = harness.els(week, "weekRow")
            compare(rows.length, 7)
            const paints = rows.map(function(r) { return r.paintCount })
            verify(paints[6] > 0, "today painted")
            // The same history again, as a new object: nothing moves.
            view.chargeHistory = JSON.parse(JSON.stringify(view.chargeHistory))
            harness.frame()
            let now = harness.els(week, "weekRow")
            for (let i = 0; i < 7; i++) {
                verify(now[i] === rows[i], "row " + i + " kept")
                compare(now[i].paintCount, paints[i], "row " + i + " not repainted")
            }
            // A minute later with one more point: today only.
            const later = JSON.parse(JSON.stringify(view.chargeHistory))
            const last = later.points[later.points.length - 1]
            later.now += 60
            later.points.push([later.now - 5, last[1] - 1].concat(last.slice(2)))
            view.chargeHistory = later
            harness.frame()
            now = harness.els(week, "weekRow")
            for (let i = 0; i < 7; i++) verify(now[i] === rows[i], "row " + i + " kept")
            verify(now[6].paintCount > paints[6], "today repainted")
            for (let i = 0; i < 6; i++) compare(now[i].paintCount, paints[i], "row " + i + " not repainted")
        }
        function test_battery_stop_moves_the_band_at_once() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const s = harness.section("battery")
            const chart = harness.el("batteryChart24", s)
            compare(harness.el("bandLabel", chart).text, "75–80")
            const segs = harness.el("stopSegments", s)
            harness.reveal(segs)
            mouseClick(harness.el("segment-70", segs))
            compare(limitSpy.count, 1)
            compare(limitSpy.signalArguments[0][0], true)
            compare(limitSpy.signalArguments[0][1], 70)
            compare(view.status.battery.limit.stop, 80, "no status change yet")
            compare(harness.el("bandLabel", chart).text, "65–70")
            compare(segs.current, "70")
            compare(harness.el("careLine", s).text,
                    "Stops charging at 70 %, resumes at 65 %, also while asleep on AC.")
            compare(harness.el("meter", s).ticks, [70])
            // The helper answers: the real stop takes over.
            const st = JSON.parse(JSON.stringify(view.status))
            st.battery.limit.stop = 70
            st.battery.limit_stop = 70
            view.status = st
            compare(view.pendingStop, 0)
            compare(harness.el("bandLabel", chart).text, "65–70")
            // A failed request puts the band back.
            mouseClick(harness.el("segment-60", segs))
            compare(harness.el("bandLabel", chart).text, "55–60")
            view.actionError = "authentication cancelled"
            compare(harness.el("bandLabel", chart).text, "65–70")
        }
        function test_battery_meter_follows_the_state() {
            harness.show("on-battery")
            const meter = function() { return harness.el("meter", harness.section("battery")) }
            verify(Qt.colorEqual(meter().fillColor, view.pal.battery))
            compare(harness.section("battery").sub, "On battery, 2 h 52 min left. Health 80 % of design.")
            harness.show("care-off")
            verify(Qt.colorEqual(meter().fillColor, view.pal.charging))
            compare(meter().ticks, [], "no stop tick with care off")
        }
        function test_battery_care_off() {
            harness.show("care-off", { openSections: ["battery"] })
            const s = harness.section("battery")
            compare(s.sub, "Charging to 100 %. Health 80 % of design.")
            verify(s.sub.indexOf("Held") < 0)
            const care = harness.el("careToggle", s)
            verify(care.visible && !care.on)
            verify(!harness.el("stopSegments", s).visible)
            compare(harness.el("careLine", s).text, "Charge to 100 % (off)")
            verify(harness.el("batteryEmpty", s).visible, "nothing to show here")
            verify(!harness.el("logButton", s).visible, "no log to offer without care")
            harness.reveal(care)
            mouseClick(harness.el("switch", care))
            compare(limitSpy.signalArguments[0][0], true)
            compare(limitSpy.signalArguments[0][1], 80)
            // With the log on, the charts still draw (no band: nothing is held).
            const f = harness.fixture("care-off")
            f.status.battery.limit_log = true
            harness.show("care-off", { openSections: ["battery"], status: f.status,
                                      chargeHistory: harness.fixture("eco-ac").chargeHistory })
            const chart = harness.el("batteryChart24", harness.section("battery"))
            verify(chart && chart.visible)
            verify(!harness.el("bandLabel", chart).visible)
            compare(harness.els(harness.section("battery"), "summaryFact")[3].label, "Held on AC")
        }
        // ── The day chart on screen ─────────────────────────────────────────
        // The hover tip is a box inside the chart: at the left edge, at the
        // right edge (flipped), with the accordion scrolled; over the strip
        // too, not over the hours below it.
        function test_battery_tip_stays_inside_the_chart() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const chart = harness.el("batteryChart24", harness.section("battery"))
            const plot = harness.el("batteryPlot", chart)
            const tip = harness.el("tipBox", chart)
            verify(tip, "an in-scene tip box")
            const inside = function(what) {
                const p = tip.mapToItem(chart, 0, 0)
                verify(p.x >= 0 && p.y >= 0 && p.x + tip.width <= chart.width
                       && p.y + tip.height <= chart.height, what)
                verify(harness.insideViewport(tip), what + ": on screen")
            }
            harness.reveal(plot)
            mouseMove(plot, plot.x0 + 2, plot.y0 + 40)
            tryVerify(function() { return tip.visible })
            inside("left edge")
            compare(tip.y, plot.y0 + 4)
            verify(harness.el("tip", tip).text.indexOf("\n") > 0, "time, then the reading")
            mouseMove(plot, plot.x1 - 2, plot.y0 + 40)
            tryVerify(function() { return tip.visible && tip.x + tip.width <= plot.x1 - 11 })
            inside("right edge, flipped")
            harness.scrollTo(harness.flick().contentY + 30)
            mouseMove(plot, plot.x0 + 60, plot.y0 + 40)
            tryVerify(function() { return tip.visible })
            inside("scrolled")
            mouseMove(plot, plot.x0 + 60, plot.stripY + plot.stripH / 2)
            tryVerify(function() { return tip.visible })
            mouseMove(plot, plot.x0 + 60, plot.axisY + 4)
            tryVerify(function() { return !tip.visible }, 5000, "nothing over the hours")
            mouseMove(view, 2, 2)
        }
        // Every hairline has its number, in a gutter of its own.
        function test_battery_chart_labels_every_hairline() {
            const f = harness.fixture("eco-ac")
            f.chargeHistory.points[12][1] = 45          // the low point: yMin 30, off the 20-step
            harness.show("eco-ac", { openSections: ["battery"], chargeHistory: f.chargeHistory })
            const chart = harness.el("batteryChart24", harness.section("battery"))
            const plot = harness.el("batteryPlot", chart)
            compare(chart.gridValues, [100, 80, 60, 40, 30])
            const labels = harness.els(chart, "yLabel")
            compare(labels.map(function(l) { return l.text }), ["100", "80", "60", "40", "30"])
            for (const l of labels) {
                verify(l.visible && l.width > 0 && l.implicitWidth > 0, l.text)
                verify(l.x >= 0 && l.x + l.width <= plot.x0, l.text + " in the gutter")
            }
            verify(plot.x0 >= labels[0].width, "the gutter fits 100")
        }
        // The whole chart sits inside the body's content width, on the same
        // left edge as the facts above it.
        function test_battery_chart_inside_the_body() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const s = harness.section("battery")
            const body = harness.el("batteryBody", s)
            const chart = harness.el("batteryChart24", s)
            const fits = function(item, what) {
                const p = item.mapToItem(body, 0, 0)
                verify(p.x >= 0 && p.x + item.width <= body.width + 0.5,
                       what + ": " + p.x + " + " + item.width + " in " + body.width)
            }
            compare(chart.mapToItem(body, 0, 0).x, harness.els(s, "summaryFact")[0].mapToItem(body, 0, 0).x)
            fits(chart, "chart")
            fits(harness.el("batteryPlot", chart), "plot")
            for (const b of harness.els(chart, "stripBlock")) fits(b, "strip block")
            for (const l of harness.els(chart, "yLabel")) fits(l, "y label " + l.text)
            const legend = harness.el("legend", chart)
            fits(legend, "legend")
            const keys = harness.els(legend, "legendKey")
            compare(keys.length, 4)
            for (const k of keys) fits(k, "legend key")
        }
        // The empty slot says why, by state: care off records nothing (no
        // button: the care switch is right above), care on with the log off
        // offers the log, the log on with no rows yet says it fills in.
        function test_battery_empty_slot_says_why() {
            const why = function() {
                const s = harness.section("battery")
                return { shown: harness.el("batteryEmpty", s).visible,
                         words: shownText(harness.el("batteryEmpty", s)),
                         button: harness.el("logButton", s).visible }
            }
            harness.show("care-off", { openSections: ["battery"] })
            let w = why()
            verify(w.shown)
            compare(w.words, ["No history yet", "Nothing is recorded while Battery care is off."])
            verify(!w.button)
            // Care off with the log on and no rows: still nothing is recorded.
            const off = harness.fixture("care-off")
            off.status.battery.limit_log = true
            const none = harness.fixture("eco-ac").chargeHistory
            none.points = []
            harness.show("care-off", { openSections: ["battery"], status: off.status, chargeHistory: none })
            w = why()
            compare(w.words, ["No history yet", "Nothing is recorded while Battery care is off."])
            verify(!w.button)
            harness.show("log-off", { openSections: ["battery"] })
            w = why()
            compare(w.words, ["No history yet", "The Battery care log records every change of charge and "
                              + "power source. Turn it on to see the last day and week here."])
            verify(w.button)
            const f = harness.fixture("eco-ac")
            f.chargeHistory.points = []
            harness.show("eco-ac", { openSections: ["battery"], chargeHistory: f.chargeHistory })
            w = why()
            compare(w.words, ["No history yet", "It fills in as the battery changes."])
            verify(!w.button)
        }
        // A driver without charge control: the text replaces the switch, and
        // there is no log to offer.
        function test_battery_care_unsupported() {
            const f = harness.fixture("eco-ac")
            f.status.battery.charge_supported = false
            harness.show("eco-ac", { openSections: ["battery"], status: f.status })
            const s = harness.section("battery")
            verify(!harness.el("careToggle", s).visible)
            compare(harness.el("careUnsupported", s).text,
                    "This battery's driver offers no charge control. On this OMEN, install kernel/hp-wmi-charge")
            verify(!harness.el("batteryEmpty", s).visible)
            verify(!harness.el("rangeTitle", s).visible)
            compare(harness.el("capacityFact", s).text, "80 % of design (66.5 / 83 Wh)")
        }
        // A new reading every minute moves nothing; only a range switch or
        // the log going on/off changes the body's height.
        function test_battery_body_keeps_its_height() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const s = harness.section("battery")
            const h = s.height, head = s.headerItem.height
            const later = JSON.parse(JSON.stringify(view.chargeHistory))
            later.now += 60
            later.points.push([later.now - 10, 79, true, "inhibit-charge", "Not charging", null, "normal"])
            const st = JSON.parse(JSON.stringify(view.status))
            st.battery.capacity = 79
            st.battery.minutes_left = 300
            view.status = st
            view.chargeHistory = later
            harness.settle()
            compare(s.headerItem.height, head)
            compare(s.height, h)
        }
        function test_battery_charts_repaint_only_while_live() {
            harness.show("eco-ac", { openSections: ["battery"] })
            const chart = harness.el("batteryChart24", harness.section("battery"))
            verify(chart.live)
            harness.frame()
            verify(chart.paintCount > 0, "painted while shown")
            view.expanded = false
            verify(!chart.live)
            harness.frame()
            const n = chart.paintCount
            const later = JSON.parse(JSON.stringify(view.chargeHistory))
            later.now += 60
            view.chargeHistory = later
            harness.frame()
            compare(chart.paintCount, n, "no paint while collapsed")
            view.expanded = true
            harness.frame()
            verify(chart.paintCount > n, "repaints once shown again")
        }
        function test_eco_changes_section() {
            harness.show("eco-ac", { openSections: ["eco"] })
            const eco = harness.section("eco")
            verify(eco.visible)
            compare(eco.value, Modes.ecoChangesValue(view.status))
            compare(eco.value, "4 in place")
            compare(harness.el("atApply", eco).text, "14.07 W → 14.85 W")
            const rows = shownText(eco)
            verify(rows.indexOf("Sustained power (PL1)") >= 0)
            verify(rows.indexOf("managed by power-profiles-daemon") >= 0)
            // "was X": what Eco found, where it differs.
            const was = harness.els(eco, "knobWas").filter(function(t) { return t.visible })
            compare(was.map(function(t) { return t.text }), ["was 55 W", "was 130 W", "was 100%"])
            for (const t of harness.els(eco, "knobWas")) compare(t.textFormat, Text.PlainText)
            compare(harness.el("selfTestText", eco).text, "no self-test run yet")
            harness.scrollTo(harness.maxY())
            mouseClick(harness.el("selfTestButton", eco))
            compare(selfTestSpy.count, 1)
            view.lastTest = { pass: true, applicable: true,
                              checks: [{ status: "ok" }, { status: "ok" }, { status: "skipped" }] }
            compare(harness.el("selfTestText", eco).text, "self-test passed: 3 checks, 1 skipped")
            harness.show("max")
            verify(!harness.section("eco").visible, "Eco changes only in Eco")
        }
        function test_wifi_row() {
            harness.show("eco-ac")
            const row = harness.el("wifiRow")
            verify(row.visible)
            compare(row.hint, Modes.wifiHint(view.status.wifi))
            verify(row.on)
            harness.scrollTo(harness.maxY())    // the GPU row pushed it below the fold
            mouseClick(harness.el("switch", row))
            compare(wifiSpy.count, 1)
            compare(wifiSpy.signalArguments[0][0], false)
        }

        // ── Limits and Heat and fans ─────────────────────────────────────────
        function test_limits_section() {
            const f = harness.show("eco-ac", { openSections: ["limits"] })
            const sec = harness.section("limits")
            verify(sec.visible)
            compare(sec.value, "PL1 25 W")
            compare(sec.sub, Modes.limitsSub(Modes.ringStats(f.wattsRing, 25), 25, "At the 25 W limit"))
            const m = harness.el("meter", sec)
            compare(m.to, 35)
            compare(m.value, 25)
            compare(m.ticks, [25])
            compare(m.range, [Modes.ringStats(f.wattsRing, 25).lo, Modes.ringStats(f.wattsRing, 25).hi])
            const rows = harness.els(sec, "limitRow")
            compare(rows.length, 4)
            compare(harness.shownText(rows[0]).join("|"), "Sustained|25 W|55 W")
            compare(harness.shownText(rows[1]).join("|"), "Bursts|35 W|130 W")
            compare(harness.shownText(rows[2]).join("|"), "Clock ceiling|40 %|100 %")
            compare(harness.shownText(rows[3]).join("|"), "Clock now|1900 MHz average")
            const t = harness.shownText(sec)
            verify(t.indexOf("Core i9-13900HX") >= 0, "CPU model")
            verify(t.indexOf("What held it back, last 10 minutes") >= 0)
            const shares = harness.els(sec, "limitShare")
            verify(shares.length >= 1)
            compare(harness.shownText(shares[0])[0], "sustained power limit (PL1)")
            compare(harness.el("limitsChart", sec).height, 140)
            compare(harness.el("limitsChart", sec).threshold.label, "PL1 25 W")
            verify(!harness.el("ecLine", sec).visible)
            verify(!harness.el("limitsEmpty", sec).visible)
        }
        function test_limits_sampler_off_and_amd_and_ec() {
            harness.show("sampler-off", { openSections: ["limits"], showWatts: false })
            let sec = harness.section("limits")
            compare(sec.sub, "Turn on \"Show watts\" to see what holds the CPU back.")
            verify(!harness.el("limitsChart", sec).visible)
            compare(harness.el("limitsEmpty", sec).text, "Turn on \"Show watts\" to see this live")
            compare(harness.els(sec, "limitRow").length, 4, "the knobs do not need the sampler")
            harness.show("amd-freq", { openSections: ["limits"] })
            sec = harness.section("limits")
            compare(sec.value, "Ceiling 2154 MHz")
            compare(harness.els(sec, "limitRow").length, 2)
            compare(harness.shownText(harness.els(sec, "limitRow")[0]).join("|"), "Clock ceiling|2154 MHz|5386 MHz")
            compare(harness.el("meter", sec).ticks.length, 0)
            harness.show("max", { openSections: ["limits"] })
            sec = harness.section("limits")
            compare(harness.el("ecLine", sec).text, "EC 44 W fallback: held off, keep-alive 12 s ago")
            compare(harness.el("ecLine", sec).color, Kirigami.Theme.positiveTextColor)
            // In Max both PL1 readings are the one file's.
            compare(harness.shownText(harness.els(sec, "limitRow")[0]).join("|"), "Sustained|130 W|130 W")
            harness.show("max-paused", { openSections: ["limits"] })
            compare(harness.el("ecLine", sec).text, "EC 44 W fallback: not held off while paused")
            compare(harness.el("ecLine", sec).color, Kirigami.Theme.neutralTextColor)
            harness.show("max", { openSections: ["limits"] })
            const st = JSON.parse(JSON.stringify(view.status))
            st.board = "8A17"
            view.status = st
            harness.settle()
            compare(harness.el("ecLine", sec).text, Modes.EC_8A17_NOTE)
            compare(harness.el("ecLine", sec).color, Kirigami.Theme.disabledTextColor)
        }
        function test_heat_section() {
            const f = harness.show("eco-ac", { openSections: ["heat"] })
            const sec = harness.section("heat")
            verify(sec.visible)
            compare(sec.value, "66 \u00b0C")
            compare(sec.sub, Modes.heatSub(view.status))
            const m = harness.el("meter", sec)
            compare(m.from, 30)
            compare(m.to, 105)
            compare(m.value, 66)
            compare(m.ticks, [97])
            compare(m.fillColor, Kirigami.Theme.textColor)
            const chart = harness.el("heatChart", sec)
            verify(chart.visible)
            compare(chart.height, 120)
            compare(chart.threshold.label, "Throttles at 97 \u00b0C")
            verify(!harness.el("heatEmpty", sec).visible)
            compare(harness.el("fansFact", sec).text, "3100 / 3400 RPM")
            compare(harness.el("controlFact", sec).text, "the laptop's own curve")
            compare(harness.el("hotFact", sec).text, "6 min thermally throttled")
            verify(!harness.el("fanWatchFact", sec).visible)
            verify(!harness.el("driverNote", sec).visible)
            const hot = JSON.parse(JSON.stringify(view.status))
            hot.pkg_temp_c = 95
            view.status = hot
            compare(m.fillColor, Kirigami.Theme.negativeTextColor)
            const warm = JSON.parse(JSON.stringify(hot))
            warm.pkg_temp_c = 88
            view.status = warm
            compare(m.fillColor, Kirigami.Theme.neutralTextColor)
            // Thresholds stay on TjMax (100), not the 97 throttle point.
            const edge = JSON.parse(JSON.stringify(hot))
            compare(edge.board, "8BAB")
            edge.pkg_temp_c = 94
            view.status = edge
            compare(m.fillColor, Kirigami.Theme.neutralTextColor)
            const edge2 = JSON.parse(JSON.stringify(hot))
            edge2.pkg_temp_c = 95
            view.status = edge2
            compare(m.fillColor, Kirigami.Theme.negativeTextColor)
        }
        function test_heat_empty_max_stall_and_driver() {
            harness.show("sampler-off", { openSections: ["heat"], showWatts: false })
            let sec = harness.section("heat")
            verify(!harness.el("heatChart", sec).visible)
            compare(harness.el("heatEmpty", sec).text, "No temperature in the watts record yet")
            harness.show("max", { openSections: ["heat"] })
            sec = harness.section("heat")
            compare(harness.el("controlFact", sec).text, "Max: fans at full speed")
            compare(harness.el("fansFact", sec).text, "5600 / 6100 RPM")
            harness.show("fan-stall", { openSections: ["heat"] })
            sec = harness.section("heat")
            compare(harness.el("fanWatchFact", sec).text, Modes.fanStallText(view.status))
            compare(harness.el("fansFact", sec).text, "5900 / 6300 RPM  (full speed)")
            const hold = harness.el("holdText", sec)
            compare(hold.text, Modes.fanHoldText(view.status, view.nowSec))
            verify(hold.visible)
            // A plain status (read while the popup was closed) has no fan
            // read: the line keeps its place and text until a live one.
            const h = sec.height
            const plain = JSON.parse(JSON.stringify(view.status))
            plain.fans.rpm = []
            plain.fans.pwm_enable = null
            view.status = plain
            harness.settle()
            verify(hold.visible, "kept")
            compare(sec.height, h, "nothing moves")
            // The same from a helper that says it did not read them.
            const marked = JSON.parse(JSON.stringify(plain))
            marked.fans.live = false
            view.status = marked
            harness.settle()
            verify(hold.visible, "kept: not read")
            // A --deep status that read the fans but not pwm1_enable: no stale line.
            const failed = JSON.parse(JSON.stringify(plain))
            failed.fans.live = true
            failed.fans.rpm = [5900, 6300]
            view.status = failed
            harness.settle()
            verify(!hold.visible, "pwm1_enable unreadable: the line goes")
            view.status = harness.fixture("fan-stall").status
            harness.settle()
            verify(hold.visible, "read again")
            const auto = JSON.parse(JSON.stringify(plain))
            auto.fans.rpm = [3100, 3300]
            auto.fans.pwm_enable = "2"
            view.status = auto
            harness.settle()
            verify(!hold.visible, "a live read: back to automatic")
            const st = JSON.parse(JSON.stringify(view.status))
            st.fans.zeroes_fans = true
            view.status = st
            harness.settle()
            compare(harness.el("driverNote", sec).text, Modes.fanDriverWarning(st))
            verify(sec.sub.indexOf("Fans may stop after profile changes.") > 0)
            compare(harness.el("driverNote", sec).color, Kirigami.Theme.neutralTextColor)
        }
        function test_charts_repaint_only_while_live() {
            harness.show("eco-ac", { openSections: ["limits", "heat"] })
            const c = harness.el("heatChart", harness.section("heat"))
            const l = harness.el("limitsChart", harness.section("limits"))
            verify(c.live && l.live)
            view.expanded = false
            verify(!c.live && !l.live)
            view.expanded = true
        }
        function test_section_headers_do_not_jump() {
            harness.show("eco-ac", { openSections: [] })
            const heights = []
            for (const id of ["limits", "heat"]) heights.push(harness.section(id).headerItem.height)
            const st = JSON.parse(JSON.stringify(view.status))
            st.pkg_temp_c = 99
            st.fans.rpm = [6100, 6300]
            view.status = st
            const ring = view.wattsRing.slice()
            ring.push({ cpu_w: 99, cpu_limit: ["PL1", "thermal", "PROCHOT"], temp_c: 99, at: ring[ring.length - 1].at + 3, interval: 3 })
            view.wattsRing = ring
            harness.settle()
            compare(harness.section("limits").headerItem.height, heights[0])
            compare(harness.section("heat").headerItem.height, heights[1])
        }

        // ── GPU sections ─────────────────────────────────────────────────────
        function test_gpu_holder_row_and_fix() {
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"] })
            const row = harness.section("gpuHolder")
            verify(row.visible && row.tinted, "tinted holder row")
            verify(!harness.section("gpu").visible)
            compare(row.title, "Kept awake by firefox")
            compare(row.value, "7 W")
            verify(row.sub.indexOf("Rendering") >= 0 || row.sub.indexOf("EGL") >= 0, row.sub)
            verify(harness.yIn(row) < harness.yIn(harness.section("limits")), "first section")
            const fix = harness.el("flatpakFix", row)
            verify(fix && fix.visible)
            compare(harness.el("fixTitle", fix).text, "Keep firefox on the Intel GPU")
            compare(harness.el("fixText", fix).text,
                "firefox runs as a Flatpak (org.mozilla.firefox) and has no work on the NVIDIA GPU. "
                + "One Flatpak setting makes it load Mesa only, so the NVIDIA GPU can sleep. "
                + "It takes effect the next time firefox starts; undo it here.")
            compare(harness.el("fixSet", fix).text, "Keep on Intel GPU")
            compare(harness.el("fixHint", fix).text,
                "no root, one file in ~/.local/share/flatpak/overrides")
            verify(!harness.el("fixUndo", fix).visible)
            // The readings and the lanes.
            const all = harness.shownText(row).join("\n")
            verify(all.indexOf("7 W of 80 W, 12 % busy") >= 0, all)
            verify(all.indexOf("1200 / 5000 MHz, 52 \u00b0C") >= 0, all)
            verify(all.indexOf("Xwayland") >= 0 && all.indexOf("does not keep it awake") >= 0, all)
            verify(all.indexOf("NVIDIA GeForce RTX 4060 Laptop GPU") >= 0, all)
            verify(all.indexOf("Today the GPU was awake") >= 0, all)
        }
        // An override set earlier: Undo stays reachable in both GPU bodies,
        // also once the app no longer holds the card.
        function test_kept_on_intel_gpu_with_undo_in_both_bodies() {
            const f = harness.fixture("normal-gpu-awake")
            f.status.dgpu.egl_overrides = ["org.telegram.desktop", "x; rm -rf ~", "org.mozilla.firefox"]
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], status: f.status })
            let row = harness.section("gpuHolder")
            // firefox is the fix block's app (not set yet): listed once only there.
            let items = harness.els(row, "eglOverride")
            compare(items.length, 1)
            const label = harness.el("eglOverrideText", items[0])
            compare(label.text, "Kept on the Intel GPU: org.telegram.desktop")
            compare(label.textFormat, Text.PlainText)
            harness.reveal(harness.el("eglOverrideUndo", items[0]))
            mouseClick(harness.el("eglOverrideUndo", items[0]))
            compare(fixSpy.count, 1)
            compare(fixSpy.signalArguments[0][0], "undo")
            compare(fixSpy.signalArguments[0][1], "org.telegram.desktop")
            // Asleep: the GPU body lists every valid one.
            const a = harness.asleep(f)
            a.status.dgpu.egl_overrides = f.status.dgpu.egl_overrides
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status, watts: a.watts,
                                               gpuLog: a.gpuLog })
            row = harness.section("gpu")
            items = harness.els(row, "eglOverride")
            compare(items.map(function(i) { return harness.el("eglOverrideText", i).text }),
                    ["Kept on the Intel GPU: org.mozilla.firefox", "Kept on the Intel GPU: org.telegram.desktop"])
            harness.reveal(harness.el("eglOverrideUndo", items[0]))
            mouseClick(harness.el("eglOverrideUndo", items[0]))
            compare(fixSpy.count, 2)
            compare(fixSpy.signalArguments[1][1], "org.mozilla.firefox")
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status, watts: a.watts,
                                               gpuLog: a.gpuLog, busy: true })
            verify(!harness.el("eglOverrideUndo", harness.els(row, "eglOverride")[0]).enabled, "busy")
        }
        // The plain status (popup closed) reads no fan: the row and the
        // body keep their place until the --deep one comes.
        function test_heat_without_a_live_fan_read() {
            const f = harness.fixture("eco-ac")
            const plain = JSON.parse(JSON.stringify(f.status))
            plain.fans.rpm = []
            plain.fans.pwm_enable = null
            plain.pkg_temp_c = null
            harness.show("eco-ac", { openSections: ["heat"], status: plain })
            const sec = harness.section("heat")
            verify(sec.visible, "fans.available alone keeps the row")
            compare(harness.el("fansFact", sec).text, "—")
            const warm = JSON.parse(JSON.stringify(plain))
            warm.pkg_temp_c = f.status.pkg_temp_c
            view.status = warm
            harness.settle()
            const h = sec.height
            view.status = f.status
            harness.settle()
            compare(harness.el("fansFact", sec).text, "3100 / 3400 RPM")
            compare(sec.height, h)
        }
        // The GPU's temperature turns amber from 85 °C, as before.
        function test_gpu_hot_clocks_fact() {
            const f = harness.show("normal-gpu-awake", { openSections: ["gpuHolder"] })
            const row = harness.section("gpuHolder")
            const fact = harness.el("clocksFact", row)
            compare(fact.text, "1200 / 5000 MHz, 52 \u00b0C")
            compare(fact.color, Kirigami.Theme.textColor)
            const w = JSON.parse(JSON.stringify(f.watts))
            w.gpu.temp_c = 86
            view.watts = w
            compare(fact.text, "1200 / 5000 MHz, 86 \u00b0C")
            compare(fact.color, Kirigami.Theme.neutralTextColor)
        }
        function test_flatpak_fix_click_emits_set_and_undo() {
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"] })
            mouseClick(harness.el("fixSet", harness.section("gpuHolder")))
            compare(fixSpy.count, 1)
            compare(Array.from(fixSpy.signalArguments[0]), ["set", "org.mozilla.firefox"])
            const f = harness.fixture("normal-gpu-awake")
            f.status.dgpu.holders[0].egl_override = true
            view.status = f.status
            harness.settle()
            const fix = harness.el("flatpakFix", harness.section("gpuHolder"))
            compare(harness.el("fixDone", fix).text, "Set. Restart firefox to apply.")
            verify(!harness.el("fixSet", fix).visible)
            mouseClick(harness.el("fixUndo", fix))
            compare(fixSpy.count, 2)
            compare(Array.from(fixSpy.signalArguments[1]), ["undo", "org.mozilla.firefox"])
        }
        function test_native_holder_gets_no_fix_block() {
            const f = harness.fixture("normal-gpu-awake")
            const h = f.status.dgpu.holders[0]
            h.app = null; h.has_context = true; h.egl_nvidia = null; h.mesa_egl = null; h.egl_override = null
            h.name = "blender"
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], status: f.status })
            compare(harness.section("gpuHolder").title, "Kept awake by blender")
            verify(harness.el("flatpakFix", harness.section("gpuHolder")) === null
                   || !harness.el("flatpakFix", harness.section("gpuHolder")).visible)
            compare(fixSpy.count, 0)
        }
        function test_a_hostile_app_id_gets_no_button() {
            const f = harness.fixture("normal-gpu-awake")
            f.status.dgpu.holders[0].app = "org.x.y; rm -rf ~"
            f.status.dgpu.holders[0].name = "<b>fire</b>fox"
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], status: f.status })
            const fix = harness.el("flatpakFix", harness.section("gpuHolder"))
            verify(fix === null || !fix.visible)
            compare(harness.section("gpuHolder").title, "Kept awake by <b>fire</b>fox")
            for (const t of harness.texts(harness.section("gpuHolder"), []))
                compare(t.textFormat, Text.PlainText, t.text)
        }
        function test_gpu_lanes_segments_and_tooltips() {
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"] })
            const segs = harness.els(harness.section("gpuHolder"), "laneSeg")
            compare(segs.length, 2, "two stretches of firefox")
            const tips = segs.map(function(s) { return s.tipText })
            verify(/^firefox \(pid 3120\) \d\d:\d\d\u2013\d\d:\d\d$/.test(tips[0]), tips[0])
            verify(/^firefox \(pid 3120\) \d\d:\d\d\u2013now$/.test(tips[1]), tips[1])
            compare(segs[0].opacity, 0.7)
            compare(segs[1].opacity, 1)
            verify(segs[0].width >= 3 && segs[1].width >= 3)
        }
        function test_gpu_asleep_section() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status,
                         watts: a.watts, gpuLog: a.gpuLog })
            const row = harness.section("gpu")
            verify(row.visible && !row.tinted)
            verify(!harness.section("gpuHolder").visible)
            compare(row.value, "Asleep")
            verify(row.sub.indexOf("Asleep since") === 0, row.sub)
            const all = harness.shownText(row).join("\n")
            verify(all.indexOf("asleep (D3cold)") >= 0, all)
            verify(all.indexOf("None on the NVIDIA GPU") >= 0, all)
            verify(all.indexOf("Today the GPU was awake") >= 0, all)
        }
        function test_gpu_log_off_hint() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status,
                         watts: a.watts, gpuLog: null })
            compare(harness.section("gpu").sub, "Asleep. Turn on \"Show watts\" to record who wakes it.")
            verify(harness.shownText(harness.section("gpu")).join("\n")
                   .indexOf("Turn on \"Show watts\" to record who wakes it.") >= 0)
        }
        function test_gpu_awake_without_keepers() {
            const f = harness.fixture("normal-gpu-awake")
            f.status.dgpu.holders = []
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: f.status })
            const row = harness.section("gpu")
            verify(row.visible && !row.tinted && !harness.section("gpuHolder").visible)
            compare(row.value, "7 W")
            verify(row.sub.indexOf("Nothing has a context on it") === 0, row.sub)
            const all = harness.shownText(row).join("\n")
            verify(all.indexOf("7 W of 80 W, 12 % busy") >= 0, all)
            // No reading at all: "Awake".
            const st = JSON.parse(JSON.stringify(f.status))
            st.dgpu.gpu = null
            view.watts = null
            view.status = st
            harness.settle()
            compare(row.value, "Awake")
        }
        // Review focus 4: the card changes state while its row is open and
        // scrolled inside its body (so the sticky header shows it); the other
        // row keeps its own open state.
        // Eight more lanes, today whatever the time of day (the body draws
        // today only), after the log's last event and keeping its state.
        function manyLanes(log) {
            const names = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel"]
            const now = Date.now() / 1000, day = new Date()
            day.setHours(0, 0, 0, 0)
            const last = log.events[log.events.length - 1]
            const t1 = Math.max(last.t + 1, day.getTime() / 1000 + 1, now - 300)
            const many = names.map(function(n, i) { return { pid: 100 + i, name: n } })
            if (last.awake) {
                log.events.push({ t: t1, awake: true, holders: (last.holders || []).concat(many) })
            } else {
                log.events.push({ t: t1, awake: true, holders: many },
                                { t: (t1 + now) / 2, awake: false })
            }
        }
        function scrollInside(row) {
            tc.wait(0)
            harness.scrollTo(Math.min(harness.maxY(), row.y + 40))
            verify(harness.flick().contentY > row.y, "scrolled into the body")
            const sticky = harness.el("stickyHeader")
            verify(sticky.visible && sticky.section === row, "the sticky header shows the row")
        }
        function test_gpu_sleeps_while_the_holder_row_is_open_and_scrolled() {
            const f = harness.fixture("normal-gpu-awake")
            manyLanes(f.gpuLog)
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], gpuLog: f.gpuLog })
            const row = harness.section("gpuHolder")
            scrollInside(row)
            const acc = harness.flick()
            const a = harness.asleep(f)
            view.status = a.status; view.watts = a.watts; view.gpuLog = a.gpuLog
            harness.settle()
            verify(!row.visible)
            verify(harness.section("gpu").visible)
            verify(!harness.section("gpu").open, "the GPU row has its own, closed state")
            verify(acc.contentY >= 0 && acc.contentY <= harness.maxY() + 0.5, "contentY in bounds")
            verify(harness.el("stickyHeader").section !== row, "the sticky overlay dropped the hidden row")
            verify(view.openSections.indexOf("gpuHolder") >= 0, "its open state is kept")
            // Back awake: the holder row is open again.
            view.status = f.status; view.watts = f.watts; view.gpuLog = f.gpuLog
            harness.settle()
            verify(row.visible && row.open)
            verify(acc.contentY <= harness.maxY() + 0.5)
        }
        function test_gpu_wakes_while_the_gpu_row_is_open_and_scrolled() {
            const f = harness.fixture("normal-gpu-awake")
            manyLanes(f.gpuLog)
            const a = harness.asleep(f)
            manyLanes(a.gpuLog)
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status,
                         watts: a.watts, gpuLog: a.gpuLog })
            const row = harness.section("gpu")
            verify(row.open)
            scrollInside(row)
            const acc = harness.flick()
            view.status = f.status; view.watts = f.watts; view.gpuLog = f.gpuLog
            harness.settle()
            verify(harness.section("gpuHolder").visible)
            verify(!harness.section("gpuHolder").open)
            verify(!row.visible)
            verify(harness.el("stickyHeader").section !== row)
            verify(view.openSections.indexOf("gpu") >= 0)
            verify(acc.contentY >= 0 && acc.contentY <= harness.maxY() + 0.5)
        }
        // Scrolled down to Battery, the GPU wakes: the holder row comes in
        // at the top and the GPU row (cut by the top of the view) goes;
        // Battery stays put. It sleeps again: the row now at the top (Heat)
        // stays, and only what is below the GPU row coming back moves down.
        function test_gpu_waking_above_moves_nothing_in_view() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            harness.show("normal-gpu-awake", { openSections: ["battery"], status: a.status,
                         watts: a.watts, gpuLog: a.gpuLog })
            const bat = harness.section("battery"), heat = harness.section("heat")
            harness.scrollTo(0)
            harness.scrollTo(Math.min(harness.maxY(), bat.y - 30))
            verify(harness.flick().contentY > 0, "scrolled")
            const y0 = harness.yIn(bat.headerItem)
            view.status = f.status; view.watts = f.watts; view.gpuLog = f.gpuLog
            harness.settle()
            verify(harness.section("gpuHolder").visible && !harness.section("gpu").visible)
            compare(harness.yIn(bat.headerItem), y0, "woke: Δ 0")
            const h0 = harness.yIn(heat.headerItem)
            view.status = a.status; view.watts = a.watts; view.gpuLog = a.gpuLog
            harness.settle()
            const gpu = harness.section("gpu")
            verify(gpu.visible && !harness.section("gpuHolder").visible)
            compare(harness.yIn(heat.headerItem), h0, "slept: the row at the top stays")
            compare(harness.yIn(bat.headerItem), y0 + gpu.height, "the GPU row came back above Battery")
        }
        // Opening on an old status: the GPU changed state while the popup
        // was closed, and this opening's --deep status comes a moment later.
        function reopen() { view.expanded = false; view.expanded = true; harness.settle() }
        // With "Show watts" on, the sampler's fresh record says at once
        // where the GPU row goes: nothing swaps when the --deep status comes.
        function test_open_on_an_old_status_with_the_sampler() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            harness.show("normal-gpu-awake", { status: a.status, gpuLog: a.gpuLog, watts: f.watts,
                                               deepAt: Date.now() - 3600000 })
            reopen()
            verify(harness.section("gpuHolder").visible, "the holder row at once")
            verify(!harness.section("gpu").visible)
            verify(view.gpuLayoutKnown, "nothing to wait for")
            tryVerify(function() { return !harness.el("sectionsCover").visible })
            compare(harness.el("value", harness.column("gpu")).text, "7", "the hero agrees")
            const ys = harness.rowYs(), lim = harness.yIn(harness.section("limits"))
            view.deepAt = Date.now()
            view.status = f.status; view.gpuLog = f.gpuLog
            harness.settle()
            compare(harness.rowYs(), ys, "the --deep status moves nothing")
            compare(harness.yIn(harness.section("limits")), lim)
            // The sampler says asleep now (the last --deep said awake): the
            // GPU row, at once, and no holder row from the old status.
            view.deepAt = Date.now() - 1000
            reopen()
            view.watts = a.watts
            harness.settle()
            verify(!harness.section("gpuHolder").visible)
            verify(harness.section("gpu").visible)
            compare(harness.section("gpu").value, "Asleep")
        }
        // Without it nothing fresh says where the GPU row goes: the sections
        // wait under a cover (the tiles and the hero do not) until the
        // --deep status, a status error, or a short while.
        function test_open_on_an_old_status_without_the_sampler() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            harness.show("normal-gpu-awake", { status: a.status, gpuLog: a.gpuLog, showWatts: false,
                                               deepAt: Date.now() - 3600000 })
            harness.scrollTo(0)
            reopen()
            const cover = harness.el("sectionsCover")
            verify(cover.visible, "the sections are covered")
            const opts = harness.el("modeOptions")
            verify(harness.yIn(cover) >= harness.yIn(opts) + opts.height - 0.5, "the tiles are not")
            const hb = harness.section("limits").headerItem
            const p = hb.mapToItem(view, hb.width / 2, hb.height / 2)
            mouseClick(view, p.x, p.y)
            compare(sectionSpy.count, 0, "nothing under the cover takes a click")
            view.deepAt = Date.now()
            view.status = f.status; view.gpuLog = f.gpuLog
            harness.settle()
            tryVerify(function() { return !cover.visible })
            verify(harness.section("gpuHolder").visible)
            // A status error lifts it as well.
            view.deepAt = Date.now() - 1000
            reopen()
            verify(cover.visible)
            view.statusError = "status exited 1"
            tryVerify(function() { return !cover.visible })
            view.statusError = ""
            // And so does a while without an answer.
            view.coverWaitMs = 100
            reopen()
            verify(cover.visible)
            tryVerify(function() { return !cover.visible }, 5000, "it never stays")
            view.coverWaitMs = 2000
        }
        // Opening on a plain status (an action or the start refreshed it while
        // the popup was closed) with a GPU body open: what only --deep reads
        // (the "Kept on the Intel GPU" rows, who has the card open, Dynamic
        // Boost) is the last --deep status's until this opening's comes, so
        // nothing below moves when it does.
        function test_open_on_a_plain_status_keeps_an_open_gpu_body_still() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            a.status.dgpu.egl_overrides = ["org.mozilla.firefox", "org.telegram.desktop"]
            a.status.dgpu.holders = [harness.xwayland]
            harness.show("normal-gpu-awake", { openSections: ["gpu", "battery"], status: a.status,
                                               watts: a.watts, gpuLog: a.gpuLog })
            harness.scrollTo(0)
            const row = harness.section("gpu"), cover = harness.el("sectionsCover")
            const bat = harness.section("battery").headerItem
            const y0 = harness.yIn(bat)
            view.expanded = false
            view.deepAt = Date.now() - 3600000
            view.status = harness.plain(a.status)
            view.expanded = true
            harness.settle()
            verify(view.gpuLayoutKnown, "the sampler says asleep, as the last --deep status did")
            tryVerify(function() { return !cover.visible })
            compare(harness.els(row, "eglOverride").length, 2, "the last known overrides")
            compare(harness.els(row, "holder").length, 1, "the last known holders")
            verify(harness.el("boostFact", row).visible, "the last known Dynamic Boost")
            compare(harness.yIn(bat), y0)
            view.deepAt = Date.now()
            view.status = a.status
            harness.settle()
            compare(harness.yIn(bat), y0, "the --deep status moves nothing")
            // Awake and held: the holder body keeps its fix block, list and rows too.
            f.status.dgpu.egl_overrides = ["org.telegram.desktop"]
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder", "battery"], status: f.status })
            harness.scrollTo(0)
            const hrow = harness.section("gpuHolder")
            const y1 = harness.yIn(bat)
            view.expanded = false
            view.deepAt = Date.now() - 3600000
            view.status = harness.plain(f.status)
            view.expanded = true
            harness.settle()
            verify(view.gpuLayoutKnown)
            tryVerify(function() { return !cover.visible })
            verify(harness.el("flatpakFix", hrow).visible)
            compare(harness.els(hrow, "eglOverride").length, 1)
            compare(harness.yIn(bat), y1)
            view.deepAt = Date.now()
            view.status = f.status
            harness.settle()
            compare(harness.yIn(bat), y1, "the --deep status moves nothing")
        }
        // Nothing read with --deep yet (the first opening), or only while the
        // card was in the other state: an open GPU body waits under the cover
        // for this opening's --deep status, and nothing moves in sight.
        function test_open_gpu_body_without_a_fitting_deep_status_waits() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            a.status.dgpu.egl_overrides = ["org.mozilla.firefox"]
            harness.show("normal-gpu-awake", { openSections: ["gpu", "battery"], status: harness.plain(a.status),
                                               watts: a.watts, gpuLog: a.gpuLog, deepAt: Date.now() - 3600000 })
            harness.scrollTo(0)
            reopen()
            const cover = harness.el("sectionsCover"), bat = harness.section("battery").headerItem
            verify(!view.gpuLayoutKnown && cover.visible, "nothing known: the sections wait")
            view.deepAt = Date.now()
            view.status = a.status
            harness.settle()
            tryVerify(function() { return !cover.visible })
            compare(harness.els(harness.section("gpu"), "eglOverride").length, 1)
            const y = harness.yIn(bat)
            // The last --deep status was read awake; the card sleeps now.
            harness.show("normal-gpu-awake", { openSections: ["gpu", "battery"] })
            view.expanded = false
            view.deepAt = Date.now() - 3600000
            view.status = harness.plain(a.status)
            view.watts = a.watts
            view.gpuLog = a.gpuLog
            view.expanded = true
            harness.settle()
            verify(!view.gpuLayoutKnown && cover.visible, "read in the other state: it waits")
            view.deepAt = Date.now()
            view.status = a.status
            harness.settle()
            tryVerify(function() { return !cover.visible })
            compare(harness.yIn(bat), y)
            // With the GPU body closed nothing waits for it.
            harness.show("normal-gpu-awake", { openSections: ["battery"], status: harness.plain(a.status),
                                               watts: a.watts, gpuLog: a.gpuLog, deepAt: Date.now() - 3600000 })
            reopen()
            verify(view.gpuLayoutKnown)
        }
        // Asleep, the processes that have it open without keeping it awake
        // are listed, dimmed, as the old popup did.
        function test_asleep_body_lists_who_has_it_open() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            const x = JSON.parse(JSON.stringify(harness.xwayland))
            x.name = "<b>Xwayland</b>"
            // A holder still marked awake (read as the card went down) is dimmed too.
            const late = { pid: 3120, name: "firefox", count: 1, awake: true, follower: false,
                           note: "its toolkit loaded NVIDIA’s EGL library" }
            a.status.dgpu.holders = [late, x]
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status, watts: a.watts,
                                               gpuLog: a.gpuLog })
            const row = harness.section("gpu")
            compare(harness.el("holdersTitle", row).text, "Open on it, not keeping it awake")
            const items = harness.els(row, "holder")
            compare(items.length, 2)
            compare(harness.el("holderName", items[1]).text, "<b>Xwayland</b>")
            compare(harness.el("holderPid", items[1]).text, "pid 2210")
            compare(harness.el("holderNote", items[1]).text, "the desktop: holds the card but lets it sleep")
            compare(harness.el("holderNote", items[0]).text, "its toolkit loaded NVIDIA’s EGL library")
            for (const i of items) compare(i.opacity, 0.55)
            for (const t of harness.texts(row, []))
                compare(t.textFormat, Text.PlainText, t.text)
            // Awake: the title is "Holders" again.
            const g = harness.fixture("normal-gpu-awake")
            g.status.dgpu.holders = [g.status.dgpu.holders[1]]
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: g.status })
            compare(harness.el("holdersTitle", harness.section("gpu")).text, "Holders")
        }
        // Dynamic Boost outside Max, also while the card sleeps.
        function test_dynamic_boost_also_while_asleep() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            a.status.dgpu.powerd = true
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status, watts: a.watts,
                                               gpuLog: a.gpuLog })
            const fact = harness.el("boostFact", harness.section("gpu"))
            verify(fact.visible, "shown asleep")
            compare(fact.text, "on (nvidia-powerd)")
            const st = JSON.parse(JSON.stringify(a.status))
            st.mode = "max"
            view.status = st
            harness.settle()
            verify(!fact.visible, "in Max the switch's hint says it")
        }
        function test_holders_list_with_notes_pids_and_dimmed_display_only() {
            const f = harness.fixture("normal-gpu-awake")
            f.status.dgpu.holders[0].name = "<b>fire</b>fox"
            f.status.dgpu.holders[0].note = "<i>its toolkit</i> loaded EGL"
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], status: f.status })
            const row = harness.section("gpuHolder")
            const items = harness.els(row, "holder")
            compare(items.length, 2)
            compare(harness.el("holderName", items[0]).text, "<b>fire</b>fox")
            compare(harness.el("holderPid", items[0]).text, "pid 3120")
            compare(harness.el("holderNote", items[0]).text, "<i>its toolkit</i> loaded EGL")
            compare(items[0].opacity, 1)
            compare(harness.el("holderName", items[1]).text, "Xwayland")
            compare(harness.el("holderPid", items[1]).text, "pid 2210")
            verify(harness.el("holderNote", items[1]).text.indexOf("does not keep it awake") >= 0)
            compare(items[1].opacity, 0.55)
            for (const t of harness.texts(row, []))
                compare(t.textFormat, Text.PlainText, t.text)
            // Awake without keepers: the list is in the GPU body too.
            const g = harness.fixture("normal-gpu-awake")
            g.status.dgpu.holders = [g.status.dgpu.holders[1]]
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: g.status })
            compare(harness.els(harness.section("gpu"), "holder").length, 1)
        }
        function test_hour_marks_stay_clear_of_now() {
            const f = harness.fixture("normal-gpu-awake")
            // Since 07:30, now 17:00 (local): 16:00 would sit at f ~ 0.89.
            const now = new Date(); now.setHours(17, 0, 0, 0)
            const t = now.getTime() / 1000
            const since = t - 9.5 * 3600
            f.gpuLog.events = [{ t: since, awake: true, holders: [{ pid: 1, name: "firefox" }] }]
            f.gpuLog.now = t
            harness.show("normal-gpu-awake", { openSections: ["gpuHolder"], gpuLog: f.gpuLog })
            const lanes = harness.el("gpuLanes", harness.section("gpuHolder"))
            lanes.now = t
            harness.settle()
            const axis = harness.el("lanesAxis", lanes)
            const nowLbl = harness.el("markNow", lanes)
            const marks = harness.els(axis, "hourMark")
            verify(marks.length >= 1, "some marks stay")
            for (const m of marks) {
                verify(m.x >= 0, "inside the left edge")
                verify(m.x + m.width <= nowLbl.x, "clear of now: " + m.text)
            }
            verify(marks.map(function(m) { return m.text }).indexOf("16:00") < 0, "16:00 dropped")
        }
        function test_asleep_body_draws_no_live_segment_from_a_stale_log() {
            const f = harness.fixture("normal-gpu-awake")
            const a = harness.asleep(f)
            // The log's last event is still awake while the card reads asleep.
            a.gpuLog.events[a.gpuLog.events.length - 1] = f.gpuLog.events[f.gpuLog.events.length - 1]
            harness.show("normal-gpu-awake", { openSections: ["gpu"], status: a.status,
                         watts: a.watts, gpuLog: a.gpuLog })
            const segs = harness.els(harness.section("gpu"), "laneSeg")
            for (const s of segs) compare(s.opacity, 0.7, "no live segment: " + s.tipText)
            for (const s of segs) verify(s.tipText.indexOf("now") < 0, s.tipText)
        }

        // ── Settings page ────────────────────────────────────────────────────
        function test_settings_page() {
            harness.show("eco-ac", { settingsOpen: true, followProfile: true, kdeProfile: "power-saver" })
            const page = harness.el("settingsPage")
            verify(page.visible)
            const follow = harness.el("followToggle", page)
            verify(follow.on)
            verify(follow.hint.indexOf("KDE profile: power-saver  ·  following") >= 0)
            const sync = harness.el("syncToggle", page)
            verify(sync.enabled)
            mouseClick(harness.el("switch", sync))
            compare(syncSpy.signalArguments[0][0], true)
            view.followProfile = false
            verify(!sync.enabled, "the slider follows only while following")
            mouseClick(harness.el("switch", follow))
            compare(followSpy.signalArguments[0][0], true)
            view.canFollow = false
            verify(!follow.enabled)
            compare(follow.hint, "Needs Plasma's D-Bus QML module (newer Plasma 6)\nKDE profile: power-saver")
            mouseClick(harness.el("segment-eco", harness.el("middleSegments", page)))
            compare(middleSpy.signalArguments[0][0], "eco")
            mouseClick(harness.el("configureButton", page))
            compare(configureSpy.count, 1)
            mouseClick(harness.el("switch", harness.el("logToggle", page)))
            compare(logSpy.signalArguments[0][0], false)
            const labels = shownText(page)
            for (const want of ["Follow the KDE power profile", "Move the KDE slider too",
                                "Show watts", "Add the GPU's watts", "Battery care log",
                                "Middle click"])
                verify(labels.indexOf(want) >= 0, want)
            mouseClick(harness.el("backButton", page))
            verify(!view.settingsOpen)
        }

        // ── Every fixture: no warnings, plain text wherever data shows ───────
        function test_every_fixture_loads_clean() {
            for (const name of harness.fixtureNames) {
                harness.show(name, { openSections: Modes.SECTION_IDS.slice() })
                wait(0)
                const all = harness.texts(view, [])
                verify(all.length > 20, name)
                for (const t of all)
                    compare(t.textFormat, Text.PlainText, name + ": plain text: " + t.text)
            }
        }
        // The copy names no card model: only the status's own GPU name may.
        function test_the_copy_names_no_card_model() {
            for (const name of harness.fixtureNames) {
                const f = harness.show(name, { openSections: Modes.SECTION_IDS.slice() })
                wait(0)
                const card = (f.status.dgpu && f.status.dgpu.gpu && f.status.dgpu.gpu.name) || ""
                for (const t of harness.texts(view, [])) {
                    const rest = card ? t.text.split(card).join("") : t.text
                    verify(!/RTX|GeForce/.test(rest), name + ": " + t.text)
                }
            }
        }
    }
}
