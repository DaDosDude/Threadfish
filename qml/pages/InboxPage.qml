import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    function scrollToTop() { list.positionViewAtBeginning() }
    property string kind: "reply"        // reply | mention | message | activity (PieFed: everything)
    readonly property bool unreadOnly: !app.settings.inboxShowRead
    onUnreadOnlyChanged: reload()
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false
    property bool missing: false         // this server has no such list

    function reload() { model.clear(); items = []; nextPage = ""; exhausted = false; missing = false; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped
    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getInbox(kind, nextPage, unreadOnly, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) {
                exhausted = true
                if (kind === "activity" && (err === "http_404" || err === "http_405")) missing = true   // an older server
                else app.fail(err)
                return
            }
            for (var i = 0; i < r.items.length; i++) {
                items.push(r.items[i])
                model.append({ i: items.length - 1, rev: 0 })
            }
            nextPage = r.nextPage
            exhausted = r.items.length === 0 || !r.nextPage
        })
    }
    function bump(row) { model.setProperty(row, "rev", model.get(row).rev + 1) }

    function markRead(row, read) {
        var n = items[model.get(row).i]
        api.markInboxRead(n.kind, n.id, read, function(err) {
            if (err) { app.fail(err); return }
            n.read = read
            // rows may have moved meanwhile: look the item up again
            for (var r = 0; r < model.count; r++) {
                if (items[model.get(r).i] !== n) continue
                if (read && page.unreadOnly) model.remove(r); else bump(r)
                break
            }
        })
    }

    function open(row) {
        var n = items[model.get(row).i]
        if (!n.read) markRead(row, true)
        if (n.kind === "message")
            pageStack.push(Qt.resolvedUrl("MessagePage.qml"), { recipient: n.message.creator, replyTo: n.message })
        else if (n.comment && n.comment.id && n.comment.postId)
            app.openComment(n.comment)
        else if (n.kind === "activity") {
            if (n.post) app.openPost(n.post)
        } else
            app.openPost(n.comment.postId)
    }

    Component.onCompleted: reload()
    ListModel { id: model }

    readonly property bool hasActivity: api.pfRev >= 0 && api.pfAvailable("notifications")
    readonly property var kinds: hasActivity ? ["reply", "mention", "message", "activity"] : ["reply", "mention", "message"]
    readonly property var kindLabels: [qsTr("Replies"), qsTr("Mentions"), qsTr("Messages"), qsTr("All")]
    function unreadOf(kind) {
        return kind === "activity" ? (api.unreadDetail.activity > 0 ? api.unread : 0)     // there is more than the other tabs show
             : api.unreadDetail[{ reply: "replies", mention: "mentions", message: "messages" }[kind]] || 0
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: model

        header: Column {
            width: list.width
            PageHeader { title: qsTr("Inbox"); description: (api.username + "@" + api.instance) + (api.unread > 0 ? " · " + qsTr("%n unread", "", api.unread) : "") }
            Flow {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                spacing: Theme.paddingMedium
                Repeater {
                    model: page.kinds
                    delegate: BackgroundItem {
                        width: lbl.width + 2 * Theme.paddingMedium
                        height: Theme.itemSizeExtraSmall
                        highlighted: down || page.kind === modelData
                        onClicked: { page.kind = modelData; page.reload() }
                        Label {
                            id: lbl
                            anchors.centerIn: parent
                            text: page.kindLabels[index] + (page.unreadOf(modelData) > 0 ? " (" + page.unreadOf(modelData) + ")" : "")
                            color: page.kind === modelData ? Theme.highlightColor : Theme.primaryColor
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }
            }
        }

        PullDownMenu {
            busy: page.loading
            MenuItem {
                text: qsTr("Mark all as read")
                onClicked: api.markAllRead(function(err) {
                    if (err) { app.fail(err); return }
                    page.reload()
                })
            }
            MenuItem {
                text: page.unreadOnly ? qsTr("Show read too") : qsTr("Show unread only")
                onClicked: app.settings.inboxShowRead = page.unreadOnly     // remembered; reloads
            }
            MenuItem {
                text: qsTr("Refresh")
                onClicked: { page.reload(); api.refreshUnread() }
            }
        }

        delegate: ListItem {
            id: row
            readonly property var n: (model.rev, page.items[model.i]) || { kind: "message", read: true, publishedMs: 0, message: { body: "", creator: U.EMPTY_PERSON } }
            readonly property var who: U.inboxWho(n)
            contentHeight: col.height + 2 * Theme.paddingMedium

            Rectangle {
                visible: !n.read
                width: Theme.paddingSmall
                height: parent.height - 2 * Theme.paddingMedium
                y: Theme.paddingMedium
                color: Theme.highlightColor
            }
            Avatar {
                id: av
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                size: Theme.iconSizeSmallPlus
                source: row.who.avatar
                fallback: row.who.name
            }
            Column {
                id: col
                anchors { left: av.right; leftMargin: Theme.paddingMedium; right: parent.right; rightMargin: Theme.horizontalPageMargin }
                y: Theme.paddingMedium
                spacing: Theme.paddingSmall
                Label {
                    width: parent.width
                    text: U.inboxTitle(n) + " · " + U.ago(n.publishedMs)
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: n.read ? Theme.secondaryColor : Theme.highlightColor
                }
                EmojiLabel {
                    readonly property string about: n.kind === "message" ? "" : U.inboxContext(n)
                    visible: !!about
                    width: parent.width
                    plain: about ? "↳ " + about : ""
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                }
                EmojiLabel {
                    width: parent.width
                    plain: markdown.plain(U.inboxBody(n), 400)
                    wrapMode: Text.Wrap
                    maximumLineCount: 6
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeSmall
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }
            onClicked: page.open(index)
            menu: Component { ContextMenu {
                MenuItem {
                    text: n.read ? qsTr("Mark unread") : qsTr("Mark read")
                    onClicked: page.markRead(index, !n.read)
                }
                MenuItem {
                    visible: n.kind !== "message" && !!n.comment && n.comment.id > 0 && n.comment.postId > 0
                    text: qsTr("Reply")
                    onClicked: {
                        var d = pageStack.push(Qt.resolvedUrl("ComposeCommentPage.qml"),
                                               { postId: n.comment.postId, parentComment: n.comment })
                        d.done.connect(function() { app.notify(qsTr("Reply sent")); if (!n.read) page.markRead(index, true) })
                    }
                }
                MenuItem {
                    visible: n.kind === "message"
                    text: qsTr("Reply")
                    onClicked: pageStack.push(Qt.resolvedUrl("MessagePage.qml"), { recipient: n.message.creator, replyTo: n.message })
                }
                MenuItem {
                    text: qsTr("View %1").arg(row.who.name)
                    onClicked: app.openPerson(row.who)
                }
                MenuItem {
                    visible: n.kind === "message" && api.isMine(n.message.creator.id)
                    text: qsTr("Delete message")
                    onClicked: row.remorseDelete(function() {
                        api.deleteMessage(n.message.id, function(err) { if (err) app.fail(err); else model.remove(index) })
                    })
                }
            } }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.missing ? qsTr("Not available on this server") : page.unreadOnly ? qsTr("All caught up") : qsTr("Nothing here")
            hintText: page.missing ? "" : page.unreadOnly ? qsTr("Pull down to show read items") : ""
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
