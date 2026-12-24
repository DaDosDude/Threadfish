import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Report queue: post and comment reports for the communities you moderate
// (all of them for admins), optionally limited to one community; admins also
// see reports on private messages.
Page {
    id: page
    property int communityId: 0
    property string communityName: ""
    property string kind: "post"          // post | comment | message (private messages: admins)
    property bool unresolvedOnly: true
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false

    function reload() { model.clear(); items = []; nextPage = ""; exhausted = false; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped
    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getReports(kind, nextPage, unresolvedOnly, communityId, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
            for (var i = 0; i < r.items.length; i++) {
                items.push(r.items[i])
                model.append({ i: items.length - 1, rev: 0 })
            }
            nextPage = r.nextPage
            exhausted = r.items.length === 0 || !r.nextPage
        })
    }
    function rowOf(rep) {
        for (var r = 0; r < model.count; r++) if (items[model.get(r).i] === rep) return r
        return -1
    }
    function bump(rep) { var r = rowOf(rep); if (r >= 0) model.setProperty(r, "rev", model.get(r).rev + 1) }

    function resolve(rep, resolved) {
        api.resolveReport(rep.kind, rep.id, resolved, function(err) {
            if (err) { app.fail(err); return }
            rep.resolved = resolved
            var r = rowOf(rep)
            if (r < 0) return
            if (resolved && page.unresolvedOnly) model.remove(r); else bump(rep)
        })
    }
    // Remove (or restore) the reported content; removing also resolves.
    function removeContent(rep) {
        var target = rep.kind === "comment" ? rep.comment : rep.post
        var removing = !target.removed
        app.askReason(removing ? qsTr("Remove %1").arg(rep.kind === "comment" ? qsTr("comment") : qsTr("post")) : qsTr("Restore"),
                      qsTr("Reason (mod log)"), false, function(reason) {
            if (!reason && removing) reason = rep.reason
            var done = function(err) {
                if (err) { app.fail(err); return }
                target.removed = removing
                app.notify(removing ? qsTr("Removed") : qsTr("Restored"))
                if (removing && !rep.resolved) resolve(rep, true); else bump(rep)
            }
            if (rep.kind === "comment") api.removeComment(target.id, removing, reason, done)
            else api.removePost(target.id, removing, reason, done)
        })
    }
    function open(rep) {
        if (rep.kind === "message") app.openPerson(rep.author)
        else if (rep.kind === "comment") app.openComment(rep.comment)
        else app.openPost(rep.post)
    }

    Component.onCompleted: reload()
    ListModel { id: model }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: model

        header: Column {
            width: list.width
            PageHeader { title: qsTr("Reports"); description: page.communityName || (page.communityId ? qsTr("Community %1").arg(page.communityId) : qsTr("All your communities")) }
            Row {
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium
                Repeater {
                    model: [["post", qsTr("Posts")], ["comment", qsTr("Comments")]]
                           .concat(api.isAdmin && !page.communityId ? [["message", qsTr("Messages")]] : [])
                    delegate: BackgroundItem {
                        width: kl.width + 2 * Theme.paddingMedium
                        height: Theme.itemSizeExtraSmall
                        highlighted: down || page.kind === modelData[0]
                        onClicked: { page.kind = modelData[0]; page.reload() }
                        Label {
                            id: kl
                            anchors.centerIn: parent
                            text: modelData[1]
                            color: page.kind === modelData[0] ? Theme.highlightColor : Theme.primaryColor
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }
            }
        }

        PullDownMenu {
            busy: page.loading
            MenuItem {
                text: page.unresolvedOnly ? qsTr("Show resolved too") : qsTr("Show open only")
                onClicked: { page.unresolvedOnly = !page.unresolvedOnly; page.reload() }
            }
            MenuItem {
                text: qsTr("Mod log")
                onClicked: pageStack.push(Qt.resolvedUrl("ModlogPage.qml"), { communityId: page.communityId, communityName: page.communityName })
            }
            MenuItem { text: qsTr("Refresh"); onClicked: page.reload() }
        }

        delegate: ListItem {
            id: row
            readonly property var rep: (model.rev, page.items[model.i]) || null
            readonly property bool ok: !!rep
            readonly property var target: ok ? (rep.kind === "comment" ? rep.comment : rep.post) : null
            contentHeight: col.height + 2 * Theme.paddingMedium

            Rectangle {
                visible: row.ok && !row.rep.resolved
                width: Theme.paddingSmall
                height: parent.height - 2 * Theme.paddingMedium
                y: Theme.paddingMedium
                color: Theme.errorColor
            }
            Column {
                id: col
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                width: parent.width - 2 * x
                spacing: Theme.paddingSmall / 2
                Label {
                    width: parent.width
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                    text: row.ok ? "<b>" + U.esc(row.rep.reason || qsTr("(no reason)")) + "</b>" : ""
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: row.ok ? qsTr("Reported by %1 · %2").arg(row.rep.reporter.name).arg(U.ago(row.rep.publishedMs))
                                   + (row.rep.resolved ? " · " + (row.rep.resolver ? qsTr("resolved by %1").arg(row.rep.resolver.name) : qsTr("resolved")) : "")
                                 : ""
                }
                EmojiLabel {
                    width: parent.width
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeMedium
                    visible: row.ok && row.rep.kind === "post"
                    plain: row.ok && row.rep.post ? row.rep.post.title : ""
                }
                EmojiLabel {
                    width: parent.width
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryColor
                    visible: text.length > 0
                    plain: !row.ok ? "" : markdown.plain(row.rep.kind === "message" ? row.rep.originalText
                                                       : row.rep.kind === "comment" ? (row.rep.comment.body || row.rep.originalText)
                                                                                    : (row.rep.post.body || ""), 300)
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    visible: row.ok && row.rep.kind === "post" && !!row.rep.originalTitle && row.rep.originalTitle !== row.rep.post.title
                    text: row.ok ? qsTr("Title when reported: %1").arg(row.rep.originalTitle) : ""
                }
                Flow {
                    width: parent.width
                    spacing: Theme.paddingSmall
                    Label {
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        text: !row.ok ? "" : row.rep.kind === "message" ? qsTr("message from %1").arg(row.rep.author.qualifiedName || row.rep.author.name)
                                     : qsTr("by %1 in %2").arg(row.rep.author.qualifiedName || row.rep.author.name)
                                                         .arg(row.rep.community ? row.rep.community.qualifiedName || row.rep.community.name : "")
                    }
                    Tag { visible: row.ok && row.rep.resolved; text: qsTr("resolved") }
                    Tag { visible: !!row.target && row.target.removed; text: qsTr("removed"); warning: true }
                    Tag { visible: !!row.target && row.target.deleted; text: qsTr("deleted"); warning: true }
                }
            }
            onClicked: if (ok) page.open(rep)
            menu: Component { ContextMenu {
                MenuItem {
                    text: row.ok && row.rep.resolved ? qsTr("Reopen") : qsTr("Resolve")
                    onClicked: page.resolve(row.rep, !row.rep.resolved)
                }
                MenuItem {
                    visible: !!row.target
                    text: row.target && row.target.removed ? qsTr("Restore content") : qsTr("Remove content")
                    onClicked: page.removeContent(row.rep)
                }
                MenuItem {
                    visible: row.ok && !!row.rep.community
                    text: qsTr("Ban %1 from community").arg(row.ok ? row.rep.author.name : "")
                    onClicked: app.banUser(row.rep.author, row.rep.community, "community", true)
                }
                MenuItem {
                    visible: api.isAdmin
                    text: qsTr("Ban %1 from instance").arg(row.ok ? row.rep.author.name : "")
                    onClicked: app.banUser(row.rep.author, null, "site", true)
                }
                MenuItem {
                    visible: api.isAdmin && !!api.modCaps.purge && !!row.target
                    text: row.ok && row.rep.kind === "comment" ? qsTr("Purge comment") : qsTr("Purge post")
                    onClicked: {
                        var rep = row.rep
                        app.purge(rep.kind, row.target.id, rep.kind === "comment" ? qsTr("comment") : qsTr("post"), function() {
                            var r = page.rowOf(rep); if (r >= 0) model.remove(r)
                        })
                    }
                }
                MenuItem {
                    text: qsTr("View %1").arg(row.ok ? row.rep.author.name : "")
                    onClicked: app.openPerson(row.rep.author)
                }
                MenuItem {
                    text: qsTr("View reporter")
                    onClicked: app.openPerson(row.rep.reporter)
                }
            } }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.unresolvedOnly ? qsTr("No open reports") : qsTr("No reports")
            hintText: page.unresolvedOnly ? qsTr("Pull down to show resolved reports") : ""
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
