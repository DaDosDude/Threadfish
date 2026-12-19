import QtQuick 2.0
import Sailfish.Silica 1.0

// Score with up/down buttons. Emits vote(newVote) with -1/0/1.
Row {
    id: root
    property int score
    property int myVote
    property bool showScore: true
    property bool enabledVoting: api.loggedIn
    signal vote(int newVote)

    IconButton {
        icon.source: "image://theme/icon-m-up"
        icon.width: Theme.iconSizeSmallPlus; icon.height: Theme.iconSizeSmallPlus
        width: Theme.itemSizeExtraSmall; height: Theme.itemSizeExtraSmall
        highlighted: root.myVote === 1
        enabled: root.enabledVoting
        onClicked: root.vote(root.myVote === 1 ? 0 : 1)
    }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        text: root.showScore ? root.score : "•"
        font.pixelSize: Theme.fontSizeSmall
        color: root.myVote === 1 ? Theme.highlightColor
             : root.myVote === -1 ? Theme.errorColor : Theme.secondaryColor
    }
    IconButton {
        icon.source: "image://theme/icon-m-down"
        icon.width: Theme.iconSizeSmallPlus; icon.height: Theme.iconSizeSmallPlus
        width: Theme.itemSizeExtraSmall; height: Theme.itemSizeExtraSmall
        highlighted: root.myVote === -1
        enabled: root.enabledVoting
        onClicked: root.vote(root.myVote === -1 ? 0 : -1)
    }
}
