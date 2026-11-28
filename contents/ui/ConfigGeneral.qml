// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

Kirigami.FormLayout {
    id: page

    property alias cfg_level: levelGroup.value
    property alias cfg_maxPct: maxPctSpin.value
    property alias cfg_pollSeconds: pollSpin.value
    property alias cfg_fansMode: fansGroup.value
    property alias cfg_middleClick: middleGroup.value
    // Internal (remembered by the widget itself); declared so the config
    // dialog has somewhere to put it.
    property string cfg_lastMode
    property string cfg_cpuEco
    property string cfg_openSections
    property int cfg_chargeRange
    // Legacy, replaced by fansMode: it still decides until a fan mode is
    // picked (main.qml), and the dialog needs somewhere to put it.
    property bool cfg_fansMax
    property alias cfg_showWatts: showWattsBox.checked
    property alias cfg_wattsSeconds: wattsSpin.value
    property alias cfg_wattsGpu: wattsGpuBox.checked
    property alias cfg_followProfile: followBox.checked
    property alias cfg_syncProfile: syncBox.checked
    property alias cfg_gpuBoost: gpuBoostBox.checked
    // Plasma also hands every key's default (cfg_<key>Default): a home for
    // each, so opening the dialog warns about nothing.
    property string cfg_levelDefault
    property int cfg_maxPctDefault
    property int cfg_pollSecondsDefault
    property string cfg_fansModeDefault
    property bool cfg_fansMaxDefault
    property string cfg_middleClickDefault
    property string cfg_lastModeDefault
    property bool cfg_showWattsDefault
    property int cfg_wattsSecondsDefault
    property bool cfg_wattsGpuDefault
    property bool cfg_followProfileDefault
    property bool cfg_syncProfileDefault
    property string cfg_cpuEcoDefault
    property bool cfg_gpuBoostDefault
    property string cfg_openSectionsDefault
    property int cfg_chargeRangeDefault

    // The fan mode the widget runs with, as main.qml works it out.
    readonly property string fansShown: fansGroup.value || (cfg_fansMax ? "max" : "auto")

    QtObject {
        id: middleGroup
        property string value: "last"
    }

    QtObject {
        id: fansGroup
        property string value: ""
    }

    QtObject {
        id: levelGroup
        property string value: "gentle"
    }

    ColumnLayout {
        Kirigami.FormData.label: "Tuning level"
        spacing: Kirigami.Units.smallSpacing

        Repeater {
            model: ["gentle", "deep", "deepest"].map(function(id) {
                return { id: id, text: Modes.levelLabel(id, page.cfg_cpuEco) }
            })
            delegate: ColumnLayout {
                required property var modelData
                spacing: 0
                RadioButton {
                    text: modelData.text
                    checked: levelGroup.value === modelData.id
                    onToggled: if (checked) levelGroup.value = modelData.id
                }
                Label {
                    Layout.leftMargin: Kirigami.Units.gridUnit
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 20
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    text: Modes.levelText(modelData.id, maxPctSpin.value, page.cfg_cpuEco)
                }
            }
        }
    }

    CheckBox {
        id: followBox
        Kirigami.FormData.label: "KDE profile:"
        text: "Follow the Power Profile slider"
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "Power Save turns Eco on, Balanced goes back to Normal, " +
              "Performance starts Max. The widget reacts to the daemon's " +
              "change signal, so this costs nothing while the profile stays put."
    }

    CheckBox {
        id: syncBox
        enabled: followBox.checked
        text: "Set the slider from the widget too (two-way)"
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "Picking Eco here moves the slider to Power Save, Normal to " +
              "Balanced. Max needs nothing: it holds Performance itself, and " +
              "when it ends the slider is where Normal or Eco put it."
    }

    Item { Kirigami.FormData.isSection: true }

    SpinBox {
        id: maxPctSpin
        Kirigami.FormData.label: "Deep ceiling:"
        // intel_pstate will not go below its min_perf_pct (16 here).
        from: 20
        to: 100
        stepSize: 5
        enabled: levelGroup.value !== "gentle"
        textFromValue: function(v) { return v + " %" }
        valueFromText: function(t) { return parseInt(t) }
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: Modes.ceilingHint(page.cfg_cpuEco)
    }

    SpinBox {
        id: pollSpin
        Kirigami.FormData.label: "Refresh while open:"
        from: 2
        to: 120
        stepSize: 1
        textFromValue: function(v) { return v + " s" }
        valueFromText: function(t) { return parseInt(t) }
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "Collapsed in the panel the widget runs nothing, unless Max " +
              "is on (one small file read every 30 s) or watts are shown " +
              "(one small file read per watts refresh). This interval " +
              "applies only while the popup is open. GPU power draw is read " +
              "only then too, since querying nvidia-smi wakes the discrete GPU."
    }

    Item { Kirigami.FormData.isSection: true }

    ColumnLayout {
        Kirigami.FormData.label: "Fans in Max:"
        spacing: Kirigami.Units.smallSpacing

        RadioButton {
            text: "Auto: the firmware's own fan curve"
            checked: page.fansShown === "auto"
            onToggled: if (checked) fansGroup.value = "auto"
        }
        RadioButton {
            text: "Max: full speed while Max runs"
            checked: page.fansShown === "max"
            onToggled: if (checked) fansGroup.value = "max"
        }
        RadioButton {
            text: "Boost: full speed from 85 °C until 3 minutes at or below 65 °C"
            checked: page.fansShown === "boost"
            onToggled: if (checked) fansGroup.value = "boost"
        }
        RadioButton {
            text: "Early: full speed from 75 °C until 3 minutes at or below 60 °C, for long heavy jobs"
            checked: page.fansShown === "early"
            onToggled: if (checked) fansGroup.value = "early"
        }
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "Max holds the performance profile for this session only and " +
              "re-sends it every 30 s so the laptop's controller keeps the " +
              "full power limits. It ends on logout, reboot, or when you pick " +
              "a power profile by hand, and pauses on battery. On the OMEN 16 " +
              "the controller hands fans at full speed back to automatic only " +
              "after about 2 minutes without Max, so leaving full speed takes " +
              "that long and a switch to Auto or Boost starts with a pause; on " +
              "the OMEN 17 (and other boards outside hp-wmi's Victus-S table) " +
              "automatic is written back at once."
    }

    CheckBox {
        id: gpuBoostBox
        Kirigami.FormData.label: "GPU in Max:"
        text: "Dynamic Boost (nvidia-powerd)"
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "Starts NVIDIA's power daemon for as long as Max runs, unless " +
              "it runs already. On the laptop it was tested on, the GPU's limit " +
              "went from 80 W to about 130 W in the performance profile."
    }

    ColumnLayout {
        Kirigami.FormData.label: "Middle click:"
        spacing: Kirigami.Units.smallSpacing

        RadioButton {
            text: "Toggle the last used mode"
            checked: middleGroup.value === "last"
            onToggled: if (checked) middleGroup.value = "last"
        }
        RadioButton {
            text: "Toggle Max"
            checked: middleGroup.value === "max"
            onToggled: if (checked) middleGroup.value = "max"
        }
        RadioButton {
            text: "Toggle Eco"
            checked: middleGroup.value === "eco"
            onToggled: if (checked) middleGroup.value = "eco"
        }
    }

    Item { Kirigami.FormData.isSection: true }

    CheckBox {
        id: showWattsBox
        objectName: "showWattsBox"
        Kirigami.FormData.label: "Watts:"
        text: "Show watts"
    }

    CheckBox {
        id: wattsGpuBox
        text: "Add the GPU's power while something keeps it busy"
        enabled: showWattsBox.checked
    }

    SpinBox {
        id: wattsSpin
        Kirigami.FormData.label: "Watts refresh:"
        from: 1
        to: 30
        stepSize: 1
        enabled: showWattsBox.checked
        textFromValue: function(v) { return v + " s" }
        valueFromText: function(t) { return parseInt(t) }
    }

    Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.WordWrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: "The CPU energy counter is readable by root only, so a small " +
              "root sampler runs while this is on and publishes one averaged " +
              "reading per interval, plus what limits the CPU right now; the " +
              "widget reads that file. Off means nothing runs. The figure is " +
              "the CPU package, not the whole laptop; on battery the popup " +
              "also shows the laptop's total draw. The GPU's draw is read only " +
              "while another program keeps it awake anyway (\"21·19W\"): " +
              "asking an idle GPU every few seconds would stop it from ever " +
              "powering down."
    }
}
