import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// Score, comment count and saved mark on one line, with emoji in front.
Row {
    id: root
    property bool showScore: true
    property int score: 0
    property int myVote: 0
    property int comments: 0
    property int unread: 0          // new comments since the last visit
    property bool saved: false
    property real fontSize: Theme.fontSizeExtraSmall
    property color color: Theme.secondaryColor
    spacing: Theme.paddingSmall

    Label {
        visible: root.showScore
        anchors.verticalCenter: parent.verticalCenter
        text: (root.myVote === -1 ? "▼ " : "▲ ") + U.count(root.score) + "  "
        font.pixelSize: root.fontSize
        color: root.color
    }
    EmojiIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: root.fontSize * 1.2
        emoji: "💬"
    }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        text: U.count(root.comments) + (root.unread > 0 ? " (+" + root.unread + ")" : "")
        font.pixelSize: root.fontSize
        color: root.color
    }
    EmojiIcon {
        visible: root.saved
        anchors.verticalCenter: parent.verticalCenter
        size: root.fontSize * 1.2
        emoji: "⭐"
    }
}
