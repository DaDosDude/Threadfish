import QtQuick 2.0
import QtMultimedia 5.6

// MediaPlayer + VideoOutput with the properties the player pages use. Not
// QtMultimedia's own Video: the device's version has no "loops", and setting it
// kept every page with a video from loading at all.
Item {
    id: root
    property alias source: player.source
    property alias autoPlay: player.autoPlay
    property alias loops: player.loops
    property alias muted: player.muted
    property alias position: player.position
    property alias duration: player.duration
    property alias seekable: player.seekable
    property alias status: player.status
    property alias playbackState: player.playbackState
    property alias error: player.error
    property alias errorString: player.errorString
    property alias fillMode: output.fillMode

    function play() { player.play() }
    function pause() { player.pause() }
    function stop() { player.stop() }
    function seek(ms) { player.seek(ms) }

    MediaPlayer { id: player }
    VideoOutput {
        id: output
        anchors.fill: parent
        source: player
        fillMode: VideoOutput.PreserveAspectFit
    }
}
