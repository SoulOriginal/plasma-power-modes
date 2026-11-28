// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// The GPU's facts, as rows. Awake: name, draw, clocks and temperature (amber
// from 85 °C), P-state, VRAM, what slows it, Dynamic Boost (outside Max), the
// share of the time since boot it slept, the Eco clock cap and the displays.
// Asleep: name, state, Dynamic Boost (outside Max), the sleep share, the cap
// and the displays. No reading is invented.
ColumnLayout {
    id: facts
    property var status: ({})
    property var liveGpu: null      // the sampler's fresh gpu record, or null
    property bool awake: true

    readonly property var st: status || ({})
    readonly property var dgpu: st.dgpu || ({})
    readonly property var card: dgpu.gpu || null
    // The sampler's reading is the fresher; the status's fills what it lacks.
    readonly property var g: liveGpu && liveGpu.state === "active" ? liveGpu : card
    readonly property bool hasPower: !!g && typeof g.power_w === "number"
    function has(v) { return typeof v === "number" }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    FactRow {
        visible: !!facts.card && !!facts.card.name
        label: "GPU"
        value: facts.card && facts.card.name ? String(facts.card.name) : ""
        valueItem.objectName: "nameFact"
    }
    FactRow {
        visible: !facts.awake
        label: "State"
        value: Modes.gpuStateText(facts.dgpu)
        valueItem.objectName: "stateFact"
    }
    FactRow {
        visible: facts.awake && facts.hasPower
        label: "Draw"
        value: !facts.hasPower ? "" : Math.round(facts.g.power_w) + " W"
               + (facts.has(facts.g.limit_w) ? " of " + Math.round(facts.g.limit_w) + " W" : "")
               + (facts.has(facts.g.util_pct) ? ", " + facts.g.util_pct + " % busy" : "")
        valueItem.objectName: "drawFact"
    }
    FactRow {
        visible: facts.awake && !!facts.g && facts.has(facts.g.gr_mhz)
        label: "Clocks"
        value: !facts.g ? "" : facts.g.gr_mhz + (facts.has(facts.g.mem_mhz) ? " / " + facts.g.mem_mhz : "")
               + " MHz" + (facts.has(facts.g.temp_c) ? ", " + facts.g.temp_c + " °C" : "")
        valueColor: Modes.gpuHot(facts.g) ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
        valueItem.objectName: "clocksFact"
    }
    FactRow {
        visible: facts.awake && !!facts.g && !!facts.g.pstate
        label: "P-state"
        value: facts.g && facts.g.pstate ? String(facts.g.pstate) : ""
        valueItem.objectName: "pstateFact"
    }
    FactRow {
        visible: facts.awake && !!facts.card && facts.has(facts.card.vram_used_mib)
                 && facts.has(facts.card.vram_total_mib)
        label: "VRAM"
        value: !facts.card ? "" : Math.round(facts.card.vram_used_mib / 102.4) / 10 + " / "
               + Math.round(facts.card.vram_total_mib / 1024) + " GiB"
        valueItem.objectName: "vramFact"
    }
    FactRow {
        visible: facts.awake && !!facts.g && (facts.g.reasons || []).length > 0
        label: "Slowed by"
        value: facts.g ? (facts.g.reasons || []).join(", ") : ""
        valueColor: Kirigami.Theme.neutralTextColor
        valueItem.objectName: "slowedFact"
    }
    FactRow {
        visible: facts.st.mode !== "max" && typeof facts.dgpu.powerd === "boolean"
        label: "Dynamic Boost"
        value: facts.dgpu.powerd ? "on (nvidia-powerd)" : "off"
        valueItem.objectName: "boostFact"
    }
    FactRow {
        visible: Modes.sleepShare(facts.dgpu) !== ""
        label: "Since boot"
        value: Modes.sleepShare(facts.dgpu)
        valueItem.objectName: "shareFact"
    }
    FactRow {
        visible: !!facts.dgpu.caps
        label: "Eco clock cap"
        value: Modes.gpuCapText(facts.dgpu.caps, facts.dgpu.runtime_status)
        valueItem.objectName: "capFact"
    }
    FactRow {
        label: "Displays"
        value: (facts.dgpu.displays || []).length
               ? facts.dgpu.displays.join(", ") + ", keeps it awake" : "None on the NVIDIA GPU"
        valueItem.objectName: "displaysFact"
    }
}
