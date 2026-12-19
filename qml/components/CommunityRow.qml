import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

BackgroundItem {
    id: row
    property var community
    property bool favorite: false
    width: parent ? parent.width : 0
    height: Theme.itemSizeSmall
    Avatar {
        id: av
        x: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.iconSizeSmallPlus
        source: community.icon || ""
        fallback: community.name
    }
    Column {
        anchors { left: av.right; leftMargin: Theme.paddingMedium; right: star.left; rightMargin: Theme.paddingSmall
                  verticalCenter: parent.verticalCenter }
        EmojiLabel {
            width: parent.width
            plain: community.title || community.name
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeSmall
            color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
        }
        Label {
            width: parent.width
            text: community.qualifiedName + (community.moderated ? " · " + qsTr("mod") : "")
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeTiny
            color: Theme.secondaryColor
        }
    }
    IconButton {
        id: star
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        icon.source: row.favorite ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
        icon.width: Theme.iconSizeSmallPlus
        icon.height: Theme.iconSizeSmallPlus
        onClicked: app.toggleFavorite(row.community)
    }
}
