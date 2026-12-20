import QtQuick 2.0
import Sailfish.Silica 1.0

// A number in a rounded box: unread items. Nothing (and no width) at 0.
Rectangle {
    id: root
    property int count: 0
    visible: count > 0
    width: count > 0 ? Math.max(height, label.width + Theme.paddingMedium) : 0
    height: label.height + Theme.paddingSmall
    radius: height / 2
    color: Theme.highlightBackgroundColor
    Label {
        id: label
        anchors.centerIn: parent
        text: root.count
        font.pixelSize: Theme.fontSizeExtraSmall
        font.bold: true
    }
}
