// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// The popup's scrolling area: a column of content (SectionRows among other
// items) that never jumps.
// - Opening a section leaves the scroll position alone, so its header stays
//   where it was. Once the body is loaded, reveal() scrolls just enough to
//   show it (plus 8 px), never past the section's header. The user always
//   wins: any other scroll (wheel, scrollbar, drag) stops it, and so does
//   closing or hiding the section.
// - The scrollbar's place is reserved even while it is hidden, so the bar
//   appearing never narrows the column (captions would re-wrap and move every
//   header below).
// - The header of an open section sticks to the top (a copy drawn above the
//   view) while the viewport's top is inside that section; a click on it
//   collapses the section and lands its header at the top.
// - When the content shrinks (a section collapses, hides or goes away), the
//   scroll position is clamped at once: no rebound.
// - Scrolled down, what the user is reading stays put when something above
//   it grows, shrinks, comes or goes (the GPU waking, Max's options, a list
//   in an open body): the first row under the top of the view and its
//   distance from that top are noted after every scroll and layout, and a
//   layout that moves the row moves the view with it; if that row itself
//   went away (the GPU row when the GPU wakes), the next row that was in
//   view is held instead, and with none in view the view stays and is
//   clamped. At the very top nothing is held; the reveal and the sticky
//   collapse do their own scrolling.
// - A header that takes the keyboard focus (Tab) out of view is scrolled
//   just into view; one in view moves nothing.
// - `bottomInset`: the height something floats over at the bottom of the
//   view (the popup's alert). It adds that much room after the content, so
//   the end can still be scrolled above it, without moving anything; reveals
//   and keyboard scrolling stop above it.
// SectionRows must be direct children (a Repeater inside is fine): they are
// found, and their bodyLoaded() wired to reveal(), from the column's children.
Item {
    id: acc
    default property alias content: column.data
    readonly property alias flickable: flick
    // The width kept free for the scrollbar, so content above the view can
    // line up with the column.
    readonly property real gutter: scroll.leftPadding + scroll.rightPadding
    property real bottomInset: 0
    // The open section whose header the sticky copy shows, or null.
    readonly property SectionRow stickySection: {
        const viewTop = flick.contentY
        const kids = column.children
        for (let i = 0; i < kids.length; i++) {
            const s = kids[i] as SectionRow
            if (!s || !s.visible || !s.open) continue
            if (s.y < viewTop && s.y + s.height - viewTop > s.stickyHeight) return s
        }
        return null
    }

    function maxContentY() { return Math.max(0, flick.contentHeight - flick.height) }

    // Scroll the opened section's body into view, by
    // min(overflow + 8, room): never so far that its header leaves the top.
    function reveal(section) {
        if (!section || !section.open || !section.visible || section.parent !== column) return
        column.ensurePolished()         // geometry with the new body in it
        const overflow = section.y + section.height - (flick.contentY + flick.height - bottomInset)
        const room = section.y - flick.contentY
        if (overflow <= 0) return
        const to = Math.min(flick.contentY + Math.min(overflow + 8, room), maxContentY())
        if (to <= flick.contentY) return
        revealAnim.stop()
        priv.revealed = section
        revealAnim.from = flick.contentY
        revealAnim.to = to
        revealAnim.start()
    }
    function revealLater(section) { Qt.callLater(acc.reveal, section) }

    // Keyboard focus on a section's header: scroll it into view at once,
    // by just enough; a header already in view moves nothing.
    function ensureVisible(section) {
        if (!section || !section.visible || section.parent !== column) return
        column.ensurePolished()
        const top = section.y, bottom = section.y + section.headerItem.height
        let to = flick.contentY
        if (top < to) to = top
        else if (bottom > to + flick.height - bottomInset) to = bottom - flick.height + bottomInset
        to = Math.max(0, Math.min(to, maxContentY()))
        if (to === flick.contentY) return
        revealAnim.stop()
        flick.cancelFlick()
        flick.contentY = to
    }

    // The reveal animates priv.revealY; only this writes it to contentY, so
    // any other contentY change is the user's and stops the reveal.
    QtObject {
        id: priv
        property real revealY: 0
        property SectionRow revealed: null
        property bool writing: false
        // Scroll anchoring: [{ item, off }] for the first row under the top
        // of the view and the other rows in view (off: its y minus contentY),
        // the contentY they were noted at, and whether a write of ours is
        // under way (not a scroll to note).
        property var marks: []
        property real markedAt: 0
        property bool holding: false
        onRevealYChanged: {
            const s = revealed
            if (!s || !s.open || !s.visible) {
                revealAnim.stop()
                return
            }
            writing = true
            flick.contentY = Math.min(revealY, acc.maxContentY())
            writing = false
        }
    }
    Connections {
        target: priv.revealed
        function onOpenChanged() { if (!priv.revealed.open) revealAnim.stop() }
        function onVisibleChanged() { if (!priv.revealed.visible) revealAnim.stop() }
    }

    // Collapse from the sticky copy, then put the section's header on top.
    function collapseFromSticky(section) {
        if (!section || !section.open) return
        revealAnim.stop()
        flick.cancelFlick()
        const sectionTop = section.y
        priv.holding = true             // this places the view itself
        section.toggleRequested()
        column.ensurePolished()         // the collapsed height, now
        flick.contentY = Math.min(sectionTop, maxContentY())
        priv.holding = false
        mark()
    }

    // Note the first visible row whose bottom is below the top of the view
    // and the rows after it that start inside the view, each with how far
    // its top is from the view's top.
    function mark() {
        if (!acc || priv.holding) return
        const top = flick.contentY, kids = column.children, out = []
        for (let i = 0; i < kids.length; i++) {
            const k = kids[i]
            if (!k.visible || k.height <= 0) continue
            if (!out.length) {
                if (k.y + k.height > top) out.push({ item: k, off: k.y - top })
            } else if (k.y - top < flick.height) {
                out.push({ item: k, off: k.y - top })
            } else {
                break
            }
        }
        priv.marks = out
        priv.markedAt = top
    }
    // A layout moved the noted row (or took it away: then the next one
    // noted): move the view by as much, clamped. The column's
    // implicitHeight is already the new one while it lays out.
    function hold() {
        if (!acc || priv.holding || priv.markedAt <= 0 || revealAnim.running || flick.moving) return
        for (const m of priv.marks) {
            const k = m.item
            if (!k || k.parent !== column || !k.visible) continue
            const end = Math.max(0, column.implicitHeight + acc.bottomInset - flick.height)
            const to = Math.max(0, Math.min(k.y - m.off, end))
            if (Math.abs(to - flick.contentY) >= 0.5) {
                priv.holding = true
                flick.contentY = to
                priv.holding = false
            }
            return
        }
    }
    // A row moved, came or went (maybe leaving the content's height as it
    // was, as the GPU's two rows trading places): follow the noted row now,
    // note the new places once the layout is done.
    function moved() {
        if (!acc) return                // rows still moving while it is destroyed
        acc.hold()
        Qt.callLater(acc.mark)
    }

    // The content got shorter: clamp now, no rebound animation. (A reveal
    // never writes past the end either.)
    function clamp() {
        const maxY = maxContentY()
        if (flick.contentY > maxY) {
            flick.cancelFlick()
            flick.contentY = maxY
        }
    }

    function wire() {
        const kids = column.children
        for (let i = 0; i < kids.length; i++) {
            const k = kids[i]
            k.yChanged.disconnect(acc.moved)
            k.yChanged.connect(acc.moved)
            k.visibleChanged.disconnect(acc.moved)
            k.visibleChanged.connect(acc.moved)
            const s = k as SectionRow
            if (!s) continue
            s.bodyLoaded.disconnect(acc.revealLater)
            s.bodyLoaded.connect(acc.revealLater)
            s.headerFocused.disconnect(acc.ensureVisible)
            s.headerFocused.connect(acc.ensureVisible)
        }
    }

    PC3.ScrollView {
        id: scroll
        anchors.fill: parent
        PC3.ScrollBar.horizontal.policy: PC3.ScrollBar.AlwaysOff
        // The bar shows only while the content overflows (AsNeeded) and
        // would narrow the view as it appears; its width is kept free all
        // the time instead. An always-on bar would sit there with nothing to
        // scroll when the content fits.
        readonly property real gutter: Kirigami.Settings.isMobile ? 0 : PC3.ScrollBar.vertical.width
        leftPadding: mirrored ? gutter : 0
        rightPadding: mirrored ? 0 : gutter

        Flickable {
            id: flick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: column.implicitHeight + acc.bottomInset
            onContentHeightChanged: {
                acc.hold()
                acc.clamp()
                acc.mark()
            }
            onContentYChanged: {
                if (!priv.writing && revealAnim.running) revealAnim.stop()
                acc.mark()
            }

            ColumnLayout {
                id: column
                objectName: "accordionColumn"
                width: flick.width
                spacing: 0
                onChildrenChanged: acc.wire()
            }
        }
    }

    NumberAnimation {
        id: revealAnim
        objectName: "revealAnim"
        target: priv
        property: "revealY"
        duration: Kirigami.Units.longDuration
        easing.type: Easing.OutCubic
    }

    // The sticky header: a copy of the open section's title row above the
    // view, at the top.
    Item {
        id: sticky
        objectName: "stickyHeader"
        readonly property SectionRow section: acc.stickySection
        visible: section !== null
        x: scroll.leftPadding
        y: 0
        width: flick.width
        height: section ? section.stickyHeight : 0

        Accessible.role: Accessible.Button
        Accessible.name: section ? section.title : ""
        Accessible.description: "Collapse"
        Accessible.onPressAction: acc.collapseFromSticky(sticky.section)

        Rectangle {
            anchors.fill: parent
            color: Kirigami.Theme.backgroundColor
        }
        Rectangle {
            anchors.fill: parent
            color: sticky.section && sticky.section.tinted
                   ? Qt.alpha(sticky.section.tint, stickyHover.hovered ? 0.12 : 0.08)
                   : stickyHover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.04) : "transparent"
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
        }
        SectionRow.TitleRow {
            x: sticky.section ? sticky.section.padX : 0
            y: sticky.section ? sticky.section.padTop : 0
            width: parent.width - 2 * x
            iconName: sticky.section ? sticky.section.iconName : ""
            title: sticky.section ? sticky.section.title : ""
            value: sticky.section ? sticky.section.value : ""
            tint: sticky.section ? sticky.section.tint : "transparent"
            open: true
        }
        HoverHandler { id: stickyHover }
        TapHandler { onTapped: acc.collapseFromSticky(sticky.section) }
    }
}
