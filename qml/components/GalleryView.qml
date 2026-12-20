import QtQuick 2.0
import Sailfish.Silica 1.0

// The pictures of a gallery post, one at a time: swipe sideways or use the
// arrows. The next one peeks in at the right, a badge says "2 / 5", dots below.
Item {
    id: root
    property var images: []
    property int fillMode: Image.PreserveAspectFit
    property bool peek: true            // let the next picture show at the edge
    property bool hidden: false         // NSFW: nothing loads, the tap still opens it
    property bool claimAlways: false    // Slides: the gallery fills the screen, so it owns sideways swipes
    property int currentIndex: 0
    signal tapped(int index)
    signal held()

    // A string, so nothing is rebuilt (and reset to the first picture) when the
    // post is replaced by a copy with the same pictures.
    readonly property string _key: (images || []).join("\n")
    readonly property var _list: _key ? _key.split("\n") : []
    readonly property int count: _list.length
    readonly property real itemWidth: peek && count > 1 ? width * 0.9 : width
    readonly property real step: itemWidth + Theme.paddingSmall
    on_KeyChanged: { currentIndex = 0; strip.drag = 0 }
    clip: true

    function go(by) {
        var i = Math.max(0, Math.min(count - 1, currentIndex + by))
        slide.from = strip.drag + (i - currentIndex) * step     // carry on from where the finger left it
        currentIndex = i
        slide.restart()
    }

    // Sailfish's page stack decides on sideways swipes from the page's own
    // backNavigation / forwardNavigation. Both stay on, except for the directions
    // in which this gallery has pictures, while a finger is on it.
    property Item _page: null
    property bool _noBack: false
    property bool _noForward: false
    readonly property bool _claim: count > 1 && (area.pressed || claimAlways)
    readonly property bool _wantBack: _claim && currentIndex > 0
    readonly property bool _wantForward: _claim && currentIndex < count - 1
    on_WantBackChanged: _sync()
    on_WantForwardChanged: _sync()
    Component.onCompleted: _sync()
    Component.onDestruction: _release()
    function _sync() {
        if ((_wantBack || _wantForward) && !_page) _page = pageStack.currentPage
        if (!_page) return
        if (_wantBack !== _noBack) { _page.backNavigation = !_wantBack; _noBack = _wantBack }
        if (_wantForward !== _noForward) { _page.forwardNavigation = !_wantForward; _noForward = _wantForward }
        if (!_noBack && !_noForward) _page = null
    }
    function _release() {
        if (_page && _noBack) _page.backNavigation = true
        if (_page && _noForward) _page.forwardNavigation = true
        _page = null
    }

    Item {
        id: strip
        property real drag: 0
        x: -root.currentIndex * root.step + drag
        height: parent.height
        NumberAnimation { id: slide; target: strip; property: "drag"; to: 0; duration: 180; easing.type: Easing.OutCubic }

        Repeater {
            model: root._list
            Item {
                id: cell
                x: index * root.step
                width: root.itemWidth
                height: strip.height
                // the one on screen and its neighbours; once loaded it stays
                property bool near: Math.abs(index - root.currentIndex) <= 1
                property bool wanted: false
                onNearChanged: if (near) wanted = true
                Component.onCompleted: if (near) wanted = true
                Rectangle { anchors.fill: parent; radius: Theme.paddingMedium; color: Theme.rgba(Theme.highlightBackgroundColor, 0.1) }
                MediaImage {
                    id: pic
                    anchors.fill: parent
                    visible: !root.hidden
                    source: root.hidden || !cell.wanted ? "" : app.imgUrl(modelData, "full")
                    fillMode: root.fillMode
                    playing: root.currentIndex === index
                    clip: true
                }
                BusyIndicator { anchors.centerIn: parent; running: pic.visible && pic.status === Image.Loading; size: BusyIndicatorSize.Medium }
                Label {
                    anchors.centerIn: parent
                    visible: root.hidden || pic.status === Image.Error
                    text: root.hidden ? qsTr("NSFW — tap to view") : qsTr("Could not load image")
                    font.pixelSize: Theme.fontSizeSmall
                    color: root.hidden ? Theme.errorColor : Theme.secondaryColor
                }
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        property real startX: 0
        property real startY: 0
        property bool sideways: false
        property bool moved: false      // any drag, also outwards at the first / last picture: not a tap
        preventStealing: sideways       // from then on neither the list nor the page takes it
        onPressed: { startX = mouse.x; startY = mouse.y; sideways = false; moved = false; slide.stop(); strip.drag = 0 }
        onPositionChanged: {
            var dx = mouse.x - startX, dy = mouse.y - startY
            if (Math.abs(dx) > Theme.startDragDistance / 2 || Math.abs(dy) > Theme.startDragDistance / 2) moved = true
            if (!sideways && Math.abs(dx) > Theme.startDragDistance / 2 && Math.abs(dx) > Math.abs(dy)
                    && (dx > 0 ? root.currentIndex > 0 : root.currentIndex < root.count - 1)) sideways = true
            if (sideways) strip.drag = dx
        }
        onReleased: if (sideways) root.go(Math.abs(strip.drag) < root.width / 8 ? 0 : strip.drag < 0 ? 1 : -1)
        onCanceled: { sideways = false; root.go(0) }
        onClicked: if (!moved) root.tapped(root.currentIndex)
        onPressAndHold: if (!moved) root.held()
    }

    // arrows, only where there is a picture to go to
    Repeater {
        model: [-1, 1]
        MouseArea {
            objectName: modelData < 0 ? "galleryPrev" : "galleryNext"
            visible: root.count > 1 && (modelData < 0 ? root.currentIndex > 0 : root.currentIndex < root.count - 1)
            x: modelData < 0 ? 0 : root.width - width
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.itemSizeSmall; height: Theme.itemSizeMedium
            onClicked: root.go(modelData)
            Rectangle {
                anchors.centerIn: parent
                width: Theme.itemSizeExtraSmall * 0.75; height: width; radius: width / 2
                color: Theme.rgba("black", parent.pressed ? 0.8 : 0.5)
                Icon {
                    anchors.centerIn: parent
                    source: modelData < 0 ? "image://theme/icon-m-left" : "image://theme/icon-m-right"
                    color: "white"
                }
            }
        }
    }

    // "2 / 5" with a picture icon
    Rectangle {
        visible: root.count > 1
        anchors { top: parent.top; right: parent.right; margins: Theme.paddingMedium }
        width: badge.width + 2 * Theme.paddingMedium
        height: badge.height + Theme.paddingSmall
        radius: height / 2
        color: Theme.rgba("black", 0.65)
        Row {
            id: badge
            anchors.centerIn: parent
            spacing: Theme.paddingSmall
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.iconSizeExtraSmall || Theme.iconSizeSmall; height: width
                source: "image://theme/icon-m-image"
                color: "white"
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: (root.currentIndex + 1) + " / " + root.count
                font.pixelSize: Theme.fontSizeExtraSmall
                font.bold: true
                color: "white"
            }
        }
    }
    Rectangle {
        visible: root.count > 1 && root.count <= 12
        anchors { bottom: parent.bottom; bottomMargin: Theme.paddingMedium; horizontalCenter: parent.horizontalCenter }
        width: dots.width + 2 * Theme.paddingMedium
        height: dots.height + 2 * Theme.paddingSmall
        radius: height / 2
        color: Theme.rgba("black", 0.5)
        Row {
            id: dots
            anchors.centerIn: parent
            spacing: Theme.paddingSmall
            Repeater {
                model: root.count > 1 && root.count <= 12 ? root.count : 0
                Rectangle {
                    width: Theme.paddingSmall * 1.2; height: width; radius: width / 2
                    color: index === root.currentIndex ? Theme.highlightColor : Theme.rgba("white", 0.5)
                }
            }
        }
    }
}
