import QtQuick 2.0
import "Utils.js" as U

// Image that only pays for AnimatedImage when the file is a GIF: stills are
// decoded asynchronously at screen size (AnimatedImage decodes full size).
Item {
    id: root
    property string source
    property int fillMode: Image.PreserveAspectFit
    property bool playing: true
    // a GIF moves only while it can be seen: not with the app in the background or a page on top
    readonly property bool _moving: playing && visible && Qt.application.active
    readonly property int status: loader.item ? loader.item.status : Image.Null
    readonly property bool animated: /\.gif(\?|$)/i.test(source)

    Loader {
        id: loader
        anchors.fill: parent
        sourceComponent: root.animated ? anim : still
    }
    Component {
        id: still
        Image {
            source: root.source
            fillMode: root.fillMode
            asynchronous: true
            sourceSize.width: Math.max(root.width, 1) * 1.5
        }
    }
    Component {
        id: anim
        AnimatedImage {
            source: root.source
            fillMode: root.fillMode
            asynchronous: true
            playing: root._moving
        }
    }
}
