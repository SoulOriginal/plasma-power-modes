// SPDX-License-Identifier: GPL-2.0-or-later
// The accordion must not jump. Opening keeps the clicked header where it was
// and the scroll position as it was (Δ 0), also when that opening first makes
// the scrollbar appear; a long body then scrolls into view just enough, never
// past its header, and the user (wheel, drag, closing the section) always
// stops that scroll; an open section's header sticks to the top; collapsing
// or removing a section clamps the scroll at once, without a rebound.
// Measured here, not assumed. "Nothing moves" is proven without waiting:
// only the reveal animation and the Flickable's own motion move contentY,
// so after wait(0) (which runs a reveal queued with Qt.callLater) both must
// be idle.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../contents/ui"

Item {
    id: harness
    width: 420
    height: 400

    // Six sections, body heights 50…900. The first body makes room to
    // scroll to 120 with section 3's header still in view; the 50 px body
    // under it shows the reveal that stops 8 px past the body, the 390 px
    // one the reveal that stops at its header.
    readonly property var bodies: [150, 50, 390, 900, 560, 730]

    ListModel { id: sections }

    Accordion {
        id: acc
        anchors.fill: parent
        Repeater {
            model: sections
            delegate: SectionRow {
                id: row
                required property string name
                required property int bodyHeight
                sectionId: name
                iconName: "cpu"
                title: "Section " + name
                value: bodyHeight + " px"
                sub: "A body of " + bodyHeight + " px."
                header: Component { BulletMeter { to: 100; value: 40 } }
                body: Component { Rectangle { implicitHeight: row.bodyHeight; color: "transparent" } }
                // The owner's answer, as the popup's open set does it.
                onToggleRequested: open = !open
            }
        }
    }

    // A fresh accordion whose third section is open from the start, as
    // Battery is by default.
    Component {
        id: openFromStart
        Accordion {
            width: 420
            height: 400
            Repeater {
                model: 6
                delegate: SectionRow {
                    required property int index
                    sectionId: String(index + 1)
                    title: "Section " + (index + 1)
                    sub: "A caption."
                    open: index === 2
                    body: Component { Rectangle { implicitHeight: 600; color: "transparent" } }
                }
            }
        }
    }

    // A tall accordion whose content fits until section 3 opens. Each header
    // slot gets taller as it gets narrower, like a caption that re-wraps, so
    // any change of the column's width moves every header below it.
    Component {
        id: fitsUntilOpened
        Accordion {
            width: 420
            height: 700
            Repeater {
                model: 4
                delegate: SectionRow {
                    required property int index
                    sectionId: String(index + 1)
                    title: "Section " + (index + 1)
                    sub: "A caption."
                    header: Component { Item { implicitHeight: 10000 / Math.max(1, width) } }
                    body: Component { Rectangle { implicitHeight: 600; color: "transparent" } }
                }
            }
        }
    }

    TestCase {
        id: tc
        name: "Accordion"
        when: windowShown

        readonly property Flickable flick: acc.flickable
        property Item column: null
        property Item sticky: null
        property QtObject revealAnim: null

        function initTestCase() {
            column = findChild(acc, "accordionColumn")
            sticky = findChild(acc, "stickyHeader")
            revealAnim = findChild(acc, "revealAnim")
            verify(column && sticky && revealAnim)
        }
        function init() {
            failOnWarning(/.?/)
            acc.bottomInset = 0
            sections.clear()
            for (let i = 0; i < harness.bodies.length; i++)
                sections.append({ name: String(i + 1), bodyHeight: harness.bodies[i] })
            column.ensurePolished()
            flick.contentY = 0
        }
        // A test may end with a reveal still due: finish it here, so the
        // next test starts still.
        function cleanup() {
            revealDone()
        }

        function sec(n) {
            for (let i = 0; i < column.children.length; i++)
                if (column.children[i].sectionId === String(n)) return column.children[i]
            return null
        }
        function headerY(s) { return s.headerItem.mapToItem(flick, 0, 0).y }
        function maxY() { return Math.max(0, flick.contentHeight - flick.height) }
        function still() { return !flick.flicking && !flick.moving }
        // Nothing is left to move contentY: no reveal queued or running, no
        // flick.
        function verifyStill(anim, f) {
            wait(0)
            verify(!(anim || revealAnim).running, "no reveal running")
            verify(!(f || flick).flicking && !(f || flick).moving, "no flick")
        }
        // Run the reveal queued after a body loaded (Qt.callLater) and jump
        // it to its end value.
        function revealDone() {
            wait(0)
            if (revealAnim.running) revealAnim.complete()
            verify(!revealAnim.running)
        }
        // Open sections as the owner would and let their reveals finish.
        function openAll(list) {
            for (const n of list) sec(n).open = true
            column.ensurePolished()
            revealDone()
        }
        function scrollTo(y) {
            flick.contentY = y
            column.ensurePolished()
        }
        // Open section 3 at contentY 120 and leave its reveal running.
        function startReveal() {
            scrollTo(120)
            const s = sec(3)
            s.open = true
            column.ensurePolished()
            wait(0)                          // the queued reveal starts
            verify(revealAnim.running, "the reveal runs")
            return s
        }

        // 1. Expanding touches neither the scroll position nor the header.
        function test_1_open_keeps_header_and_scroll() {
            openAll([1])
            scrollTo(120)
            compare(flick.contentY, 120)
            const s = sec(3)
            const y0 = headerY(s)
            verify(y0 >= 0 && y0 + s.headerItem.height <= flick.height, "header 3 in view: " + y0)
            s.open = true
            column.ensurePolished()          // the first frame with the body
            verify(findChild(s, "body").item)
            compare(flick.contentY, 120)
            compare(headerY(s) - y0, 0)      // Δ 0
        }
        // 1b. A body that fits: nothing moves at all.
        function test_1b_open_short_body_moves_nothing() {
            const s = sec(1)
            const y0 = headerY(s)
            mouseClick(s.headerItem)
            verify(s.open)
            verify(s.y + s.height <= flick.height, "body 1 fits")
            verifyStill()
            compare(flick.contentY, 0)
            compare(headerY(s) - y0, 0)
        }
        // 1c. Opening the section that first makes the content overflow: the
        // scrollbar appears, the column keeps its width, so no header moves.
        function test_1c_scrollbar_appearing_moves_nothing() {
            const a = createTemporaryObject(fitsUntilOpened, harness)
            verify(a)
            const f = a.flickable
            const col = findChild(a, "accordionColumn")
            col.ensurePolished()
            verify(f.contentHeight <= f.height, "fits before: " + f.contentHeight)
            const w0 = f.width
            const y0 = []
            for (let i = 0; i < 4; i++) y0.push(col.children[i].headerItem.mapToItem(f, 0, 0).y)
            col.children[2].open = true
            col.ensurePolished()
            verify(f.contentHeight > f.height, "overflows after: " + f.contentHeight)
            compare(f.width, w0)
            for (let i = 0; i < 3; i++)
                compare(col.children[i].headerItem.mapToItem(f, 0, 0).y - y0[i], 0, "header " + (i + 1))
            // Its reveal then scrolls as usual; the width still holds.
            const anim = findChild(a, "revealAnim")
            wait(0)
            if (anim.running) anim.complete()
            compare(f.width, w0)
        }

        // 2. A body ending below the fold scrolls in by min(overflow + 8, room).
        function test_2_reveal_stops_at_the_header() {
            openAll([1])
            scrollTo(120)
            const s = sec(3)
            s.open = true
            column.ensurePolished()
            const overflow = s.y + s.height - (120 + flick.height)
            const room = s.y - 120
            verify(overflow > 0 && overflow + 8 > room, "room-bound: " + overflow + " / " + room)
            const want = Math.min(120 + Math.min(overflow + 8, room), maxY())
            revealDone()
            compare(flick.contentY, want)
            compare(headerY(s), 0)
            verifyStill()
            compare(flick.contentY, want)
        }
        function test_2b_reveal_stops_8px_past_the_body() {
            openAll([1])
            const s = sec(2)
            s.open = true
            column.ensurePolished()
            const overflow = s.y + s.height - flick.height
            const room = s.y
            verify(overflow > 0 && overflow + 8 < room, "overflow-bound: " + overflow + " / " + room)
            revealDone()
            compare(flick.contentY, overflow + 8)
            compare(flick.contentY + flick.height - (s.y + s.height), 8)
            verify(headerY(s) > 0)
            verifyStill()
        }
        // 2c. The user scrolls while the reveal runs: the reveal yields at
        // once and the user's position stays.
        function test_2c_scroll_during_reveal_wins() {
            openAll([1, 6])
            startReveal()
            flick.contentY = 160             // as the wheel or the scrollbar writes it
            verify(!revealAnim.running, "the reveal yields")
            verifyStill()
            compare(flick.contentY, 160)
        }
        // 2d. The same with a real wheel event (Kirigami's WheelHandler
        // scrolls with its own animation, without movementStarted). The one
        // test that runs in real time.
        function test_2d_wheel_during_reveal_wins() {
            openAll([1, 6])
            const s = startReveal()
            const from = flick.contentY
            const step = Application.styleHints.wheelScrollLines * 20
            mouseWheel(flick, flick.width / 2, 40, 0, -120)
            // The wheel's animation writes contentY from its second frame on;
            // within four frames the reveal (200 ms, about 12 frames) must
            // have yielded.
            for (let k = 0; k < 4 && revealAnim.running; k++) waitForRendering(acc)
            verify(!revealAnim.running, "the reveal yields to the wheel")
            tryCompare(flick, "contentY", from + step, 2000)
            verify(from + step < s.y, "short of the reveal's target")
            verifyStill()
        }

        // 3. Inside a long open body, its header sticks to the top.
        function test_3_sticky_header_inside_long_body() {
            openAll([4, 5, 6])
            const s = sec(4)
            scrollTo(s.y - 10)
            verify(!sticky.visible, "header still in view: no copy")
            scrollTo(s.y + 300)
            verify(sticky.visible)
            compare(acc.stickySection, s)
            compare(findChild(sticky, "title").text, "Section 4")
            compare(sticky.mapToItem(acc, 0, 0).y, 0)
            // It leaves once the section's end comes within its own height.
            scrollTo(s.y + s.height - s.stickyHeight - 1)
            compare(acc.stickySection, s)
            scrollTo(s.y + s.height - s.stickyHeight)
            compare(acc.stickySection, null)
            verify(!sticky.visible)
        }

        // 4. A click on the sticky copy collapses, the header lands on top.
        function test_4_collapse_from_sticky() {
            openAll([4, 5, 6])
            const s = sec(4)
            scrollTo(s.y + 300)
            verify(sticky.visible)
            const sy = s.y
            mouseClick(sticky)
            verify(!s.open)
            compare(flick.contentY, sy)
            compare(acc.stickySection, null)
            verify(!sticky.visible)
            verifyStill()
            compare(flick.contentY, sy)
            compare(headerY(s), 0)
        }

        // 5. At the bottom, collapsing clamps at once: no rebound.
        function test_5_collapse_at_bottom_from_sticky() {
            openAll([5, 6])
            scrollTo(maxY())
            const s = sec(6)
            compare(acc.stickySection, s)
            mouseClick(sticky)
            verify(!s.open)
            verify(still())
            compare(flick.contentY, maxY())
            verifyStill()
            compare(flick.contentY, maxY())
        }
        function test_5b_collapse_above_at_bottom() {
            openAll([5, 6])
            scrollTo(maxY())
            const before = flick.contentY
            sec(5).open = false
            column.ensurePolished()
            verify(still())
            verify(flick.contentY < before)
            compare(flick.contentY, maxY())
            verifyStill()
            compare(flick.contentY, maxY())
        }
        // 5c. Closed again while its reveal runs: the reveal stops at once,
        // the collapsed header stays where it was.
        function test_5c_close_during_reveal() {
            openAll([1, 6])
            const s = startReveal()
            const cy = flick.contentY
            const hy = headerY(s)
            s.open = false
            column.ensurePolished()
            verify(!revealAnim.running, "closing stops the reveal")
            compare(flick.contentY, cy)
            compare(headerY(s), hy)
            verifyStill()
            compare(flick.contentY, cy)
            compare(headerY(s), hy)
        }

        // 5d. The content shrinks while a finger rests on the list: clamped
        // at once. (Qt 6.11's Flickable already clamps here and in 5e; the
        // Accordion's own clamp is the guard for when it does not.)
        function test_5d_shrink_while_pressed() {
            openAll([5, 6])
            scrollTo(maxY())
            const t = touchEvent(flick)
            t.press(0, flick, flick.width / 2, 100).commit()
            sec(5).open = false
            column.ensurePolished()
            compare(flick.contentY, maxY())
            t.release(0, flick, flick.width / 2, 100).commit()
            compare(flick.contentY, maxY())
            verifyStill()
        }

        // 5e. The content shrinks during a flick: clamped at once, the
        // flick ends, no rebound.
        function test_5e_shrink_during_flick() {
            openAll([5, 6])
            scrollTo(maxY() - 300)
            flick.flick(0, -4000)
            waitForRendering(acc)
            verify(flick.flicking, "flicking")
            sec(5).open = false
            column.ensurePolished()
            compare(flick.contentY, maxY())
            verifyStill()
            compare(flick.contentY, maxY())
        }

        // 6. An open, sticky section vanishes: no warnings (failOnWarning),
        // the copy lets go of it, the scroll is clamped.
        function test_6a_open_section_hidden() {
            openAll([6])
            scrollTo(maxY())
            const s = sec(6)
            compare(acc.stickySection, s)
            s.visible = false
            column.ensurePolished()
            compare(acc.stickySection, null)
            verify(!sticky.visible)
            compare(flick.contentY, maxY())
            verifyStill()
            compare(flick.contentY, maxY())
        }
        function test_6b_open_section_removed() {
            openAll([6])
            scrollTo(maxY())
            compare(acc.stickySection, sec(6))
            sections.remove(5)
            compare(acc.stickySection, null)
            verify(sec(6) === null)
            column.ensurePolished()
            verify(!sticky.visible)
            compare(flick.contentY, maxY())
            verifyStill()
            compare(flick.contentY, maxY())
        }
        // 6c. The open section the view is inside hides, with content enough
        // below: the copy moves on to the section now under the top (never
        // the hidden one) and nothing needs clamping.
        function test_6c_open_section_hidden_mid_list() {
            openAll([4, 5, 6])
            const s4 = sec(4)
            scrollTo(s4.y + 300)
            compare(acc.stickySection, s4)
            const before = flick.contentY
            s4.visible = false
            column.ensurePolished()
            compare(acc.stickySection, sec(5))
            compare(findChild(sticky, "title").text, "Section 5")
            compare(flick.contentY, before)
            verify(still())
        }
        // 6d. The section being revealed hides: the reveal stops too.
        function test_6d_revealed_section_hidden() {
            openAll([1, 6])
            const s = startReveal()
            const cy = flick.contentY
            s.visible = false
            verify(!revealAnim.running, "hiding stops the reveal")
            verifyStill()
            compare(flick.contentY, cy)
        }

        // 7. A body open from the start (the popup's first show) neither
        // fades nor scrolls the view, though it ends below the fold.
        function test_7_open_from_the_start_moves_nothing() {
            const a = createTemporaryObject(openFromStart, harness)
            verify(a)
            const col = findChild(a, "accordionColumn")
            const s = col.children[2]
            compare(s.sectionId, "3")
            verify(s.open && findChild(s, "body").item)
            compare(findChild(s, "body").opacity, 1)
            col.ensurePolished()
            verify(s.y + s.height > a.flickable.height && s.y < a.flickable.height,
                   "a reveal would have something to do")
            verifyStill(findChild(a, "revealAnim"), a.flickable)
            compare(a.flickable.contentY, 0)
        }

        // 8. Dragging past the top stops at the bound: no overshoot, so
        // nothing to rebound from. (A mouse does not drag a ScrollView on the
        // desktop; touch does.)
        function test_8_drag_stops_at_bounds() {
            const x = flick.width / 2, y = 60
            const t = touchEvent(flick)
            t.press(0, flick, x, y).commit()
            let lowest = 0
            for (let i = 1; i <= 12; i++) {
                t.move(0, flick, x, y + i * 20).commit()
                lowest = Math.min(lowest, flick.contentY)
            }
            t.release(0, flick, x, y + 240).commit()
            compare(lowest, 0)
            compare(flick.contentY, 0)
            tryVerify(function() { return tc.still() }, 2000)
            compare(flick.contentY, 0)
        }

        // 9. Keyboard focus on a header out of view scrolls just enough to
        // show it; focus on a header already in view moves nothing.
        function test_9_focus_scrolls_header_into_view() {
            openAll([1, 3])
            scrollTo(0)
            const s5 = sec(5)
            verify(headerY(s5) > flick.height, "header 5 starts below the view")
            s5.headerItem.forceActiveFocus(Qt.TabFocusReason)
            verify(s5.headerItem.activeFocus)
            compare(flick.contentY, s5.y + s5.headerItem.height - flick.height)
            const y = flick.contentY
            const s4 = sec(4)
            verify(headerY(s4) >= 0 && headerY(s4) + s4.headerItem.height <= flick.height)
            s4.headerItem.forceActiveFocus(Qt.TabFocusReason)
            compare(flick.contentY, y, "a header in view: nothing moves")
            sec(1).headerItem.forceActiveFocus(Qt.BacktabFocusReason)
            compare(flick.contentY, sec(1).y, "a header above: its top at the top")
            verifyStill()
        }

        // 11. Something above the view grows or shrinks (the GPU waking or
        // sleeping, Max's options, a list in an open body): the first
        // section in view stays where it is.
        function firstInView() {
            for (let i = 0; i < column.children.length; i++) {
                const c = column.children[i]
                if (c.sectionId !== undefined && c.visible && headerY(c) >= 0) return c
            }
            return null
        }
        function test_11_content_above_grows_and_shrinks() {
            openAll([1])
            scrollTo(sec(2).y + 10)
            const s = firstInView()
            compare(s, sec(3))
            const y0 = headerY(s), c0 = flick.contentY
            sections.setProperty(0, "bodyHeight", 400)       // above the view, +250
            column.ensurePolished()
            compare(headerY(s), y0, "grew above: Δ 0")
            compare(flick.contentY, c0 + 250)
            sections.setProperty(0, "bodyHeight", 20)        // −380
            column.ensurePolished()
            compare(headerY(s), y0, "shrank above: Δ 0")
            sec(1).visible = false                           // a row above goes
            column.ensurePolished()
            compare(headerY(s), y0, "hidden above: Δ 0")
            sec(1).visible = true                            // and comes back
            column.ensurePolished()
            compare(headerY(s), y0, "shown above: Δ 0")
            verifyStill()
            compare(headerY(s), y0)
        }
        // 11b. The row under the top itself goes: the next row that was in
        // view stays put. (With none in view the view stays: test 6c.)
        function test_11b_the_anchor_itself_goes() {
            openAll([1, 2, 4])
            const s2 = sec(2)
            scrollTo(s2.y + 40)                              // inside section 2
            const s3 = sec(3)
            const y3 = headerY(s3)
            verify(y3 > 0 && y3 < flick.height, "section 3 in view")
            s2.visible = false
            column.ensurePolished()
            compare(headerY(s3), y3, "the next section stays where it was")
            verifyStill()
            compare(headerY(s3), y3)
        }
        // 11c. At the very top nothing is held: what comes in above shows.
        function test_11c_at_the_top_the_top_stays() {
            openAll([1])
            scrollTo(0)
            sections.setProperty(0, "bodyHeight", 400)
            column.ensurePolished()
            compare(flick.contentY, 0)
            verifyStill()
        }
        // 11d. The user's scroll sets what is held: after a scroll the new
        // first section in view stays put.
        function test_11d_held_from_the_latest_scroll() {
            openAll([1, 3, 6])
            scrollTo(sec(2).y + 10)
            scrollTo(sec(4).y - 20)
            const s = firstInView()
            compare(s, sec(4))
            const y0 = headerY(s)
            sections.setProperty(1, "bodyHeight", 120)       // section 2, above
            sec(2).open = true
            column.ensurePolished()
            compare(headerY(s), y0)
            verifyStill()
        }
        // 11e. While the reveal scrolls, it alone moves the view.
        function test_11e_no_hold_during_a_reveal() {
            openAll([1, 6])
            startReveal()
            sections.setProperty(0, "bodyHeight", 300)
            column.ensurePolished()
            verify(revealAnim.running, "the reveal still runs")
            revealDone()
            verifyStill()
        }

        // 10. Something covers the bottom of the view (the popup's alert):
        // the inset adds room at the end without moving anything, the
        // reveal stops above it, and taking it away only clamps.
        function test_10_bottom_inset() {
            openAll([1])
            scrollTo(40)
            const h0 = flick.contentHeight
            const y0 = headerY(sec(2))
            acc.bottomInset = 60
            compare(flick.contentHeight, h0 + 60, "room for the end above the inset")
            compare(flick.contentY, 40)
            compare(headerY(sec(2)), y0, "nothing moves")
            const s = sec(2)
            s.open = true
            column.ensurePolished()
            const overflow = s.y + s.height - (40 + flick.height - 60)
            verify(overflow > 0)
            const want = Math.min(40 + Math.min(overflow + 8, s.y - 40), maxY())
            revealDone()
            compare(flick.contentY, want)
            if (overflow + 8 <= s.y - 40)
                compare(flick.contentY + flick.height - 60 - (s.y + s.height), 8, "8 px above the inset")
            scrollTo(maxY())
            const atEnd = flick.contentY
            acc.bottomInset = 0
            compare(flick.contentY, atEnd - 60, "clamped at once")
            verifyStill()
        }
    }
}
