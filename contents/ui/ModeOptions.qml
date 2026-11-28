// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// What the current mode offers, under the tiles. Eco: the level and what it
// does. Max: the fans and what they do (or why Max is paused), a failed
// keep-alive, GPU Dynamic Boost with the keep-alive status, and when Max
// ends. Normal: why Max last ended, when it did.
ColumnLayout {
    id: opts
    property string mode: "normal"
    property var status: ({})
    property string level: "gentle"
    property int maxPct: 40
    property string fansMode: "auto"
    property bool gpuBoost: true
    property string gpuBoostError: ""
    property bool busy: false
    property real now: 0                // seconds; "N s ago" moves with each status
    signal levelRequested(string id)
    signal fansRequested(string id)
    signal gpuBoostRequested(bool on)

    readonly property var st: status || ({})
    readonly property var fans: st.fans || ({})
    readonly property var max: st.max || null
    readonly property bool paused: !!max && max.state === "paused"
    // Fans inside Max: what actually runs, not only the remembered choice.
    readonly property string fansShown: fans.full_speed_ok === false ? "auto"
        : (st.max ? st.max.fans : fansMode) || "auto"
    readonly property string keepAliveAgo: max && max.last_tick
        ? "keep-alive " + Math.max(0, Math.round(now - max.last_tick)) + " s ago" : ""
    readonly property string endedText: Modes.endedLine(st.max_last, now)
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9

    visible: mode !== "normal" || endedText !== ""
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    // ── Eco ──────────────────────────────────────────────────────────────────
    // Switching while Eco is on re-applies in one call; the helper reverts
    // the old level first so the recorded originals stay correct.
    Segments {
        objectName: "levelSegments"
        visible: opts.mode === "eco"
        options: [{ id: "gentle", text: "Gentle" }, { id: "deep", text: "Deep" },
                  { id: "deepest", text: "Deepest" }]
        current: opts.level
        enabled: !opts.busy
        onPicked: function(id) { opts.levelRequested(id) }
    }
    PC3.Label {
        objectName: "levelText"
        Layout.fillWidth: true
        visible: opts.mode === "eco"
        text: Modes.levelText(opts.level, opts.maxPct, opts.st.cpu_eco)
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: opts.captionSize
        color: Kirigami.Theme.disabledTextColor
    }

    // ── Max ──────────────────────────────────────────────────────────────────
    // A new choice restarts Max; leaving full speed starts with a pause
    // while the controller takes the fans back. The caption says what the
    // choice is about: its "Max" is the fans', not the mode's.
    PC3.Label {
        objectName: "fansCaption"
        visible: opts.mode === "max"
        text: "Fans"
        textFormat: Text.PlainText
        font.pointSize: opts.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    Segments {
        objectName: "fansSegments"
        visible: opts.mode === "max"
        options: [{ id: "auto", text: "Auto" }, { id: "max", text: "Max" },
                  { id: "boost", text: "Boost" }, { id: "early", text: "Early" }]
        current: opts.fansShown
        enabled: !opts.busy && opts.fans.available === true
        isEnabled: function(id) { return id === "auto" || opts.fans.full_speed_ok !== false }
        onPicked: function(id) { opts.fansRequested(id) }
    }
    // What the fans do; while paused, why Max is (and the fans' countdown).
    PC3.Label {
        objectName: "fansText"
        Layout.fillWidth: true
        visible: opts.mode === "max"
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: opts.captionSize
        color: opts.paused ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.disabledTextColor
        text: opts.paused ? Modes.maxLine(opts.st, opts.now)
            : opts.fans.full_speed_ok === false && opts.fans.full_speed_blocked
            ? "The firmware's own fan curve. Max, Boost and Early are off: "
              + opts.fans.full_speed_blocked + "."
            : opts.fansShown === "max"
            ? (opts.fans.auto_writable === true
               ? "Full speed while Max runs; automatic again as soon as Max "
                 + "ends, pauses or you switch."
               : "Full speed. Back to automatic about 2 minutes after Max ends "
                 + "or you switch.")
            : Modes.boostHint(opts.fansShown, opts.fans.auto_writable === true)
              || "The firmware's own fan curve."
    }
    PC3.Label {
        objectName: "keepAliveError"
        Layout.fillWidth: true
        visible: opts.mode === "max" && text !== ""
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: opts.captionSize
        color: Kirigami.Theme.negativeTextColor
        text: opts.max && opts.max.last_tick_ok === false && opts.max.last_error
              ? (opts.keepAliveAgo || "keep-alive") + ": " + opts.max.last_error : ""
    }
    ToggleRow {
        objectName: "boostToggle"
        Layout.topMargin: Kirigami.Units.smallSpacing
        visible: opts.mode === "max"
        text: "GPU Dynamic Boost"
        // Why Max runs without it, else whether nvidia-powerd runs; while
        // Max holds the profile, the keep-alive under it.
        hintError: opts.gpuBoostError !== ""
        hint: {
            if (opts.gpuBoostError !== "") return opts.gpuBoostError
            const boost = opts.st.gpu_boost ? "nvidia-powerd runs: the GPU may draw past its base limit"
                : (opts.st.dgpu || {}).powerd === true ? "nvidia-powerd already runs (not started by Max)"
                : "nvidia-powerd off: the GPU keeps its base power limit"
            if (!opts.max || opts.max.state !== "active") return boost
            return boost + "\n" + ["holding performance"].concat(
                opts.keepAliveAgo ? [opts.keepAliveAgo] : []).join(" · ")
        }
        on: opts.gpuBoost
        onToggled: function(want) { opts.gpuBoostRequested(want) }
    }
    PC3.Label {
        objectName: "maxEnds"
        Layout.fillWidth: true
        visible: opts.mode === "max"
        text: "Ends on logout, reboot, or if you switch the power profile."
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: opts.captionSize
        color: Kirigami.Theme.disabledTextColor
    }

    // ── Normal ───────────────────────────────────────────────────────────────
    PC3.Label {
        objectName: "endedLine"
        Layout.fillWidth: true
        visible: opts.mode === "normal" && text !== ""
        text: opts.endedText
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: opts.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
}
