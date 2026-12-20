import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// The buttons under a post, always in view: up, score, down, comments, save, more.
// The same on every card and on the post page. Emits what was tapped:
// upvote, downvote, comments, save or more. Logged out: comments and more.
Item {
    id: root
    property var post
    property real fontSize: Theme.fontSizeSmall
    signal action(string name)

    readonly property int myVote: post ? post.myVote : 0
    readonly property int unread: post && post.read ? (post.unreadComments || 0) : 0
    height: Theme.itemSizeExtraSmall

    Row {
        id: left
        height: parent.height
        spacing: Theme.paddingSmall
        VoteButton {
            objectName: "rowUpvote"
            visible: api.loggedIn
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.itemSizeExtraSmall * 0.8; height: root.height
            up: true; active: root.myVote === 1
            onClicked: root.action("upvote")
        }
        Label {
            visible: app.settings.showScores
            anchors.verticalCenter: parent.verticalCenter
            text: (api.loggedIn ? "" : "▲ ") + U.count(root.post ? root.post.score : 0)
            font.pixelSize: root.fontSize
            color: root.myVote === 1 ? U.actionColor("upvote", Theme) : root.myVote === -1 ? U.actionColor("downvote", Theme) : Theme.secondaryColor
        }
        VoteButton {
            objectName: "rowDownvote"
            visible: api.loggedIn
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.itemSizeExtraSmall * 0.8; height: root.height
            up: false; active: root.myVote === -1
            onClicked: root.action("downvote")
        }
        Item { width: Theme.paddingMedium; height: 1 }
        BackgroundItem {
            objectName: "rowComments"
            width: comments.width + 2 * Theme.paddingMedium
            height: root.height
            onClicked: root.action("comments")
            Row {
                id: comments
                anchors.centerIn: parent
                spacing: Theme.paddingSmall
                EmojiIcon { anchors.verticalCenter: parent.verticalCenter; size: root.fontSize * 1.2; emoji: "💬" }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: U.count(root.post ? root.post.comments : 0) + (root.unread > 0 ? " (+" + root.unread + ")" : "")
                    font.pixelSize: root.fontSize
                    color: root.unread > 0 ? Theme.highlightColor : Theme.secondaryColor
                }
            }
        }
    }
    Row {
        anchors.right: parent.right
        height: parent.height
        IconButton {
            objectName: "rowSave"
            visible: api.loggedIn
            width: Theme.itemSizeExtraSmall; height: root.height
            icon.source: root.post && root.post.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
            icon.color: root.post && root.post.saved ? Theme.highlightColor : Theme.primaryColor
            onClicked: root.action("save")
        }
        IconButton {
            objectName: "rowMore"
            width: Theme.itemSizeExtraSmall; height: root.height
            icon.source: "image://theme/icon-m-other"
            onClicked: root.action("more")
        }
    }
}
