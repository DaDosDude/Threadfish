import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// One full-screen post for the TikTok-style "slides" view.
// Tap: open post. Double-tap: upvote. Long-press: image viewer / peek.
Item {
    id: slide
    property var post
    property bool current: false
    property bool pageActive: true      // false: another page is on top, videos pause
    signal action(string name)
    signal opened()

    readonly property bool isImage: U.isImagePost(post)
    readonly property bool hideMedia: !!post.nsfw && app.settings.blurNsfw
    readonly property bool isVideo: !isImage && app.isVideoPost(post)
    readonly property var gallery: post.gallery || []
    readonly property string media: gallery.length ? "" : isImage ? post.url : (post.thumbnail || markdown.firstImage(post.body || ""))
    // The file itself, or what the video site answered for its page (asked once the
    // slide has been on screen for a moment, not for slides flicked past).
    property string hostedSrc: ""
    readonly property string videoSrc: post.videoUrl || hostedSrc
    readonly property bool autoplay: isVideo && current && !hideMedia && app.settings.autoplaySlides
    readonly property bool videoOn: autoplay && !!videoSrc
    property bool asking: false
    Timer {
        interval: 400
        running: slide.autoplay && !slide.videoSrc && slide.pageActive && app.settings.thirdPartyVideos
        onTriggered: {
            var url = slide.post.url
            slide.asking = true
            app.resolveHosted(url, function(err, video) {
                if (typeof slide === "undefined" || !slide || slide.post.url !== url) return   // row reused or gone
                slide.asking = false
                if (!err) slide.hostedSrc = video       // on an error the play button stays
            })
        }
    }
    property bool wasCurrent: false     // load the picture once shown, keep it after
    onCurrentChanged: if (current) wasCurrent = true
    Component.onCompleted: if (current) wasCurrent = true

    Rectangle { anchors.fill: parent; color: "black" }

    // media / text
    // a fitted picture stays below the camera cutout (upright); a cropped one is background
    readonly property real cutout: (slide.width <= slide.height && typeof Screen !== "undefined" && Screen.topCutout) ? Screen.topCutout.height : 0
    MediaImage {
        id: mediaImg
        anchors.fill: parent
        anchors.topMargin: slide.isImage || slide.isVideo ? slide.cutout : 0
        readonly property bool shown: !!slide.media && !slide.hideMedia
        visible: shown
        source: shown && slide.wasCurrent ? app.imgUrl(slide.media, "full") : ""
        fillMode: slide.isImage || slide.isVideo ? Image.PreserveAspectFit : Image.PreserveAspectCrop
        playing: slide.current
        opacity: slide.isImage || slide.isVideo ? 1 : 0.35
    }
    Loader {
        id: videoLoader
        anchors.fill: parent
        active: slide.videoOn
        source: active ? "SlideVideo.qml" : ""
        onLoaded: {
            item.active = Qt.binding(function() { return slide.pageActive && Qt.application.active })
            item.source = slide.videoSrc
        }
    }
    Rectangle {
        visible: slide.isVideo && (!slide.hideMedia || !slide.media) && !slide.asking && !(videoLoader.item && videoLoader.item.playing)
        anchors.centerIn: parent
        width: Theme.itemSizeLarge; height: width; radius: width / 2
        color: Theme.rgba("black", 0.55)
        Icon { anchors.centerIn: parent; source: "image://theme/icon-l-play" }
    }
    BusyIndicator { anchors.centerIn: parent; running: slide.asking || (mediaImg.visible && mediaImg.status === Image.Loading); size: BusyIndicatorSize.Large }
    Label {
        anchors.centerIn: parent
        visible: slide.hideMedia && !!slide.media
        text: qsTr("NSFW — long-press to view")
        color: Theme.errorColor
    }
    Flickable {
        id: bodyFlick
        readonly property bool shown: !slide.isImage && !slide.isVideo && !slide.gallery.length && !!post.body
        visible: shown
        anchors { left: parent.left; right: actionCol.left; top: parent.top; bottom: info.top
                  topMargin: Theme.itemSizeLarge * 1.5; leftMargin: Theme.horizontalPageMargin }
        contentHeight: bodyView.height
        clip: true
        interactive: contentHeight > height
        MarkdownView {
            id: bodyView
            width: parent.width
            text: bodyFlick.shown ? post.body : ""
            fontSize: app.fs(Theme.fontSizeMedium)
        }
    }

    MouseArea {
        id: tapArea
        anchors.fill: parent
        property int picture: 0         // the gallery picture that was tapped
        function tap() { dblTimer.running ? (dblTimer.stop(), slide.action("upvote"), heart.flash()) : dblTimer.start() }
        onClicked: tap()
        onPressAndHold: if (slide.isImage) app.peek(post.url)
        onReleased: app.unpeek()
        Timer {
            id: dblTimer
            interval: 280
            onTriggered: {
                if (slide.gallery.length) app.openGallery(slide.gallery, tapArea.picture, post.title)
                else if (slide.isVideo) app.playPost(post)
                else if (slide.isImage) app.openImage(post.url, post.title)
                else { slide.opened(); return }
                slide.action("viewed")
            }
        }
    }

    // above the tap area, so it gets the sideways swipes
    Loader {
        anchors { fill: parent; topMargin: Math.max(Theme.itemSizeMedium, slide.cutout); bottomMargin: Theme.itemSizeLarge }
        active: slide.gallery.length > 0 && slide.wasCurrent
        sourceComponent: GalleryView {
            images: slide.gallery
            hidden: slide.hideMedia
            peek: false
            claimAlways: slide.current && slide.pageActive
            onTapped: { tapArea.picture = index; tapArea.tap() }
        }
    }

    Label {
        id: heart
        anchors.centerIn: parent
        text: "▲"
        font.pixelSize: Theme.fontSizeHuge * 2
        color: U.actionColor("upvote", Theme)
        opacity: 0
        function flash() { anim.restart() }
        SequentialAnimation on opacity {
            id: anim
            running: false
            NumberAnimation { to: 1; duration: 120 }
            PauseAnimation { duration: 300 }
            NumberAnimation { to: 0; duration: 300 }
        }
    }

    // bottom info with gradient
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: info.height + Theme.itemSizeLarge * 2
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.35; color: Theme.rgba("black", 0.55) }
            GradientStop { position: 1.0; color: Theme.rgba("black", 0.9) }
        }
    }
    Column {
        id: info
        anchors { left: parent.left; right: actionCol.left; bottom: parent.bottom
                  leftMargin: Theme.horizontalPageMargin; bottomMargin: Theme.itemSizeLarge + Theme.paddingLarge }
        spacing: Theme.paddingSmall
        BackgroundItem {
            width: parent.width
            height: Theme.itemSizeExtraSmall
            onClicked: slide.action("community")
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.paddingMedium
                Avatar { size: Theme.iconSizeSmallPlus; source: post.community.icon || ""; fallback: post.community.name }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: post.community.qualifiedName
                    color: "white"
                    font.pixelSize: app.fs(Theme.fontSizeSmall)
                    font.bold: true
                }
            }
        }
        EmojiLabel {
            width: parent.width
            plain: post.title
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            font.pixelSize: app.fs(Theme.fontSizeLarge)
            color: "white"
        }
        EmojiLabel {
            width: parent.width
            plain: post.creator.name + app.flairOf(post.creator) + " · " + U.ago(post.publishedMs)
                  + (post.url && !slide.isImage ? " · " + U.hostOf(post.url) : "")
            font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
            color: Theme.rgba("white", 0.7)
            truncationMode: TruncationMode.Fade
        }
    }

    // right action column, on a dark strip: white icons read on a white picture too
    Rectangle {
        anchors { fill: actionCol; topMargin: -Theme.paddingMedium; bottomMargin: -Theme.paddingMedium; leftMargin: -Theme.paddingSmall; rightMargin: -Theme.paddingSmall }
        radius: width / 2
        color: Theme.rgba("black", 0.5)
    }
    Column {
        id: actionCol
        anchors { right: parent.right; rightMargin: Theme.paddingMedium; bottom: parent.bottom; bottomMargin: Theme.itemSizeLarge + Theme.paddingLarge }
        spacing: Theme.paddingMedium
        // Sound: off at first, then stays as you leave it, also for the next videos.
        IconButton {
            visible: slide.isVideo
            anchors.horizontalCenter: parent.horizontalCenter
            icon.source: app.settings.muteVideos ? "image://theme/icon-m-speaker-mute" : "image://theme/icon-m-speaker"
            icon.color: "white"
            onClicked: app.settings.muteVideos = !app.settings.muteVideos
        }
        VoteButton { idleColor: "white"; up: true; active: post.myVote === 1; anchors.horizontalCenter: parent.horizontalCenter; onClicked: slide.action("upvote") }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: app.settings.showScores ? U.count(post.score) : "•"
            color: "white"
            font.pixelSize: app.fs(Theme.fontSizeSmall)
        }
        VoteButton { idleColor: "white"; up: false; active: post.myVote === -1; anchors.horizontalCenter: parent.horizontalCenter; onClicked: slide.action("downvote") }
        IconButton {
            anchors.horizontalCenter: parent.horizontalCenter
            icon.source: "image://theme/icon-m-chat"
            icon.color: "white"
            onClicked: slide.opened()
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: U.count(post.comments)
            color: "white"
            font.pixelSize: app.fs(Theme.fontSizeSmall)
        }
        IconButton {
            visible: api.loggedIn
            anchors.horizontalCenter: parent.horizontalCenter
            icon.source: post.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
            icon.color: "white"
            onClicked: slide.action("save")
        }
        IconButton {
            anchors.horizontalCenter: parent.horizontalCenter
            icon.source: post.url && !slide.isImage ? "image://theme/icon-m-website" : "image://theme/icon-m-share"
            icon.color: "white"
            onClicked: slide.action(post.url && !slide.isImage ? "open" : "send")
        }
    }
}
