// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// The popup, driven by properties alone: FullRepresentation binds them to
// root and its signals to root's functions; the tests load fixtures.
// Page 0: the header and the pinned power hero, then the scrolling area
// (mode tiles and options, sections) with the alert floating over its
// bottom, so the alert coming or going never moves a row. Page 1: Settings.
// Keys: 1 / 2 / 3 pick Eco / Normal / Max; Esc leaves the Settings page
// (on page 0 it is left to Plasma, which closes the popup).
FocusScope {
    id: view

    // ── Data ─────────────────────────────────────────────────────────────────
    property var status: ({})
    property var watts: null
    property var wattsRing: []
    property var gpuLog: null
    property var chargeHistory: null
    // When the last --deep status came (ms, Date.now()); -1: not tracked (the
    // tests, the preview), every status counts as this opening's.
    property real deepAt: -1
    property int chargeHours: 24
    // ── Actions ──────────────────────────────────────────────────────────────
    property bool busy: false
    property string pendingMode: ""
    property string lastTarget: ""      // the mode of the last switch, for "Try again"
    property string actionError: ""
    property string actionFrom: ""      // the mode the failed switch started from
    property bool actionPartial: false  // a step of it went through
    property string statusError: ""
    property var lastTest: null
    // ── Settings ─────────────────────────────────────────────────────────────
    property string level: "gentle"
    property int maxPct: 40
    property string fansMode: "auto"
    property bool gpuBoost: true
    property string gpuBoostError: ""
    property bool showWatts: false
    property bool wattsGpu: true
    property bool followProfile: false
    property bool syncProfile: false
    property bool canFollow: true
    property string kdeProfile: ""
    property string middleClick: "last"
    property var openSections: []
    property bool expanded: false
    property bool settingsOpen: false
    // How the Settings page was left: by key (Esc, Space on Back), the
    // settings button then gets the focus with its ring; by a click, without.
    property bool leftByKey: false
    // A stop level picked but not yet confirmed by the helper: the battery
    // block follows it at once; the real stop or a failed request clears it.
    property int pendingStop: 0

    signal modeRequested(string id)
    signal retryRequested()
    signal levelRequested(string id)
    signal fansRequested(string id)
    signal gpuBoostRequested(bool on)
    signal sectionToggled(string id)
    signal chargeLimitRequested(bool on, int stop)
    signal chargeLogRequested(bool on)
    signal chargeRangeRequested(int hours)
    signal wifiRequested(bool on)
    signal gpuFixRequested(string action, string appId)
    signal selfTestRequested()
    signal followRequested(bool on)
    signal syncRequested(bool on)
    signal showWattsRequested(bool on)
    signal wattsGpuRequested(bool on)
    signal middleClickRequested(string id)
    signal configureRequested()

    readonly property var pal: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)
    readonly property var st: status || ({})
    // Older helpers report no `mode`; fall back to the Eco flag they have.
    readonly property string mode: st.mode || (st.on === true ? "eco" : "normal")
    // Re-evaluated with every status and reading: often enough for "N s ago".
    readonly property real nowSec: { view.status; view.watts; return Date.now() / 1000 }
    readonly property var battery: st.battery || null
    readonly property var realStop: battery && battery.limit && typeof battery.limit.stop === "number"
                                    ? battery.limit.stop : null
    readonly property var careStop: pendingStop > 0 && realStop !== null ? pendingStop : realStop
    onRealStopChanged: pendingStop = 0
    onActionErrorChanged: if (actionError !== "") pendingStop = 0
    readonly property var alert: Modes.alertFor({
        actionError: actionError, statusError: statusError, pendingMode: lastTarget,
        from: actionFrom, partial: actionPartial, mode: mode, st: st })
    // The sampler's records of the last ten minutes and the latest fresh one,
    // as the hero reads them; the Limits and Heat sections draw from the same.
    readonly property var ring: showWatts ? Modes.ringWindow(wattsRing, nowSec, Modes.RING_SECS) : []
    readonly property var liveRec: showWatts && Modes.wattsFresh(watts, nowSec) ? watts : null
    readonly property var cpuW: liveRec && typeof liveRec.cpu_w === "number" ? liveRec.cpu_w : null
    readonly property var ringPl1: Modes.cpuScale(st.cpu, st.cpu_eco, 0).pl1
    readonly property var ringStats: Modes.ringStats(ring, ringPl1)
    readonly property var cpuScale: Modes.cpuScale(st.cpu, st.cpu_eco,
        ringStats ? ringStats.hi : (cpuW !== null ? cpuW : 0))
    readonly property var cpuCause: Modes.cpuCause(liveRec ? liveRec.cpu_limit : null, st,
        liveRec && typeof liveRec.temp_c === "number" ? liveRec.temp_c : st.pkg_temp_c)
    readonly property var throttleC: Modes.throttleAt(st)
    // The dGPU: who keeps it awake while it is, the sampler's fresh reading
    // of it (never polled for here), and what to show in its place.
    readonly property var dgpu: st.dgpu || ({})
    readonly property bool gpuPresent: dgpu.present === true
    // Opening on an old status (the last --deep one came before this opening,
    // and the GPU may have woken or slept since): until this opening's comes,
    // the sampler's fresh record, which reads the card's state every round
    // anyway, says where the GPU row goes. With neither, the sections wait
    // under a cover (sectionsCover), so no GPU row swaps in under the user's
    // eyes. Nothing here asks the GPU anything.
    property real openedAt: 0
    property bool coverTimedOut: false
    property int coverWaitMs: 2000      // the longest the sections wait
    readonly property bool deepFresh: deepAt < 0 || deepAt >= openedAt
    readonly property var samplerGpu: !deepFresh && liveRec && liveRec.gpu
                                      && typeof liveRec.gpu.state === "string" ? liveRec.gpu : null
    readonly property bool gpuLayoutKnown: !gpuPresent || deepFresh || statusError !== "" || coverTimedOut
                                           || (samplerGpu !== null && (!gpuBodyOpen || gpuBodyKnown))
    readonly property bool gpuAwake: gpuPresent && (samplerGpu ? samplerGpu.state === "active"
                                                                : dgpu.runtime_status === "active")
    // The GPU bodies' deep-only facts (who has the card open, the "Kept on
    // the Intel GPU" overrides, Dynamic Boost, the card's own reading) come
    // with --deep alone. Over a plain status, read while the popup was
    // closed, the bodies show the last --deep status's (deepGpu, kept across
    // openings), so this opening's moves no row in them. Those fit only if
    // they were read with the card asleep or awake as it is now; until then
    // an open GPU body waits under the cover too.
    property var deepGpu: null
    onStChanged: if (st.dgpu && st.dgpu.deep === true) deepGpu = st.dgpu
    readonly property var bodyStatus: Modes.withDeepGpu(st, deepGpu)
    readonly property bool gpuBodyOpen: gpuPresent && isOpen(gpuHeld ? "gpuHolder" : "gpu")
    readonly property bool gpuBodyKnown: deepFresh
        || (deepGpu !== null && (deepGpu.runtime_status === "active") === gpuAwake)
    readonly property var gpuKeepers: Modes.keepers(dgpu.holders)
    readonly property var liveGpu: liveRec && liveRec.gpu && liveRec.gpu.state === "active"
        ? liveRec.gpu : null
    readonly property var gpuW: liveGpu && typeof liveGpu.power_w === "number" ? liveGpu.power_w
        : dgpu.gpu && typeof dgpu.gpu.power_w === "number" ? dgpu.gpu.power_w : null
    readonly property string gpuWText: gpuW !== null ? Math.round(gpuW) + " W" : "Awake"
    readonly property bool gpuHeld: gpuAwake && (samplerGpu ? samplerGpu.held === true : gpuKeepers.length > 0)
    readonly property real padX: Kirigami.Units.largeSpacing * 2

    function isOpen(id) { return (openSections || []).indexOf(id) >= 0 }

    focus: true
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            if (!view.settingsOpen) return          // Plasma closes the popup
            view.leftByKey = true
            view.settingsOpen = false
            event.accepted = true
            return
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
        const m = Modes.modeForKey(event.text)
        if (m === null || view.settingsOpen || !tiles.allowed(m)) return
        event.accepted = true
        view.modeRequested(m)
    }
    onExpandedChanged: {
        if (expanded) {
            openedAt = Date.now()
            coverTimedOut = false
            return
        }
        settingsOpen = false
        pendingStop = 0                 // a pick never outlives the popup
    }
    Component.onCompleted: {
        if (expanded) openedAt = Date.now()
        if (st.dgpu && st.dgpu.deep === true) deepGpu = st.dgpu
    }
    // The --deep status may never come (a hung helper): the cover goes anyway.
    Timer {
        interval: view.coverWaitMs
        running: view.expanded && !view.gpuLayoutKnown
        onTriggered: view.coverTimedOut = true
    }
    // Back from Settings, the keyboard lands on the settings button (keys
    // 1 / 2 / 3 and Esc still reach this scope from there); closing the popup
    // moves nothing.
    onSettingsOpenChanged: {
        if (settingsOpen) settingsPage.focusBack()
        else if (expanded) header.focusSettings(leftByKey ? Qt.TabFocusReason : Qt.OtherFocusReason)
        else view.forceActiveFocus()
        leftByKey = false
    }

    StackLayout {
        id: stack
        objectName: "stack"
        anchors.fill: parent
        currentIndex: view.settingsOpen ? 1 : 0
        onCurrentIndexChanged: fade.restart()

        // ── Page 0 ───────────────────────────────────────────────────────────
        ColumnLayout {
            spacing: 0

            PopupHeader {
                id: header
                objectName: "header"
                Layout.fillWidth: true
                Layout.leftMargin: view.padX
                Layout.rightMargin: view.padX - Kirigami.Units.smallSpacing
                Layout.topMargin: Kirigami.Units.smallSpacing
                mode: view.mode
                level: Modes.levelLabel(view.st.level || view.level, view.st.cpu_eco).split(":")[0]
                paused: !!view.st.max && view.st.max.state === "paused"
                pauseReason: paused ? Modes.maxLine(view.st, view.nowSec) : ""
                working: view.busy && view.pendingMode === ""
                animate: view.expanded
                pal: view.pal
                onSettingsRequested: view.settingsOpen = true
            }

            PowerHero {
                objectName: "hero"
                Layout.fillWidth: true
                Layout.leftMargin: view.padX
                Layout.rightMargin: view.padX
                Layout.topMargin: Kirigami.Units.smallSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 1.5
                status: view.st
                watts: view.watts
                wattsRing: view.wattsRing
                showWatts: view.showWatts
                awake: view.gpuAwake
                now: view.nowSec
                pal: view.pal
                live: view.expanded && visible
                onShowWattsRequested: function(on) { view.showWattsRequested(on) }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Accordion {
                    id: accordion
                    objectName: "accordion"
                    anchors.fill: parent
                    // Room under the content for the alert floating over it.
                    bottomInset: alertBar.visible ? alertBar.height + alertBar.anchors.bottomMargin * 2 : 0

                    // Mode tiles and the mode's options.
                    ColumnLayout {
                        id: modeBlock
                        Layout.fillWidth: true
                        Layout.leftMargin: view.padX
                        Layout.rightMargin: view.padX
                        Layout.topMargin: Kirigami.Units.largeSpacing * 1.5
                        Layout.bottomMargin: Kirigami.Units.largeSpacing * 1.5
                        spacing: Kirigami.Units.largeSpacing

                        ModeTiles {
                            id: tiles
                            mode: view.mode
                            status: view.st
                            level: view.level
                            maxPct: view.maxPct
                            busy: view.busy
                            pendingMode: view.pendingMode
                            animate: view.expanded
                            pal: view.pal
                            onModeRequested: function(id) { view.modeRequested(id) }
                        }
                        ModeOptions {
                            objectName: "modeOptions"
                            mode: view.mode
                            status: view.st
                            level: view.level
                            maxPct: view.maxPct
                            fansMode: view.fansMode
                            gpuBoost: view.gpuBoost
                            gpuBoostError: view.gpuBoostError
                            busy: view.busy
                            now: view.nowSec
                            onLevelRequested: function(id) { view.levelRequested(id) }
                            onFansRequested: function(id) { view.fansRequested(id) }
                            onGpuBoostRequested: function(on) { view.gpuBoostRequested(on) }
                        }
                    }

                    // Who keeps the dGPU awake: first, GPU-tinted, only while it is awake and held.
                    SectionRow {
                        objectName: "section-gpuHolder"
                        sectionId: "gpuHolder"
                        visible: view.gpuHeld
                        iconName: "video-card"
                        tint: view.pal.gpu
                        // No names yet (the sampler knows it is held, the
                        // old status not by whom): the title still says it.
                        title: Modes.keptAwakeTitle(view.dgpu.holders) || "Kept awake"
                        value: view.gpuWText
                        sub: view.gpuKeepers.length
                             ? Modes.holderSub(view.gpuKeepers[0], view.gpuLog, view.nowSec, view.gpuW,
                                               view.battery ? view.battery.full_wh : null, view.st.on_ac === false)
                             : ""
                        subLines: 2
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        body: Component {
                            GpuHolderBody {
                                status: view.bodyStatus
                                liveGpu: view.liveGpu
                                log: view.gpuLog
                                now: view.nowSec
                                busy: view.busy
                                pal: view.pal
                                onGpuFixRequested: function(action, appId) { view.gpuFixRequested(action, appId) }
                            }
                        }
                    }

                    SectionRow {
                        objectName: "section-limits"
                        sectionId: "limits"
                        visible: view.st.cpu !== undefined && view.st.cpu !== null
                        iconName: "cpu"
                        title: "Limits"
                        value: Modes.limitsValue(view.st)
                        sub: Modes.limitsSub(view.ringStats, view.ringPl1, view.cpuCause.text, view.showWatts)
                        subLines: 2
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        header: Component {
                            BulletMeter {
                                objectName: "meter"
                                from: 0
                                to: view.cpuScale.max
                                value: view.cpuW
                                fillColor: view.pal.cpu
                                zones: {
                                    const s = view.cpuScale
                                    if (s.pl1 === null)
                                        return [{ from: 0, to: s.max, color: Qt.alpha(view.pal.cpu, 0.07) }]
                                    const out = [{ from: 0, to: s.pl1, color: Qt.alpha(view.pal.cpu, 0.16) }]
                                    if (s.pl1 < s.pl2)
                                        out.push({ from: s.pl1, to: s.pl2, color: Qt.alpha(view.pal.cpu, 0.07) })
                                    return out
                                }
                                ticks: view.cpuScale.pl1 !== null && view.cpuScale.pl1 < view.cpuScale.pl2
                                       ? [view.cpuScale.pl1] : []
                                range: view.ringStats ? [view.ringStats.lo, view.ringStats.hi] : null
                                dotted: view.cpuW === null && view.ringStats === null
                            }
                        }
                        body: Component {
                            LimitsBody {
                                status: view.st
                                ring: view.ring
                                showWatts: view.showWatts
                                now: view.nowSec
                                live: view.expanded
                                pal: view.pal
                            }
                        }
                    }

                    SectionRow {
                        objectName: "section-heat"
                        sectionId: "heat"
                        // Not on the fans' rpm: the plain status (popup closed) has none.
                        visible: typeof view.st.pkg_temp_c === "number"
                                 || (view.st.fans || {}).available === true
                        iconName: "temperature-normal"
                        title: "Heat and fans"
                        value: typeof view.st.pkg_temp_c === "number" ? view.st.pkg_temp_c + " °C" : ""
                        sub: Modes.heatSub(view.st)
                        subLines: Modes.heatSubLines(view.st)
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        header: Component {
                            BulletMeter {
                                objectName: "meter"
                                from: 30
                                to: 105
                                value: typeof view.st.pkg_temp_c === "number" ? view.st.pkg_temp_c : null
                                dotted: typeof view.st.pkg_temp_c !== "number"
                                fillColor: {
                                    const sev = Modes.heatSeverity(view.st.pkg_temp_c,
                                        view.st.cpu ? view.st.cpu.tjmax_c : null)
                                    return sev === "negative" ? Kirigami.Theme.negativeTextColor
                                         : sev === "warning" ? Kirigami.Theme.neutralTextColor
                                         : Kirigami.Theme.textColor
                                }
                                ticks: typeof view.throttleC === "number" ? [view.throttleC] : []
                            }
                        }
                        body: Component {
                            HeatBody {
                                status: view.st
                                ring: view.ring
                                now: view.nowSec
                                live: view.expanded
                                pal: view.pal
                            }
                        }
                    }

                    // Asleep; or awake with nothing holding it (the holder row has
                    // no keepers then).
                    SectionRow {
                        objectName: "section-gpu"
                        sectionId: "gpu"
                        visible: view.gpuPresent && !view.gpuHeld
                        iconName: "video-card"
                        title: "GPU"
                        value: view.gpuAwake ? view.gpuWText : "Asleep"
                        sub: view.gpuAwake
                             ? (view.dgpu.deep !== true ? "Awake."
                                : view.dgpu.holders_complete
                                  ? "Nothing has a context on it, so it should power down in a few "
                                    + "seconds; a system process that only keeps it open would not show here."
                                  : "No process of yours holds it; it should power down shortly "
                                    + "(system processes are not visible here).")
                             : Modes.gpuAsleepSub(view.gpuLog, view.nowSec)
                        subLines: 2
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        body: Component {
                            GpuAsleepBody {
                                status: view.bodyStatus
                                liveGpu: view.liveGpu
                                log: view.gpuLog
                                now: view.nowSec
                                awake: view.gpuAwake
                                busy: view.busy
                                pal: view.pal
                                onGpuFixRequested: function(action, appId) { view.gpuFixRequested(action, appId) }
                            }
                        }
                    }

                    SectionRow {
                        objectName: "section-battery"
                        sectionId: "battery"
                        visible: view.battery !== null
                        iconName: "battery-good"
                        title: "Battery"
                        value: view.battery && typeof view.battery.capacity === "number"
                               ? view.battery.capacity + " %" : ""
                        sub: Modes.batterySub(view.battery)
                        subLines: 2
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        header: Component {
                            BulletMeter {
                                objectName: "meter"
                                readonly property bool hasCap: !!view.battery
                                                               && typeof view.battery.capacity === "number"
                                from: 0
                                to: 100
                                value: hasCap ? view.battery.capacity : null
                                dotted: !hasCap
                                // Held: the accent; charging and on battery: their
                                // series colours (the neutral held grey would
                                // vanish on its own track).
                                readonly property string batState: Modes.batteryState(view.battery)
                                fillColor: batState === "held" ? Kirigami.Theme.highlightColor : view.pal[batState]
                                // The track to 100 %, the care band over it.
                                zones: {
                                    const out = [{ from: 0, to: 100, color: Qt.alpha(fillColor, 0.16) }]
                                    if (view.careStop !== null)
                                        out.push({ from: view.careStop - 5, to: view.careStop,
                                                   color: Qt.alpha(fillColor, 0.30) })
                                    return out
                                }
                                ticks: view.careStop !== null ? [view.careStop] : []
                            }
                        }
                        body: Component {
                            BatteryBody {
                                battery: view.battery
                                status: view.st
                                history: view.chargeHistory
                                hours: view.chargeHours
                                stop: view.careStop
                                busy: view.busy
                                live: view.expanded
                                pal: view.pal
                                onCareRequested: function(on) {
                                    view.chargeLimitRequested(on, (view.battery && view.battery.limit_stop) || 80)
                                }
                                onStopPicked: function(stop) {
                                    if (stop === view.careStop) return
                                    view.pendingStop = stop
                                    view.chargeLimitRequested(true, stop)
                                }
                                onLogRequested: function(on) { view.chargeLogRequested(on) }
                                onRangeRequested: function(hours) { view.chargeRangeRequested(hours) }
                            }
                        }
                    }

                    SectionRow {
                        objectName: "section-eco"
                        sectionId: "eco"
                        visible: view.mode === "eco"
                        iconName: "view-list-details"
                        title: "Eco changes"
                        value: Modes.ecoChangesValue(view.st)
                        open: view.isOpen(sectionId)
                        onToggleRequested: view.sectionToggled(sectionId)
                        body: Component {
                            EcoChangesBody {
                                status: view.st
                                lastTest: view.lastTest
                                busy: view.busy
                                onSelfTestRequested: view.selfTestRequested()
                            }
                        }
                    }

                    WifiRow {
                        objectName: "wifiRow"
                        wifi: view.st.wifi || null
                        busy: view.busy
                        onWifiRequested: function(on) { view.wifiRequested(on) }
                    }

                    Item { implicitHeight: Kirigami.Units.largeSpacing }
                }

                // The sections while the GPU's row is not known (see
                // gpuLayoutKnown): from under the mode options down, opaque,
                // taking every click. It is there from the first frame and
                // fades out once the layout is known.
                Rectangle {
                    id: cover
                    objectName: "sectionsCover"
                    z: 1
                    x: 0
                    y: Math.max(0, Math.min(parent.height,
                                            modeBlock.y + modeBlock.height - accordion.flickable.contentY))
                    width: parent.width
                    height: parent.height - y
                    color: Kirigami.Theme.backgroundColor
                    visible: !view.gpuLayoutKnown || coverFade.running
                    Connections {
                        target: view
                        function onGpuLayoutKnownChanged() {
                            if (view.gpuLayoutKnown && view.expanded) {
                                coverFade.restart()
                            } else {
                                coverFade.stop()
                                cover.opacity = 1
                            }
                        }
                    }
                    NumberAnimation {
                        id: coverFade
                        target: cover
                        property: "opacity"
                        from: 1
                        to: 0
                        duration: Kirigami.Units.shortDuration
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !view.gpuLayoutKnown
                        acceptedButtons: Qt.AllButtons
                        hoverEnabled: true
                        onWheel: function(wheel) { wheel.accepted = true }
                    }
                }

                // Over the bottom of the scrolling area, inside the popup's
                // margins; the sticky header at the top is not affected.
                AlertBar {
                    id: alertBar
                    objectName: "alertBar"
                    z: 2
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: view.padX
                    anchors.rightMargin: view.padX
                    anchors.bottomMargin: Kirigami.Units.largeSpacing
                    alert: view.alert
                    onRetryRequested: view.retryRequested()
                }
            }
        }

        // ── Page 1 ───────────────────────────────────────────────────────────
        SettingsPage {
            id: settingsPage
            objectName: "settingsPage"
            followProfile: view.followProfile
            syncProfile: view.syncProfile
            canFollow: view.canFollow
            profile: view.kdeProfile || view.st.ppd_profile || ""
            showWatts: view.showWatts
            wattsGpu: view.wattsGpu
            hasBattery: view.battery !== null
            careOn: !!(view.battery && view.battery.limit)
            chargeLog: !!(view.battery && view.battery.limit_log)
            middleClick: view.middleClick
            busy: view.busy
            onBackRequested: function(byKey) {
                view.leftByKey = byKey
                view.settingsOpen = false
            }
            onFollowRequested: function(on) { view.followRequested(on) }
            onSyncRequested: function(on) { view.syncRequested(on) }
            onShowWattsRequested: function(on) { view.showWattsRequested(on) }
            onWattsGpuRequested: function(on) { view.wattsGpuRequested(on) }
            onChargeLogRequested: function(on) { view.chargeLogRequested(on) }
            onMiddleClickRequested: function(id) { view.middleClickRequested(id) }
            onConfigureRequested: view.configureRequested()
        }
    }

    NumberAnimation {
        id: fade
        target: stack
        property: "opacity"
        from: 0
        to: 1
        duration: Kirigami.Units.shortDuration
    }
}
