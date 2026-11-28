// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// Under "Kept awake by ...": the Flatpak fix for the first holder it applies
// to, the overrides set earlier (with Undo), who woke the GPU today, and the
// readings.
ColumnLayout {
    id: body
    property var status: ({})
    property var liveGpu: null
    property var log: null
    property real now: 0
    property bool busy: false
    property var pal: ({})
    signal gpuFixRequested(string action, string appId)

    readonly property var st: status || ({})
    // The first holder that keeps it awake and can be fixed; native apps have none.
    readonly property var fixHolder: {
        const ks = Modes.keepers((st.dgpu || ({})).holders)
        for (const h of ks) if (Modes.flatpakFixable(h)) return h
        return null
    }

    spacing: Kirigami.Units.largeSpacing
    Layout.fillWidth: true

    FlatpakFix {
        holder: body.fixHolder
        busy: body.busy
        onFixRequested: function(action, appId) { body.gpuFixRequested(action, appId) }
    }
    EglOverrides {
        ids: Modes.eglOverrides(body.st.dgpu, body.fixHolder ? body.fixHolder.app : "")
        busy: body.busy
        onUndoRequested: function(appId) { body.gpuFixRequested("undo", appId) }
    }
    GpuLanes {
        log: body.log
        now: body.now
        barColor: body.pal.gpu
    }
    GpuHolders { holders: (body.st.dgpu || ({})).holders }
    GpuReadings {
        status: body.status
        liveGpu: body.liveGpu
        awake: true
    }
}
