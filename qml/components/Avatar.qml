import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// Round avatar with a letter fallback.
Item {
    id: root
    property string source
    property string fallback: "?"
    property real size: Theme.iconSizeMedium
    property bool always: false      // profile headers etc. ignore the "show avatars" setting
    readonly property bool shown: always || app.settings.showAvatars
    width: size
    height: size

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.3)
        visible: img.status !== Image.Ready
        Label {
            anchors.centerIn: parent
            text: (root.fallback || "?").charAt(0).toUpperCase()
            font.pixelSize: root.size * 0.5
            color: Theme.highlightColor
        }
    }
    Image {
        id: img
        anchors.fill: parent
        source: root.shown ? U.thumb(root.source, 128) : ""
        sourceSize.width: root.size
        sourceSize.height: root.size
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }
    // Circular mask without OpacityMask (QtGraphicalEffects isn't allowed in harbour).
    ShaderEffect {
        anchors.fill: parent
        visible: img.status === Image.Ready
        property variant src: img
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D src;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 d = qt_TexCoord0 - vec2(0.5);
                lowp float a = 1.0 - smoothstep(0.24, 0.25, dot(d, d));
                gl_FragColor = texture2D(src, qt_TexCoord0) * a * qt_Opacity;
            }"
    }
}
