// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// Under "GPU": the Flatpak overrides set earlier (with Undo), who woke it
// today, who has it open and its state. With `awake` (awake with nothing
// holding it) the same rows carry the live readings.
ColumnLayout {
    id: body
    property var status: ({})
    property var liveGpu: null
    property var log: null
    property real now: 0
    property bool awake: false
    property bool busy: false
    property var pal: ({})
    signal gpuFixRequested(string action, string appId)

    spacing: Kirigami.Units.largeSpacing
    Layout.fillWidth: true

    EglOverrides {
        ids: Modes.eglOverrides((body.status || ({})).dgpu)
        busy: body.busy
        onUndoRequested: function(appId) { body.gpuFixRequested("undo", appId) }
    }
    GpuLanes {
        log: body.log
        now: body.now
        cardAwake: body.awake
        barColor: body.pal.gpu
    }
    // Asleep: who has it open without keeping it awake (the desktop, a
    // display server), dimmed.
    GpuHolders {
        holders: (body.status.dgpu || ({})).holders
        asleep: !body.awake
    }
    GpuReadings {
        status: body.status
        liveGpu: body.liveGpu
        awake: body.awake
    }
}
