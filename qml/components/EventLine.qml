import QtQuick 2.0
import Sailfish.Silica 1.0

// A wrapping text line with an emoji in front.
Item {
    id: root
    property alias emoji: icon.emoji
    property alias text: label.text
    property alias font: label.font
    property alias color: label.color
    property alias wrapMode: label.wrapMode
    width: parent ? parent.width : 0
    height: Math.max(icon.height, label.height)
    EmojiIcon { id: icon; size: Theme.iconSizeSmall }
    Label {
        id: label
        anchors { left: icon.right; leftMargin: Theme.paddingSmall; right: parent.right }
    }
}
