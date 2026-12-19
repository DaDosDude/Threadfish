import QtQuick 2.0
import Sailfish.Silica 1.0

Rectangle {
    property alias text: label.plain
    property bool highlight: false
    property bool warning: false
    width: label.width + 2 * Theme.paddingSmall
    height: label.height + Theme.paddingSmall / 2
    radius: Theme.paddingSmall / 2
    color: "transparent"
    border.width: 1
    border.color: warning ? Theme.errorColor : (highlight ? Theme.highlightColor : Theme.secondaryColor)
    EmojiLabel {
        id: label
        anchors.centerIn: parent
        font.pixelSize: Theme.fontSizeTiny
        color: parent.border.color
    }
}
