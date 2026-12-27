import QtQuick 2.0
import QtMultimedia 5.6
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// In-app player for direct video links (mp4/webm, imgur .gifv, pict-rs
// videos). Tap toggles the controls; anything QtMultimedia can't play
// offers the browser instead. Swipe up/down closes, like the image viewer.
Page {
    id: page
    property string source
    property string title
    property string pageUrl          // original link, for "Open in browser"
    property bool controlsShown: true
    property bool resolving: false   // asking the site where its video is
    property string failure
    allowedOrientations: Orientation.All

    property real dragY: 0
    function close() { pageStack.pop(pageStack.previousPage(page), PageStackAction.Immediate) }

    Rectangle { anchors.fill: parent; color: "black"; opacity: 1 - Math.min(0.7, Math.abs(page.dragY) / page.height * 2) }

    VideoPlayer {
        id: video
        y: page.dragY
        width: parent.width; height: parent.height
        source: page.source
        autoPlay: true
        loops: app.settings.loopVideos ? MediaPlayer.Infinite : 1
        muted: app.settings.muteVideos
        fillMode: VideoOutput.PreserveAspectFit
        onPlaybackStateChanged: if (playbackState === MediaPlayer.PlayingState) hideTimer.restart()
    }

    Timer { id: hideTimer; interval: 3000; onTriggered: if (video.playbackState === MediaPlayer.PlayingState) page.controlsShown = false }

    MouseArea {
        anchors.fill: parent
        property real pressY: 0
        property bool swiping: false
        preventStealing: swiping
        onPressed: { pressY = mouse.y; swiping = false }
        onPositionChanged: {
            var dy = mouse.y - pressY
            if (!swiping && Math.abs(dy) > Theme.startDragDistance) swiping = true
            if (swiping) page.dragY = dy
        }
        onReleased: {
            if (!swiping) return
            if (Math.abs(page.dragY) > page.height / 14) page.close()
            else page.dragY = 0
        }
        onCanceled: { swiping = false; page.dragY = 0 }
        onClicked: if (!swiping) { page.controlsShown = !page.controlsShown; if (page.controlsShown) hideTimer.restart() }
        onDoubleClicked: video.playbackState === MediaPlayer.PlayingState ? video.pause() : video.play()
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.resolving || video.status === MediaPlayer.Loading || video.status === MediaPlayer.Buffering
                 || video.status === MediaPlayer.Stalled
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        spacing: Theme.paddingLarge
        visible: !!page.failure || video.error !== MediaPlayer.NoError
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: page.failure || qsTr("Can't play this video") + (video.errorString ? "\n" + video.errorString : "")
            color: Theme.secondaryColor
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Open in browser")
            onClicked: app.openExternal(page.pageUrl || page.source)
        }
    }

    // top: title + menu actions
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: topRow.y + topRow.height + Theme.paddingMedium      // also below the camera cutout
        opacity: page.controlsShown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { FadeAnimation {} }
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.rgba("black", 0.8) }
            GradientStop { position: 1.0; color: "transparent" }
        }
        Row {
            id: topRow
            x: Theme.horizontalPageMargin
            // below the camera cutout when upright
            y: Theme.paddingMedium + (page.width <= page.height && typeof Screen !== "undefined" && Screen.topCutout ? Screen.topCutout.height : 0)
            width: parent.width - 2 * x
            EmojiLabel {
                width: parent.width - linkBtn.width - copyBtn.width
                anchors.verticalCenter: parent.verticalCenter
                plain: page.title
                truncationMode: TruncationMode.Fade
                font.pixelSize: Theme.fontSizeSmall
                color: "white"
            }
            IconButton {
                id: copyBtn
                icon.source: "image://theme/icon-m-clipboard"
                onClicked: { Clipboard.text = page.pageUrl || page.source; app.notify(qsTr("Link copied")) }
            }
            IconButton {
                id: linkBtn
                icon.source: "image://theme/icon-m-website"
                onClicked: app.openExternal(page.pageUrl || page.source)
            }
        }
    }

    // bottom: play/pause, position slider, mute, loop
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: controls.height + Theme.paddingLarge
        opacity: page.controlsShown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { FadeAnimation {} }
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.rgba("black", 0.8) }
        }
        Column {
            id: controls
            anchors.bottom: parent.bottom
            width: parent.width
            Slider {
                id: seek
                width: parent.width
                minimumValue: 0
                maximumValue: Math.max(1, video.duration)
                enabled: video.seekable
                valueText: U.clock(down ? value : video.position) + " / " + U.clock(video.duration)
                onDownChanged: if (!down) video.seek(value)
                Connections {
                    target: video
                    onPositionChanged: if (!seek.down) seek.value = video.position
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: video.muted ? "image://theme/icon-m-speaker-mute" : "image://theme/icon-m-speaker"
                    onClicked: { video.muted = !video.muted; app.settings.muteVideos = video.muted }
                }
                IconButton {
                    icon.source: video.playbackState === MediaPlayer.PlayingState ? "image://theme/icon-l-pause" : "image://theme/icon-l-play"
                    onClicked: { video.playbackState === MediaPlayer.PlayingState ? video.pause() : video.play(); hideTimer.restart() }
                }
                IconButton {
                    icon.source: "image://theme/icon-m-repeat"
                    highlighted: app.settings.loopVideos
                    onClicked: app.settings.loopVideos = !app.settings.loopVideos
                }
            }
        }
    }

    onStatusChanged: if (status === PageStatus.Deactivating) video.pause()
    // nobody watches a video in the background: pause, play continues it
    Connections { target: Qt.application; onActiveChanged: if (!Qt.application.active) video.pause() }
}
