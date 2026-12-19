import QtQuick 2.0
import Sailfish.Silica 1.0

BackgroundItem {
    id: row
    property string text
    property string icon
    property bool selected: false
    property int count: 0
    width: parent ? parent.width : 0
    height: Theme.itemSizeSmall
    highlighted: down || selected
    Icon {
        id: ic
        x: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        source: row.icon
        highlighted: row.highlighted
    }
    Label {
        anchors { left: ic.right; leftMargin: Theme.paddingLarge; right: badge.left; rightMargin: Theme.paddingMedium
                  verticalCenter: parent.verticalCenter }
        text: row.text
        truncationMode: TruncationMode.Fade
        color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
    }
    Rectangle {
        id: badge
        anchors { right: parent.right; rightMargin: row.count > 0 ? Theme.horizontalPageMargin : 0; verticalCenter: parent.verticalCenter }
        visible: row.count > 0
        width: row.count > 0 ? Math.max(height, badgeLabel.width + Theme.paddingMedium) : 0
        height: badgeLabel.height + Theme.paddingSmall
        radius: height / 2
        color: Theme.highlightBackgroundColor
        Label {
            id: badgeLabel
            anchors.centerIn: parent
            text: row.count
            font.pixelSize: Theme.fontSizeExtraSmall
            font.bold: true
        }
    }
}
