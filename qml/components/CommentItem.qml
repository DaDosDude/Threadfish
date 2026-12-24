import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// One comment in a thread (or in a profile/inbox list when flat: true).
PaddedListItem {
    id: cmt          // not "item": that name means Loader.item inside the Loaders below
    property var comment
    property int opId: 0
    property bool collapsed: false
    property bool flat: false               // no indentation, show post title
    property bool focused: false
    property bool fresh: false              // posted since the thread was last opened
    property int missingReplies: 0          // children the server didn't send
    property bool loadingMore: false
    property bool threadLocked: false
    property int notifyRev: 0                // the menu's text follows a change
    property bool hideImages: false         // NSFW post: images behind a tap

    signal voted(int newVote)
    signal replyRequested()
    signal editRequested()
    signal deleteRequested()
    signal saveRequested()
    signal reportRequested()
    signal removeRequested()
    signal toggleCollapse()
    signal loadMoreRequested()

    // in a thread the depth lines separate comments; in a list (profile, search,
    // saved) a little more room and a separator line, like the post cards
    contentPadding: flat ? Theme.paddingMedium : Theme.paddingSmall

    readonly property int depth: flat ? 0 : (comment.depth || 0)
    // one level = a narrow step: the coloured lines carry the depth
    readonly property real step: Theme.paddingSmall * 1.5
    readonly property int indent: Math.min(depth, 7) * step
    readonly property bool mine: api.isMine(comment.creatorId)
    readonly property bool canMod: api.loggedIn && !!comment.community && api.canModerate(comment.community.id)
    readonly property bool gone: !!(comment.deleted || comment.removed)
    // Bots / filtered keywords fold to one line; tap to show.
    property bool revealed: false
    readonly property bool filteredOut: !revealed && !cmt.mine && app.commentHidden(comment)

    // Sync-style colour-coded thread lines
    readonly property var depthColors: ["#e8743b", "#d9b310", "#4f9d69", "#3b8ea5", "#4a7fd6", "#8a63c9", "#c9638a"]

    Loader {
        active: cmt.focused
        width: cmt.width
        height: col.height
        sourceComponent: Rectangle { color: Theme.rgba(Theme.highlightBackgroundColor, 0.15) }
    }
    // One line per level, over the row's full height (padding included), so the
    // lines of parent and child rows join and the depth is readable at a glance.
    // In a zero-size holder: lines that reach into the padding must not count
    // towards the row's height (that added a gap under every comment).
    Item {
        width: 0; height: 0
        Rectangle {
            visible: cmt.fresh
            y: -cmt.contentPadding
            width: cmt.width
            height: col.height + 2 * cmt.contentPadding
            color: Theme.rgba(Theme.highlightBackgroundColor, 0.18)
        }
        // in a thread: a thin line above every comment, starting at its own indent
        // (replies' separators don't cross the depth lines of their parents)
        Separator {
            visible: !cmt.flat
            x: Theme.horizontalPageMargin + (cmt.depth > 0 ? cmt.indent - Theme.paddingSmall : 0)
            y: -cmt.contentPadding
            width: cmt.width - x - Theme.horizontalPageMargin
            color: Theme.rgba(Theme.secondaryColor, 0.4)
        }
        Separator {
            visible: cmt.flat
            x: Theme.horizontalPageMargin
            y: col.height + cmt.contentPadding - 1
            width: cmt.width - 2 * Theme.horizontalPageMargin
            color: Theme.rgba(Theme.secondaryColor, 0.4)
        }
        Repeater {
            model: Math.min(cmt.depth, 7)
            Rectangle {
                x: Theme.horizontalPageMargin + (index + 1) * cmt.step - Theme.paddingSmall
                y: -cmt.contentPadding
                width: 2
                height: col.height + 2 * cmt.contentPadding
                color: cmt.depthColors[index % cmt.depthColors.length]
                opacity: 0.8      // the same for every row: a level keeps one colour all the way down
            }
        }
    }

    Column {
        id: col
        x: Theme.horizontalPageMargin + cmt.indent
        width: cmt.width - x - Theme.horizontalPageMargin
        spacing: Theme.paddingSmall / 2

        // Rarely shown parts are Loaders so each row builds only what it shows.
        Loader {
            active: cmt.flat
            visible: active
            width: parent.width
            sourceComponent: EmojiLabel {
                plain: comment.post ? "↳ " + comment.post.title : ""
                truncationMode: TruncationMode.Fade
                font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                color: Theme.highlightColor
            }
        }
        EmojiLabel {
            width: parent.width
            truncationMode: TruncationMode.Fade
            font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
            color: cmt.mine || cmt.fresh ? Theme.highlightColor : Theme.secondaryHighlightColor
            plain: (cmt.fresh ? qsTr("new") + " · " : "") + app.whoFlair(comment.creator)
                  + (comment.creatorId === cmt.opId && cmt.opId ? " · OP" : "")
                  + (comment.creatorIsMod ? " · mod" : "") + (comment.creatorIsAdmin ? " · admin" : "")
                  + ((cmt.notifyRev, comment.distinguished) ? " · " + qsTr("speaking as moderator") : "")
                  + (comment.creator.bot ? " · bot" : "")
                  + " · " + U.ago(comment.publishedMs) + (comment.updatedMs ? " ✎" : "")
                  + (app.settings.showScores ? " · " + comment.score : "")
                  + (comment.myVote === 1 ? " ▲" : comment.myVote === -1 ? " ▼" : "")
                  + (comment.saved ? " · ★" : "")
                  + (cmt.collapsed && comment.childCount > 0 ? " · +" + comment.childCount : "")
                  + (cmt.flat ? " · " + comment.community.qualifiedName : "")
        }
        Loader {
            active: !cmt.collapsed && cmt.filteredOut
            visible: active
            width: parent.width
            sourceComponent: BackgroundItem {
            height: Theme.itemSizeExtraSmall * 0.8
            onClicked: cmt.revealed = true
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: comment.creator.bot && app.settings.hideBots ? qsTr("Bot comment hidden — tap to show") : qsTr("Filtered comment — tap to show")
                font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                font.italic: true
                color: Theme.secondaryColor
            }
            }
        }
        MarkdownView {
            readonly property bool shown: !cmt.collapsed && !cmt.gone && !cmt.filteredOut
            visible: shown
            width: parent.width
            text: shown ? comment.body : ""
            hideImages: cmt.hideImages
            color: Theme.primaryColor
        }
        Loader {
            active: !cmt.collapsed && cmt.gone
            visible: active
            sourceComponent: Label {
                text: comment.removed ? qsTr("[removed by moderator]") : qsTr("[deleted by author]")
                font.pixelSize: app.fs(Theme.fontSizeSmall)
                font.italic: true
                color: Theme.secondaryColor
            }
        }
        Loader {
            active: !cmt.collapsed && cmt.missingReplies > 0
            visible: active
            width: parent.width
            sourceComponent: BackgroundItem {
                height: moreLabel.height + Theme.paddingSmall
                onClicked: cmt.loadMoreRequested()
                Label {
                    id: moreLabel
                    anchors.verticalCenter: parent.verticalCenter
                    text: cmt.loadingMore ? qsTr("Loading…") : qsTr("%n more replies", "", cmt.missingReplies)
                    font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                    color: Theme.highlightColor
                }
            }
        }
    }

    // Tap: the buttons (vote, reply, save, more). Long press: hides the comment and its
    // replies; a tap on a hidden one shows it again. In a list (profile, search) a tap
    // opens the thread and a long press has the buttons.
    openMenuOnPressAndHold: flat
    onClicked: {
        if (cmt.flat || cmt.collapsed) cmt.toggleCollapse()
        else if (cmt.menuOpen) cmt.closeMenu()
        else {
            cmt.openMenu()
            if (!app.settings.commentHint) {
                app.settings.commentHint = true
                app.notify(qsTr("Long press a comment to hide it and its replies"))
            }
        }
    }
    onPressAndHold: if (!cmt.flat) { app.buzz(true); cmt.toggleCollapse() }

    menu: Component { ContextMenu {
        id: commentMenu
        Item {
            visible: api.loggedIn
            width: parent ? parent.width : 0
            height: Theme.itemSizeMedium
            Row {
                anchors.centerIn: parent
                spacing: Theme.paddingLarge * 1.5
                VoteButton {
                    up: true; active: comment.myVote === 1
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: { cmt.voted(comment.myVote === 1 ? 0 : 1); commentMenu.close() }
                }
                VoteButton {
                    up: false; active: comment.myVote === -1
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: { cmt.voted(comment.myVote === -1 ? 0 : -1); commentMenu.close() }
                }
                IconButton {
                    visible: (cmt.notifyRev, !cmt.threadLocked && !comment.locked && !cmt.gone)
                    anchors.verticalCenter: parent.verticalCenter
                    icon.source: "image://theme/icon-m-message-reply"
                    onClicked: { commentMenu.close(); cmt.replyRequested() }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon.source: comment.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    onClicked: { cmt.saveRequested(); commentMenu.close() }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon.source: "image://theme/icon-m-other"
                    onClicked: { commentMenu.close(); cmt.moreActions() }
                }
            }
        }
        MenuItem { visible: !api.loggedIn; text: qsTr("More…"); onClicked: cmt.moreActions() }
    } }

    function moreActions() {
        var keys = [], labels = [], sections = {}, who = comment.creator.name
        function add(k, l) { keys.push(k); labels.push(l) }
        add("user", qsTr("View %1").arg(who))
        if (mine && !comment.removed && !comment.deleted) { add("edit", qsTr("Edit")); add("delete", qsTr("Delete")) }
        if (mine && comment.deleted) add("delete", qsTr("Restore"))
        if (app.canNotify("comment") && !gone) add("notify", app.notifyLabel("comment", comment))
        add("text", qsTr("Copy text"))
        add("link", qsTr("Copy link"))
        add("share", qsTr("Share…"))
        if (api.loggedIn && !mine) add("report", qsTr("Report"))
        if (app.canBlockUser(comment)) add("block", qsTr("Block user %1").arg(who))
        if (app.canBlockCommunity(comment)) add("blockCommunity", qsTr("Block community %1").arg(comment.community.name))
        if (canMod) {
            sections[keys.length] = qsTr("Moderator")
            add("remove", comment.removed ? qsTr("Restore comment") : qsTr("Remove comment"))
            if (api.pfAvailable("comment_lock")) add("lock", comment.locked ? qsTr("Allow replies again") : qsTr("Lock replies"))
            if (api.pfAvailable("comment_votes")) add("votes", qsTr("See who voted"))
            // only on your own comment, as a moderator (both servers' rule)
            if (mine && !gone && api.pfAvailable("comment_distinguish"))
                add("distinguish", comment.distinguished ? qsTr("Unmark as moderator comment") : qsTr("Mark as moderator comment"))
            if (!mine && app.canBanIn(comment.community))
                add("banCommunity", comment.creatorBannedFromCommunity ? qsTr("Unban %1 from community").arg(who) : qsTr("Ban %1 from community").arg(who))
        }
        if (api.isAdmin) {
            var at = keys.length
            if (!mine) add("banSite", comment.creator.banned ? qsTr("Unban %1 from instance").arg(who) : qsTr("Ban %1 from instance").arg(who))
            if (api.modCaps.purge) add("purge", qsTr("Purge comment"))
            if (api.modCaps.purge && !mine) add("purgeUser", qsTr("Purge user %1").arg(who))
            if (keys.length > at) sections[at] = qsTr("Admin")
        }
        var p = pageStack.push(Qt.resolvedUrl("../pages/SelectionPage.qml"),
                               { title: qsTr("Comment by %1").arg(who), options: keys, labels: labels, sections: sections, current: "" })
        p.selected.connect(chosen)
        return p
    }
    function chosen(k) {
        var c = comment
        if (k === "user") app.openPerson(c.creator)
        else if (k === "edit") editRequested()
        else if (k === "delete") deleteRequested()
        else if (k === "notify") app.toggleNotify("comment", c, function() { if (cmt) cmt.notifyRev++ })
        else if (k === "text") { Clipboard.text = c.body; app.notify(qsTr("Text copied")) }
        else if (k === "link") { Clipboard.text = c.apId; app.notify(qsTr("Link copied")) }
        else if (k === "share") app.commentAction(c, "send")
        else if (k === "report") reportRequested()
        else if (k === "block") app.block("user", c.creator)
        else if (k === "blockCommunity") app.block("community", c.community)
        else if (k === "remove") removeRequested()
        else if (k === "lock") {
            var lock = !c.locked
            api.pf("comment_lock", { comment_id: c.id, locked: lock }, function(err) {
                if (err) { app.fail(err); return }
                c.locked = lock
                app.notify(lock ? qsTr("Replies locked") : qsTr("Replies allowed again"))
                if (cmt) cmt.notifyRev++
            })
        }
        else if (k === "distinguish") {
            var dist = !c.distinguished
            api.pf("comment_distinguish", { comment_id: c.id, distinguished: dist }, function(err) {
                if (err) { app.fail(err); return }
                c.distinguished = dist
                app.notify(dist ? qsTr("Marked as moderator comment") : qsTr("No longer a moderator comment"))
                if (cmt) cmt.notifyRev++
            })
        }
        else if (k === "votes") pageStack.push(Qt.resolvedUrl("../pages/VotesPage.qml"), { commentId: c.id })
        else if (k === "banCommunity") app.banUser(c.creator, c.community, "community", !c.creatorBannedFromCommunity,
                                                   function(b) { c.creatorBannedFromCommunity = b; cmt.notifyRev++ })
        else if (k === "banSite") app.banUser(c.creator, null, "site", !c.creator.banned, function(b) { c.creator.banned = b; cmt.notifyRev++ })
        else if (k === "purge") app.purge("comment", c.id, qsTr("comment"))
        else if (k === "purgeUser") app.purge("person", c.creator.id, c.creator.name)
    }
}
