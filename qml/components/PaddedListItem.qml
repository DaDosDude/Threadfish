import QtQuick 2.0
import Sailfish.Silica 1.0

// A Silica ListItem whose content sits in a padded column-like box:
// tap and long-press (menu) are the ListItem's own; nothing else is
// intercepted, so scrolling and the page-back swipe stay Silica's.
ListItem {
    id: li
    default property alias content: contentRoot.data
    property real contentPadding: 0

    contentHeight: contentRoot.height + 2 * contentPadding

    Item {
        id: contentRoot
        y: li.contentPadding
        width: li.width
        height: childrenRect.height
    }
}
