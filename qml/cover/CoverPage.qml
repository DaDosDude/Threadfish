import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// How much is unread, on how many accounts; below it who and what the newest
// item of the current account is.
CoverBackground {
    id: cover

    property var latest: null           // newest unread inbox item, or null
    property int gen: 0
    readonly property bool hasUnread: api.loggedIn && api.unread > 0

    function accountsText(n) { return n === 1 ? qsTr("on 1 account") : qsTr("on %1 accounts").arg(n) }
    function who(n) {
        var c = U.inboxWho(n)
        return c ? c.name : ""
    }
    function body(n) {
        return markdown.plain(U.inboxBody(n) || U.inboxContext(n), 160)
    }
    function when(n) {
        if (n.kind === "activity") return n.publishedMs
        var x = n.kind === "message" ? n.message : n.comment
        return x && x.publishedMs ? x.publishedMs : 0
    }

    // Newest unread item over the kinds that have unread ones (all three when the
    // server only gives a total). Only while the cover is visible.
    function loadLatest() {
        if (!hasUnread) { latest = null; return }
        var d = api.unreadDetail || {}
        var kinds = []
        if (d.replies > 0) kinds.push("reply")
        if (d.mentions > 0) kinds.push("mention")
        if (d.messages > 0) kinds.push("message")
        if (d.activity > 0) kinds.push("activity")
        if (!kinds.length) kinds = ["reply", "mention", "message"]
        var g = ++gen, left = kinds.length, best = null
        kinds.forEach(function(k) {
            api.getInbox(k, "", true, function(err, r) {
                if (g !== cover.gen) return
                if (!err && r && r.items.length && (!best || cover.when(r.items[0]) > cover.when(best)))
                    best = r.items[0]
                if (--left === 0) cover.latest = best
            })
        })
    }

    onStatusChanged: if (status === Cover.Active) { loadLatest() }
    Connections {
        target: api
        onUnreadChanged: if (cover.status === Cover.Active) cover.loadLatest()
    }

    readonly property var all: api.unreadAll

    Image {
        anchors.centerIn: parent
        width: parent.width * 0.9
        height: width
        source: "/usr/share/icons/hicolor/172x172/apps/harbour-threadfish.png"
        opacity: 0.08
    }

    Column {
        x: Theme.paddingLarge
        y: Theme.paddingLarge
        width: parent.width - 2 * x
        spacing: Theme.paddingSmall

        Label {
            visible: cover.all.total > 0
            text: cover.all.total
            font.pixelSize: Theme.fontSizeHuge
            color: Theme.highlightColor
        }
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.highlightColor
            text: cover.all.checked === 0 ? "Threadfish" : cover.all.total > 0 ? cover.all.total === 1 ? qsTr("notification") : qsTr("notifications") : qsTr("No notifications")
        }
        Label {
            visible: cover.all.checked > 0
            width: parent.width
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryHighlightColor
            text: cover.accountsText(cover.all.total > 0 ? cover.all.accounts : cover.all.checked)
        }
        Label {
            visible: cover.hasUnread && !!cover.latest
            width: parent.width
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.highlightColor
            text: cover.latest ? cover.who(cover.latest) : ""
        }
        EmojiLabel {
            visible: cover.hasUnread && !!cover.latest
            width: parent.width
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            font.pixelSize: Theme.fontSizeExtraSmall
            plain: cover.latest ? cover.body(cover.latest) : ""
        }
    }

    CoverActionList {
        enabled: api.loggedIn
        CoverAction {
            iconSource: "image://theme/icon-cover-refresh"
            onTriggered: { api.refreshUnread(); api.checkNotifications(false) }
        }
        CoverAction {
            iconSource: "image://theme/icon-cover-message"
            onTriggered: {
                pageStack.push(Qt.resolvedUrl("../pages/InboxPage.qml"), {}, PageStackAction.Immediate)
                app.activate()
            }
        }
    }
}
