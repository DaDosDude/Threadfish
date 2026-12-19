import QtQuick 2.0
import QtMultimedia 5.6

// Autoplaying, looping video for the current slide. Loaded on demand so the
// rest of the feed never touches QtMultimedia.
VideoPlayer {
    property bool active: true
    autoPlay: active
    loops: MediaPlayer.Infinite
    muted: app.settings.muteVideos
    fillMode: VideoOutput.PreserveAspectFit
    onActiveChanged: active ? play() : pause()
    readonly property bool failed: error !== MediaPlayer.NoError
    readonly property bool playing: playbackState === MediaPlayer.PlayingState
}
