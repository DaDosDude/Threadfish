import QtQuick 2.0
import Sailfish.Silica 1.0

// A Silica ListItem whose content sits in a padded column-like box:
// tap and long-press (menu) are the ListItem's own; nothing else is
// intercepted, so scrolling and the page-back swipe stay Silica's.
ListItem {
    id: li
    default property alias content: contentRoot.data
    property real contentPadding: 0

    // Lights up when a press turns into a long press, and stays lit with its menu.
    // Not on every touch (the row would flash whenever a scroll starts on it), and
    // without Silica's own short flash, which made a long press flicker.
    property bool held: false
    highlighted: menuOpen || held
    _showPress: highlighted
    Timer { interval: 300; running: li.pressed; onTriggered: li.held = true }
    onPressedChanged: if (!pressed) held = false

    contentHeight: contentRoot.height + 2 * contentPadding

    Item {
        id: contentRoot
        y: li.contentPadding
        width: li.width
        height: childrenRect.height
    }
}
