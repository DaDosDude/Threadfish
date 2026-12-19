import QtQuick 2.0
import Sailfish.Silica 1.0

// One emoji, e.g. EmojiIcon { emoji: "💬"; size: 32 }: a colour picture, or
// the system's own with the "Colour emoji" setting off.
Item {
    id: root
    property string emoji
    property real size: 32
    width: size; height: size
    Image {
        anchors.fill: parent
        visible: app.settings.colorEmoji
        source: visible ? markdown.emojiUrl(root.emoji) : ""
        sourceSize.width: root.size
        smooth: true
    }
    Label {
        anchors.centerIn: parent
        visible: !app.settings.colorEmoji
        text: root.emoji
        font.pixelSize: root.size * 0.85
    }
}
