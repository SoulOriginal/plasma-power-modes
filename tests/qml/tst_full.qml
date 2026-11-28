// SPDX-License-Identifier: GPL-2.0-or-later
// FullRepresentation with a stand-in for main.qml's `root` (the ids it binds
// to): what reaches the popup while it is collapsed, and on opening.
import QtQuick
import QtQuick.Layouts
import QtTest
import "../../contents/ui"

Item {
    id: root
    width: 460
    height: 830

    property var status: ({})
    property var watts: null
    property var wattsRing: []
    property var gpuLog: null
    property real deepAt: 0
    property var chargeHistory: null
    property int chargeHours: 24
    property bool busy: false
    property string pendingMode: ""
    property string lastTarget: ""
    property string actionError: ""
    property string actionFrom: ""
    property bool actionPartial: false
    property string statusError: ""
    property var lastTest: null
    property string level: "gentle"
    property int maxPct: 40
    property string fansMode: "auto"
    property bool gpuBoost: true
    property string gpuBoostError: ""
    property bool showWatts: true
    property bool wattsGpu: true
    property bool followProfile: false
    property bool syncProfile: false
    property bool canFollow: true
    property string kdeProfile: ""
    property string middleClick: "last"
    property var openSections: []
    property bool expanded: true

    FullRepresentation {
        id: full
        anchors.fill: parent
    }

    SignalSpy { id: nowSpy; signalName: "nowSecChanged" }

    TestCase {
        name: "Full"
        when: windowShown

        function init() { failOnWarning(/.?/) }
        function view() { return findChild(full, "popupView") }
        function rec(at, w) { return { cpu_w: w, battery_w: null, cpu_limit: [], gpu: null, at: at, interval: 3 } }

        // Plasma keeps the popup alive after the first opening: the 3 s
        // readings (and a status read while collapsed) must not re-evaluate
        // it then; it catches up the moment it opens.
        function test_readings_reach_the_popup_only_while_expanded() {
            const v = view()
            verify(v)
            const t = Date.now() / 1000
            root.expanded = true
            root.status = { mode: "eco", on: true }
            root.watts = rec(t, 10)
            root.wattsRing = [root.watts]
            compare(v.watts.cpu_w, 10)
            compare(v.mode, "eco")
            root.expanded = false
            nowSpy.target = v
            nowSpy.clear()
            for (let i = 1; i <= 3; i++) {
                root.watts = rec(t + 3 * i, 10 + i)
                root.wattsRing = root.wattsRing.concat([root.watts])
            }
            root.status = { mode: "max" }
            compare(v.watts.cpu_w, 10, "collapsed: the popup keeps what it had")
            compare(v.wattsRing.length, 1)
            compare(v.mode, "eco")
            compare(nowSpy.count, 0, "nothing re-evaluated")
            root.expanded = true
            compare(v.watts.cpu_w, 13, "caught up on opening")
            compare(v.wattsRing.length, 4)
            compare(v.mode, "max")
            root.watts = rec(t + 12, 20)
            compare(v.watts.cpu_w, 20, "and live again")
        }

        // The owner can drag the popup shorter than its preferred height;
        // the shortest it goes still holds the whole Settings page (it has
        // no scrolling of its own).
        function test_popup_can_be_made_shorter() {
            // Layout.minimumHeight also follows the screen (the offscreen
            // one is small), so the test reads the floor the owner gets.
            const minH = full.shortestHeight
            verify(minH < full.Layout.preferredHeight, "shorter than preferred: " + minH)
            verify(full.Layout.minimumHeight <= minH)
            const v = view()
            const page = findChild(v, "settingsPage")
            verify(page)
            verify(page.implicitHeight <= minH,
                   "Settings " + page.implicitHeight + " fits in " + minH)
        }
    }
}
