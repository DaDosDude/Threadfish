import QtQuick 2.0
import Sailfish.Silica 1.0

// Put inside a compose page. While there is unsent text (and the setting is
// on), the back swipe is disabled and a close button discards the draft
// after a remorse timer.
Item {
    id: guard
    property Item page
    property bool dirty: false
    readonly property bool active: dirty && app.settings.confirmDiscard
    anchors.fill: parent
    z: 100

    Binding { target: guard.page; property: "backNavigation"; value: !guard.active }

    function discard() { remorse.execute(qsTr("Discarding draft"), function() { pageStack.pop() }) }

    IconButton {
        visible: guard.active
        // top-left: Silica page headers put their title on the right
        anchors { left: parent.left; top: parent.top; topMargin: Theme.paddingMedium; leftMargin: Theme.paddingSmall }
        icon.source: "image://theme/icon-m-dismiss"
        onClicked: guard.discard()
    }
    RemorsePopup { id: remorse }
}
