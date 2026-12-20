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
    CountBadge {
        id: badge
        anchors { right: parent.right; rightMargin: row.count > 0 ? Theme.horizontalPageMargin : 0; verticalCenter: parent.verticalCenter }
        count: row.count
    }
}
