// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import "."

// The popup. Only this file knows `root` and `Plasmoid`: it binds the
// widget's state into PopupView and connects each of its requests to the
// root function that already does it. The preferred size (about 460 × 830)
// never follows the content, so opening a section never makes Plasma resize
// the dialog; the owner can drag it shorter, down to a height that still
// holds the whole Settings page, and Plasma keeps the size they chose.
// Plasma keeps this alive after the first opening: the status and the 3 s
// watts readings reach the popup only while it is expanded (the Bindings
// below), so nothing in it re-evaluates while it is collapsed; on opening it
// takes the latest at once.
Item {
    id: full

    Layout.preferredWidth: Kirigami.Units.gridUnit * 25.5
    Layout.minimumWidth: Kirigami.Units.gridUnit * 25.5
    // Header and watts take about 17.5 gridUnits, Settings about 24.
    readonly property real shortestHeight: Kirigami.Units.gridUnit * 24.5
    Layout.preferredHeight: Kirigami.Units.gridUnit * 46
    Layout.minimumHeight: Math.min(shortestHeight,
                                   Screen.desktopAvailableHeight - Kirigami.Units.gridUnit * 4)

    PopupView {
        id: view
        objectName: "popupView"
        anchors.fill: parent

        gpuLog: root.gpuLog
        deepAt: root.deepAt
        chargeHistory: root.chargeHistory
        chargeHours: root.chargeHours
        busy: root.busy
        pendingMode: root.pendingMode
        lastTarget: root.lastTarget
        actionError: root.actionError
        actionFrom: root.actionFrom
        actionPartial: root.actionPartial
        statusError: root.statusError
        lastTest: root.lastTest
        level: root.level
        maxPct: root.maxPct
        fansMode: root.fansMode
        gpuBoost: root.gpuBoost
        gpuBoostError: root.gpuBoostError
        showWatts: root.showWatts
        wattsGpu: root.wattsGpu
        followProfile: root.followProfile
        syncProfile: root.syncProfile
        canFollow: root.canFollow
        kdeProfile: root.kdeProfile
        middleClick: root.middleClick
        openSections: root.openSections
        expanded: root.expanded

        onModeRequested: function(id) { root.setMode(id) }
        onRetryRequested: if (root.lastTarget !== "") root.setMode(root.lastTarget)
        onLevelRequested: function(id) { root.setLevel(id) }
        onFansRequested: function(id) { root.setFans(id) }
        onGpuBoostRequested: function(on) { root.setGpuBoost(on) }
        onSectionToggled: function(id) { root.toggleSection(id) }
        onChargeLimitRequested: function(on, stop) { root.setChargeLimit(on, stop) }
        onChargeLogRequested: function(on) { root.setChargeLog(on) }
        onChargeRangeRequested: function(hours) { root.setChargeRange(hours) }
        onWifiRequested: function(on) { root.setWifiPowerSave(on) }
        onGpuFixRequested: function(action, appId) { root.setGpuFix(action, appId) }
        onSelfTestRequested: root.runSelfTest()
        onFollowRequested: function(on) { root.setFollowProfile(on) }
        onSyncRequested: function(on) { root.setSyncProfile(on) }
        onShowWattsRequested: function(on) { root.setShowWatts(on) }
        onWattsGpuRequested: function(on) { Plasmoid.configuration.wattsGpu = on }
        onMiddleClickRequested: function(id) { Plasmoid.configuration.middleClick = id }
        onConfigureRequested: Plasmoid.internalAction("configure").trigger()
    }

    Binding {
        target: view
        property: "status"
        value: root.status
        when: root.expanded
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: view
        property: "watts"
        value: root.watts
        when: root.expanded
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: view
        property: "wattsRing"
        value: root.wattsRing
        when: root.expanded
        restoreMode: Binding.RestoreNone
    }

    // Keys 1 / 2 / 3 and Esc need the popup's focus as soon as it opens.
    Connections {
        target: root
        function onExpandedChanged() { if (root.expanded) view.forceActiveFocus() }
    }
    Component.onCompleted: if (root.expanded) view.forceActiveFocus()
}
