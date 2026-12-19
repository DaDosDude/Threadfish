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
    // No press highlight: the row lit up whenever a scroll started on it. The
    // long-press menu still marks its row.
    highlighted: menuOpen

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
        Label {
            width: parent.width
            truncationMode: TruncationMode.Fade
            font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
            color: cmt.mine ? Theme.highlightColor : Theme.secondaryHighlightColor
            text: app.who(comment.creator)
                  + (comment.creatorId === cmt.opId && cmt.opId ? " · OP" : "")
                  + (comment.creatorIsMod ? " · mod" : "") + (comment.creatorIsAdmin ? " · admin" : "")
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

    onClicked: cmt.toggleCollapse()

    menu: Component { ContextMenu {
        MenuItem {
            visible: api.loggedIn
            text: comment.myVote === 1 ? qsTr("Remove upvote") : qsTr("Upvote")
            onClicked: cmt.voted(comment.myVote === 1 ? 0 : 1)
        }
        MenuItem {
            visible: api.loggedIn
            text: comment.myVote === -1 ? qsTr("Remove downvote") : qsTr("Downvote")
            onClicked: cmt.voted(comment.myVote === -1 ? 0 : -1)
        }
        MenuItem {
            visible: api.loggedIn && !cmt.threadLocked && !comment.locked && !cmt.gone
            text: qsTr("Reply")
            onClicked: cmt.replyRequested()
        }
        MenuItem {
            visible: api.loggedIn
            text: comment.saved ? qsTr("Unsave") : qsTr("Save")
            onClicked: cmt.saveRequested()
        }
        MenuItem {
            visible: app.canNotify("comment") && !cmt.gone
            text: (cmt.notifyRev, app.notifyLabel("comment", comment))
            onClicked: app.toggleNotify("comment", comment, function() { if (cmt) cmt.notifyRev++ })
        }
        MenuItem {
            text: qsTr("View %1").arg(comment.creator.name)
            onClicked: app.openPerson(comment.creator)
        }
        MenuItem {
            visible: cmt.mine && !comment.removed
            text: comment.deleted ? qsTr("Restore") : qsTr("Edit")
            onClicked: comment.deleted ? cmt.deleteRequested() : cmt.editRequested()
        }
        MenuItem {
            visible: cmt.mine && !comment.deleted && !comment.removed
            text: qsTr("Delete")
            onClicked: cmt.deleteRequested()
        }
        MenuItem {
            visible: cmt.canMod
            text: comment.removed ? qsTr("Restore (mod)") : qsTr("Remove (mod)")
            onClicked: cmt.removeRequested()
        }
        MenuItem {
            visible: cmt.canMod && !cmt.mine
            text: qsTr("Ban %1 from community").arg(comment.creator.name)
            onClicked: app.banUser(comment.creator, comment.community, "community", true)
        }
        MenuItem {
            visible: api.isAdmin && !cmt.mine
            text: qsTr("Ban %1 from instance").arg(comment.creator.name)
            onClicked: app.banUser(comment.creator, null, "site", true)
        }
        MenuItem {
            visible: api.isAdmin && !!api.modCaps.purge
            text: qsTr("Purge comment")
            onClicked: app.purge("comment", comment.id, qsTr("comment"))
        }
        MenuItem {
            visible: api.loggedIn && !cmt.mine
            text: qsTr("Report")
            onClicked: cmt.reportRequested()
        }
        MenuItem {
            text: qsTr("Copy text")
            onClicked: Clipboard.text = comment.body
        }
        MenuItem {
            text: qsTr("Share…")
            onClicked: app.commentAction(comment, "send")
        }
        MenuItem {
            text: qsTr("Copy link")
            onClicked: { Clipboard.text = comment.apId; app.notify(qsTr("Link copied")) }
        }
    } }
}
