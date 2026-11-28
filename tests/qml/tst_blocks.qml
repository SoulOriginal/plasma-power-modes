// SPDX-License-Identifier: GPL-2.0-or-later
// The popup's building blocks, loaded on their own with fixture values: the
// meter's fill, the chart's repaint discipline, the section row, the moved
// Segments / ToggleRow, the mode glyph, and plain text wherever data shows.
pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../contents/ui"
import "../../contents/ui/modes.js" as Modes

Item {
    id: harness
    width: 480
    height: 720

    readonly property var pal: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)

    // Ten minutes of sampler records, every 3 s, ending at `now`; the GPU
    // sleeps through the middle third (no reading: a gap in its line).
    function ring(now, shift) {
        const out = []
        for (let i = 0; i < 200; i++) {
            out.push({
                at: now - 597 + i * 3,
                cpu_w: 8 + (i + shift) % 17,
                gpu: i > 66 && i < 133 ? { state: "suspended" } : { state: "active", power_w: 7 }
            })
        }
        return out
    }
    function chartSeries(r) {
        return [{ points: Modes.ringSeries(r, "cpu"), color: harness.pal.cpu, area: true },
                { points: Modes.ringSeries(r, "gpu"), color: harness.pal.gpu, area: false }]
    }

    BulletMeter {
        id: meter
        width: 200
        from: 0
        to: 100
        value: 25
        fillColor: harness.pal.cpu
        zones: [{ from: 0, to: 55, color: Qt.alpha(harness.pal.cpu, 0.16) },
                { from: 55, to: 100, color: Qt.alpha(harness.pal.cpu, 0.07) }]
        ticks: [55]
        peak: 80
        peakText: "Peak in the last 10 min: 80 W"
        range: [6, 80]
    }

    TimeChart {
        id: chart
        y: 40
        width: 420
        height: 84
        spanSec: 600
        now: 100000
        yMax: 40
        threshold: ({ value: 25, label: "PL1 25 W" })
        unit: "W"
        live: false
        series: harness.chartSeries(harness.ring(100000, 0))
        tooltipFor: function(t) { return "at " + Math.round(t) }
    }

    SectionRow {
        id: section
        y: 140
        width: 420
        sectionId: "limits"
        iconName: "cpu"
        title: "Limits"
        value: "PL1 25 W"
        sub: "At its 25 W sustained limit."
        header: Component { BulletMeter { to: 35; value: 25; fillColor: harness.pal.cpu } }
        body: Component { Rectangle { implicitHeight: 120; color: "transparent" } }
    }
    SignalSpy { id: toggleSpy; target: section; signalName: "toggleRequested" }

    Segments {
        id: seg
        y: 420
        width: 300
        options: [{ id: "gentle", text: "Gentle" }, { id: "deep", text: "Deep" },
                  { id: "deepest", text: "Deepest" }]
        current: "gentle"
        isEnabled: function(id) { return id !== "deepest" }
    }
    SignalSpy { id: pickSpy; target: seg; signalName: "picked" }

    ToggleRow {
        id: toggle
        y: 480
        width: 300
        text: "GPU Dynamic Boost"
        hint: "keep-alive 12 s ago"
        on: false
    }
    SignalSpy { id: toggledSpy; target: toggle; signalName: "toggled" }

    ModeGlyph { id: glyph; y: 540; width: 32; height: 32; mode: "eco" }

    // Something to change so the window paints a frame.
    Rectangle { id: ticker; y: 600; width: 2; height: 2 }
    function frame() {
        ticker.color = Qt.rgba(Math.random(), 0, 0, 1)
        tc.waitForRendering(ticker)
    }

    // Every Text showing something under `item` (visual children, loaded
    // items included).
    function texts(item, out) {
        if (item.textFormat !== undefined && typeof item.text === "string" && item.text !== "")
            out.push(item)
        for (let i = 0; i < item.children.length; i++) texts(item.children[i], out)
        return out
    }

    TestCase {
        id: tc
        name: "Blocks"
        when: windowShown

        function init() {
            failOnWarning(/.?/)
        }
        function cleanup() {
            meter.value = 25
            meter.dotted = false
            section.open = false
            chart.live = false
            toggleSpy.clear(); pickSpy.clear(); toggledSpy.clear()
        }

        // ── BulletMeter ──────────────────────────────────────────────────────
        function test_meter_fill_width() {
            const fill = findChild(meter, "fill")
            verify(fill)
            compare(meter.height, 24)
            meter.value = 25
            verify(fill.visible)
            compare(fill.width, 25 / 100 * meter.width)
            meter.value = 100
            compare(fill.width, meter.width)
            meter.value = 130               // past `to`: clamps at the end
            compare(fill.width, meter.width)
            meter.value = -4
            compare(fill.width, 0)
            compare(fill.height, meter.barHeight)
            compare(meter.barHeight, 6, "6 px, as the mockup's meters")
            compare(meter.implicitHeight, 24, "the row keeps its height")
        }
        function test_meter_null_value_has_no_fill() {
            meter.value = null
            verify(!findChild(meter, "fill").visible)
        }
        function test_meter_dotted_has_no_fill() {
            meter.dotted = true
            meter.value = 40
            verify(!findChild(meter, "fill").visible)
            const dots = findChild(meter, "dots")
            verify(dots && dots.visible && dots.count > 10)
            verify(!findChild(meter, "zones").visible)
        }
        function test_meter_tick_and_peak() {
            const tick = findChild(meter, "tick")
            verify(tick)
            compare(tick.x + tick.width / 2, 55 / 100 * meter.width)
            const tip = findChild(meter, "peakTip")
            verify(tip)
            compare(tip.text, "Peak in the last 10 min: 80 W")
            compare(tip.textFormat, Text.PlainText)
        }

        // ── TimeChart: Canvas work only while live ───────────────────────────
        function test_chart_repaints_only_while_live() {
            // A painted frame runs every pending paint (the Canvas paints
            // while polishing), so frames, not time, show what was asked.
            harness.frame(); harness.frame()
            const idle = chart.paintCount
            chart.series = harness.chartSeries(harness.ring(100003, 1))
            chart.now = 100003
            harness.frame()
            compare(chart.paintCount, idle, "no repaint while not live")

            chart.live = true
            harness.frame()
            verify(chart.paintCount > idle, "repaints once live")
            const shown = chart.paintCount
            chart.series = harness.chartSeries(harness.ring(100006, 2))
            harness.frame()
            verify(chart.paintCount > shown, "repaints on new data while live")

            chart.live = false
            harness.frame()
            const after = chart.paintCount
            chart.series = harness.chartSeries(harness.ring(100009, 3))
            harness.frame()
            compare(chart.paintCount, after, "stops again when not live")
        }

        // ── SectionRow ───────────────────────────────────────────────────────
        function test_section_keys_and_click_toggle() {
            const head = section.headerItem
            verify(head)
            compare(head.Accessible.role, Accessible.Button)
            head.forceActiveFocus()
            keyClick(Qt.Key_Space)
            keyClick(Qt.Key_Return)
            keyClick(Qt.Key_Enter)
            compare(toggleSpy.count, 3)
            mouseClick(head)
            compare(toggleSpy.count, 4)
            verify(!section.open, "the row asks; the owner opens it")
        }
        function test_section_body_loads_at_full_height_and_fades() {
            const headH = section.headerItem.height
            verify(!findChild(section, "body").item)
            section.open = true
            const body = findChild(section, "body")
            verify(body.item, "the body loads when open")
            // The height is final at once (never animated); only opacity and
            // a 6 px shift move.
            compare(section.implicitHeight, headH + section.bodyTop + 120 + section.bodyBottom)
            const fade = findChild(section, "fadeIn")
            verify(fade)
            for (let i = 0; i < fade.animations.length; i++)
                compare(fade.animations[i].duration, Kirigami.Units.longDuration)
            if (Kirigami.Units.longDuration > 0) {
                compare(body.opacity, 0)
                verify(fade.running)
            }
            fade.complete()
            compare(body.opacity, 1)
            compare(section.implicitHeight, headH + section.bodyTop + 120 + section.bodyBottom)
            section.open = false
            verify(!body.item)
            compare(section.implicitHeight, headH)
        }

        // ── Segments / ToggleRow (moved from FullRepresentation) ─────────────
        function test_segments_pick_and_stay_bound() {
            const deep = findChild(seg, "segment-deep")
            const deepest = findChild(seg, "segment-deepest")
            verify(deep && deepest)
            verify(!deepest.enabled, "isEnabled disables one option")
            mouseClick(deep)
            compare(pickSpy.count, 1)
            compare(pickSpy.signalArguments[0][0], "deep")
            verify(!deep.checked, "checked follows `current`, not the click")
            seg.current = "deep"
            verify(deep.checked)
            seg.enabled = false
            verify(!deep.enabled)
            seg.enabled = true
            seg.current = "gentle"
        }
        // Drawn like the mockup's segmented control: one rounded container
        // with a hairline border, flat segments of equal width inside it,
        // the selected one filled (dark) or lifted with a ring (light).
        function test_segments_look() {
            mouseMove(harness, 2, harness.height - 2)          // hover brightens a label
            const all = ["gentle", "deep", "deepest"].map(function(id) { return findChild(seg, "segment-" + id) })
            compare(seg.radius, 7)
            compare(seg.border.width, 1)
            verify(seg.color.a > 0 && seg.color.a < 0.2, "a slightly raised surface")
            for (const b of all) {
                compare(b.parent.parent, seg, "inside the one container")
                compare(b.width, all[0].width, "equal widths")
                compare(findChild(b, "segmentFill").radius, 5)
            }
            const span = all[2].mapToItem(seg, all[2].width, 0).x - all[0].mapToItem(seg, 0, 0).x
            verify(span >= seg.width - 8, "the segments fill the container")
            const sel = findChild(all[0], "segmentFill"), off = findChild(all[1], "segmentFill")
            compare(off.color.a, 0, "unselected segments are flat")
            compare(off.border.width, 0)
            if (seg.dark) {
                compare(Math.round(sel.color.a * 100), 13)
                compare(sel.border.width, 0)
            } else {
                verify(sel.color.a === 1, "the view background")
                compare(sel.border.width, 1, "a ring")
            }
            compare(findChild(all[0], "segmentLabel").color, Kirigami.Theme.textColor)
            compare(findChild(all[1], "segmentLabel").color, Kirigami.Theme.disabledTextColor)
            compare(findChild(all[0], "segmentLabel").textFormat, Text.PlainText)
            seg.current = "deep"
            compare(findChild(all[1], "segmentFill").border.width, seg.dark ? 0 : 1)
            compare(findChild(all[0], "segmentFill").color.a, 0)
            seg.current = "gentle"
        }
        function test_toggle_row_asks_and_stays_bound() {
            const sw = findChild(toggle, "switch")
            verify(sw)
            mouseClick(sw)
            compare(toggledSpy.count, 1)
            compare(toggledSpy.signalArguments[0][0], true)
            verify(!sw.checked, "checked follows `on`, not the click")
            toggle.on = true
            verify(sw.checked)
            toggle.on = false
        }

        // ── The mockup's pill switch ─────────────────────────────────────────
        // 36 × 20 track (accent on, faint ink off), a 16 px knob 2 px in
        // that slides 16 px; Space and Enter toggle; the accent ring only
        // with keyboard focus; disabled at 40 %; theme colours only.
        function test_pill_switch_look() {
            const sw = findChild(toggle, "switch")
            const track = findChild(sw, "switchTrack"), knob = findChild(sw, "switchKnob")
            verify(track && knob, "the pill switch's parts")
            compare(track.width, 36)
            compare(track.height, 20)
            compare(track.radius, 10)
            compare(knob.width, 16)
            compare(knob.height, 16)
            compare(knob.radius, 8)
            compare(knob.y, 2)
            tryCompare(knob, "x", 2)
            compare(knob.color, Kirigami.Theme.highlightedTextColor)
            mouseMove(harness, 2, 2)                    // not hovered
            tryVerify(function() { return !sw.hovered })
            compare(track.color, Qt.alpha(Kirigami.Theme.textColor, 0.17))
            toggle.on = true
            tryCompare(knob, "x", 18)
            compare(track.color, Kirigami.Theme.highlightColor)
            // Hover shows: the track changes while the pointer is over it.
            mouseMove(sw, sw.width / 2, sw.height / 2)
            tryVerify(function() { return sw.hovered })
            verify(!Qt.colorEqual(track.color, Kirigami.Theme.highlightColor), "hover")
            mouseMove(harness, 2, 2)
            toggle.on = false
            compare(sw.opacity, 1)
            toggle.enabled = false
            compare(sw.opacity, 0.4)
            mouseClick(sw)
            compare(toggledSpy.count, 0, "disabled: no toggle")
            toggle.enabled = true
            compare(sw.Accessible.name, "GPU Dynamic Boost")
        }
        function test_pill_switch_keys_and_focus_ring() {
            const sw = findChild(toggle, "switch")
            const ring = findChild(sw, "switchFocus")
            verify(ring)
            sw.forceActiveFocus(Qt.MouseFocusReason)
            verify(sw.activeFocus)
            verify(!ring.visible, "no ring for a click focus")
            harness.forceActiveFocus()
            sw.forceActiveFocus(Qt.TabFocusReason)
            verify(ring.visible, "the ring with keyboard focus")
            compare(ring.border.color, Kirigami.Theme.highlightColor)
            keyClick(Qt.Key_Space)
            compare(toggledSpy.count, 1)
            compare(toggledSpy.signalArguments[0][0], true)
            verify(!sw.checked, "checked follows `on`, not the key")
            keyClick(Qt.Key_Return)
            compare(toggledSpy.count, 2)
            compare(toggledSpy.signalArguments[1][0], true)
            keyClick(Qt.Key_Enter)
            compare(toggledSpy.count, 3)
            toggle.on = true
            keyClick(Qt.Key_Space)
            compare(toggledSpy.signalArguments[3][0], false)
            verify(sw.checked)
            toggle.on = false
            sw.focus = false
        }

        // ── ModeGlyph ────────────────────────────────────────────────────────
        function test_glyph_shape_per_mode() {
            for (const m of ["eco", "normal", "max"]) {
                glyph.mode = m
                for (const n of ["eco", "normal", "max"])
                    compare(findChild(glyph, "glyph-" + n).visible, n === m, m + " shows " + n)
            }
            compare(findChild(glyph, "glyph-max").scale, 32 / 24)
        }

        // ── TimeChart: the hover tip is a box inside the chart ──────────────
        // At the top of the plot, right of the cursor or flipped left of it
        // at the right edge, never outside the chart, and not over the axis.
        function test_timechart_tip_stays_inside() {
            const tip = findChild(chart, "tipBox")
            verify(tip, "an in-scene tip box")
            const inside = function() {
                const p = tip.mapToItem(chart, 0, 0)
                return p.x >= chart.x0 && p.y >= 0 && p.x + tip.width <= chart.width
                    && p.y + tip.height <= chart.y1
            }
            mouseMove(chart, chart.x0 + 2, chart.y0 + 10)
            tryVerify(function() { return tip.visible })
            verify(inside(), "left edge")
            compare(tip.y, chart.y0 + 4)
            compare(tip.x, chart.x0 + 2 + 10)
            mouseMove(chart, chart.width - 2, chart.y0 + 10)
            tryVerify(function() { return tip.visible && tip.x + tip.width <= chart.width - 11 })
            verify(inside(), "right edge, flipped")
            mouseMove(chart, chart.width / 2, chart.height - 2)
            tryVerify(function() { return !tip.visible }, 5000, "not over the axis labels")
            mouseMove(harness, 2, harness.height - 2)
        }

        // ── The config dialog: Plasma hands it every key of main.xml and
        // its default (cfg_<key>, cfg_<key>Default); each needs a property.
        function test_config_page_takes_every_key() {
            failOnWarning(/.?/)
            const xhr = new XMLHttpRequest()
            xhr.open("GET", Qt.resolvedUrl("../../contents/config/main.xml"), false)
            xhr.send()
            // Every key with its type and default, as Plasma reads them.
            const entries = {}
            const re = /<entry name="([A-Za-z]+)" type="([A-Za-z]+)">[\s\S]*?<default>([^<]*)<\/default>/g
            let m
            while ((m = re.exec(xhr.responseText)) !== null) entries[m[1]] = { type: m[2], def: m[3] }
            const keys = Object.keys(entries)
            verify(keys.indexOf("openSections") >= 0 && keys.indexOf("chargeRange") >= 0, keys)
            function typed(type, text) {
                if (type === "Int") return parseInt(text, 10)
                if (type === "Bool") return text === "true"
                return text
            }
            // A value other than the default for each key, of its type: the
            // test sees it arrive rather than the page's own initial value.
            const other = {
                level: "deep", maxPct: 55, pollSeconds: 7, fansMode: "boost", fansMax: true,
                middleClick: "eco", lastMode: "eco", showWatts: true, wattsSeconds: 5, wattsGpu: false,
                followProfile: true, syncProfile: true, cpuEco: "freq", gpuBoost: false,
                openSections: "heat,battery", chargeRange: 168 }
            const props = {}
            for (const k of keys) {
                const e = entries[k]
                verify(k in other, "a test value for " + k)
                compare(typeof other[k], typeof typed(e.type, e.def), k + " is a " + e.type)
                verify(other[k] !== typed(e.type, e.def), k + ": not its default")
                props["cfg_" + k] = other[k]
                props["cfg_" + k + "Default"] = typed(e.type, e.def)
            }
            const page = Qt.createComponent("../../contents/ui/ConfigGeneral.qml")
            compare(page.status, Component.Ready, page.errorString())
            const o = page.createObject(harness, props)
            verify(o)
            for (const k in props) compare(o[k], props[k], "ConfigGeneral takes " + k)
            // The watts setting carries the one name it has everywhere.
            compare(findChild(o, "showWattsBox").text, "Show watts")
            o.destroy()
        }

        // ── Plain text wherever data shows ───────────────────────────────────
        function test_data_text_is_plain() {
            section.title = "<b>firefox</b>"
            section.value = "<i>7 W</i>"
            section.sub = "<a href='x'>sub</a>"
            section.open = true
            toggle.hint = "<b>hint</b>"
            const all = texts(section, []).concat(texts(chart, []), texts(toggle, []), texts(meter, []))
            verify(all.length >= 8)
            for (const t of all)
                compare(t.textFormat, Text.PlainText, "plain text: " + t.text)
            compare(findChild(chart, "tip").textFormat, Text.PlainText)
            section.title = "Limits"; section.value = "PL1 25 W"; section.sub = "At its 25 W sustained limit."
            toggle.hint = "keep-alive 12 s ago"
        }
    }
}
