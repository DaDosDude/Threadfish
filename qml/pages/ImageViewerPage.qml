import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Full-screen image: fitted to the screen (small images are scaled up too),
// black background. Tap or a swipe up/down closes, double tap zooms in/out at
// that spot, pinch zooms, drag pans when zoomed. In a gallery a sideways swipe
// goes to the next / previous picture. Long press shows save / copy / browser.
Page {
    id: page
    property string source
    property string title
    property var images: []          // a gallery; source is images[index]
    property int index: 0
    allowedOrientations: Orientation.All
    backNavigation: zoom <= 1.01 && index === 0
    showNavigationIndicator: false

    property real zoom: 1                       // 1 = fitted to the screen
    // AnimatedImage (QMovie) plays GIFs and animated WebP; a still picture moves to
    // a plain Image, the path the thread view uses: on the device QMovie can stay
    // blank for a still WebP without reporting an error.
    property bool still: false
    readonly property Item shown: still ? stillImg : img
    readonly property bool failed: still ? stillImg.status === Image.Error : false
    readonly property bool loading: shown.status === Image.Loading || (!still && img.status === Image.Null && !!source)
    readonly property real iw: Math.max(1, shown.implicitWidth)
    readonly property real ih: Math.max(1, shown.implicitHeight)
    // The camera cutout: a tall picture is fitted below it, and a zoomed one can be moved
    // clear of it (Flickable margins). Portrait: top and bottom; landscape: the sides.
    readonly property real cutout: typeof Screen !== "undefined" && Screen.topCutout ? Screen.topCutout.height : 0
    readonly property bool upright: width <= height
    readonly property real padV: upright ? cutout : 0
    readonly property real padH: upright ? 0 : cutout
    readonly property real fit: Math.min((width - 2 * padH) / iw, (height - 2 * padV) / ih)
    readonly property real maxZoom: Math.max(4, 2 / fit)   // at least 2x the real pixels
    property bool actionsShown: false
    // swipe up/down to close (fitted only): the picture follows the finger
    property real dragY: 0
    function close() { pageStack.pop(pageStack.previousPage(page), PageStackAction.Immediate) }

    // gallery: the picture follows the finger sideways, then slides away
    property real dragX: 0
    property int _next: 0
    function step(by) {
        if (slideAway.running || index + by < 0 || index + by >= images.length) { dragX = 0; return }
        _next = index + by
        slideAway.to = by > 0 ? -width : width
        slideAway.start()
    }
    function show(i) {
        toStill.stop(); stillCheck.stop()
        still = false
        resetZoom()
        dragX = 0
        index = i
        source = U.thumb(images[i], 0)
    }
    NumberAnimation { id: slideAway; target: page; property: "dragX"; duration: 130; onStopped: page.show(page._next) }

    // zoom to z keeping the view point (vx, vy) still. Content size follows
    // zoom through bindings; only the scroll position is set here.
    function setZoom(z, vx, vy) {
        z = Math.max(1, Math.min(maxZoom, z))
        var px = (flick.contentX + vx) / Math.max(1, flick.contentWidth)
        var py = (flick.contentY + vy) / Math.max(1, flick.contentHeight)
        var cw = Math.max(flick.width, iw * fit * z), ch = Math.max(flick.height, ih * fit * z)
        zoom = z
        flick.contentX = Math.max(-padH, Math.min(cw - flick.width + padH, px * cw - vx))
        flick.contentY = Math.max(-padV, Math.min(ch - flick.height + padV, py * ch - vy))
    }
    function resetZoom() {
        zoom = 1
        flick.contentX = 0; flick.contentY = 0
    }
    onWidthChanged: resetZoom()             // rotation

    Rectangle { anchors.fill: parent; color: "black"; opacity: 1 - Math.min(0.7, Math.abs(page.dragY) / page.height * 2) }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: Math.max(width, page.iw * page.fit * page.zoom)
        contentHeight: Math.max(height, page.ih * page.fit * page.zoom)
        interactive: page.zoom > 1.01
        topMargin: page.zoom > 1.01 ? page.padV : 0
        bottomMargin: topMargin
        leftMargin: page.zoom > 1.01 ? page.padH : 0
        rightMargin: leftMargin
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        PinchArea {
            width: flick.contentWidth
            height: flick.contentHeight
            property real startZoom: 1
            onPinchStarted: { startZoom = page.zoom; page.actionsShown = false }
            onPinchUpdated: {
                var c = mapToItem(page, pinch.center.x, pinch.center.y)
                page.setZoom(startZoom * pinch.scale, c.x, c.y)
            }
            onPinchFinished: flick.returnToBounds()

            AnimatedImage {
                id: img
                anchors.centerIn: parent
                anchors.verticalCenterOffset: page.dragY
                anchors.horizontalCenterOffset: page.dragX
                width: page.iw * page.fit * page.zoom
                height: page.ih * page.fit * page.zoom
                visible: !page.still
                // Never cleared and never switched from inside its own signal:
                // destroying the QMovie while it reports its status crashed Qt 5.6.
                source: page.source
                playing: !page.still && Qt.application.active
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                smooth: !flick.moving
                cache: true
                onStatusChanged: {
                    // Qt 5.6's frame count isn't reliable for a picture that streams in, so
                    // watch it instead: a GIF stays here; anything else that hasn't moved
                    // past its first frame shortly after loading is a still.
                    if (status === Image.Error) toStill.start()
                    else if (status === Image.Ready && !page.gif) {
                        if (frameCount === 1) toStill.start()      // a still (the blank-WebP case)
                        else stillCheck.start()                    // unknown yet: watch it
                    }
                }
            }
            Image {
                id: stillImg
                anchors.centerIn: parent
                anchors.verticalCenterOffset: page.dragY
                anchors.horizontalCenterOffset: page.dragX
                width: page.iw * page.fit * page.zoom
                height: page.ih * page.fit * page.zoom
                visible: page.still
                source: page.still ? page.source : ""
                // Large pictures decode at most twice the screen size (sharp enough for
                // zooming). Only when the real size is known to be larger: a requested
                // size would also enlarge small pictures.
                readonly property int limit: Math.max(page.width, page.height) * 2
                sourceSize.width: img.implicitWidth > limit ? limit : 0
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                smooth: !flick.moving
            }

            MouseArea {
                anchors.fill: parent
                property real pressX: 0
                property real pressY: 0
                property bool swiping: false
                property bool sideways: false
                preventStealing: swiping
                onPressed: { pressX = mouse.x; pressY = mouse.y; swiping = false; sideways = false }
                onPositionChanged: {
                    if (page.zoom > 1.01 || page.actionsShown) return
                    var dx = mouse.x - pressX, dy = mouse.y - pressY
                    if (!swiping && page.images.length > 1 && Math.abs(dx) > Theme.startDragDistance && Math.abs(dx) > Math.abs(dy)
                            && !(dx > 0 && page.index === 0)) { swiping = true; sideways = true; tapTimer.stop() }
                    if (!swiping && Math.abs(dy) > Theme.startDragDistance) { swiping = true; tapTimer.stop() }
                    if (swiping && sideways) page.dragX = dx
                    else if (swiping) page.dragY = dy
                }
                onReleased: {
                    if (!swiping) return
                    if (sideways) {
                        if (Math.abs(page.dragX) > page.width / 6) page.step(page.dragX < 0 ? 1 : -1)
                        else page.dragX = 0
                        return
                    }
                    if (Math.abs(page.dragY) > page.height / 14) page.close()
                    else page.dragY = 0
                }
                onCanceled: { swiping = false; page.dragY = 0; page.dragX = 0 }
                // a single tap waits briefly to see whether a second one follows
                onClicked: if (swiping) return; else if (page.actionsShown) page.actionsShown = false; else tapTimer.restart()
                onDoubleClicked: {
                    tapTimer.stop()
                    var c = mapToItem(page, mouse.x, mouse.y)
                    if (page.zoom > 1.01) page.resetZoom()
                    else page.setZoom(2, c.x, c.y)
                }
                onPressAndHold: if (!swiping) page.actionsShown = true
            }
        }
    }
    Timer { id: tapTimer; interval: 260; onTriggered: page.close() }

    readonly property bool gif: /\.gif(\?|$)/i.test(source)
    Timer { id: toStill; interval: 0; onTriggered: page.still = true }
    Timer {
        id: stillCheck
        interval: 700
        onTriggered: if (img.currentFrame <= 0 && img.frameCount <= 1) page.still = true
    }
    // QMovie that never finishes: try the plain image instead
    Timer { interval: 10000; running: !page.still && !page.gif && img.status !== Image.Ready; onTriggered: page.still = true }

    BusyIndicator {
        anchors.centerIn: parent
        running: page.loading
        size: BusyIndicatorSize.Large
    }
    // a format the device can't decode (AVIF, HEIC, JPEG XL off Lemmy) or a dead link
    Column {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        spacing: Theme.paddingLarge
        visible: page.failed
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("Could not load image")
            color: Theme.secondaryColor
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Open in browser")
            onClicked: app.openExternal(page.source)
        }
    }

    Rectangle {
        visible: page.images.length > 1
        anchors { top: parent.top; topMargin: Math.max(Theme.itemSizeSmall, page.padV + Theme.paddingMedium); horizontalCenter: parent.horizontalCenter }
        width: counter.width + 2 * Theme.paddingLarge
        height: counter.height + Theme.paddingSmall
        radius: height / 2
        color: Theme.rgba("black", 0.6)
        Label {
            id: counter
            anchors.centerIn: parent
            text: (page.index + 1) + " / " + page.images.length
            font.pixelSize: Theme.fontSizeSmall
            color: "white"
        }
    }

    // long-press actions
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: actCol.height + 2 * Theme.paddingLarge
        visible: opacity > 0
        opacity: page.actionsShown ? 1 : 0
        Behavior on opacity { FadeAnimation {} }
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.35; color: Theme.rgba("black", 0.85) }
        }
        Column {
            id: actCol
            y: Theme.paddingLarge
            width: parent.width
            spacing: Theme.paddingMedium
            EmojiLabel {
                visible: !!page.title
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                plain: page.title
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge
                IconButton {
                    icon.source: "image://theme/icon-m-cloud-download"
                    onClicked: {
                        page.actionsShown = false
                        api.saveImage(page.source, function(err, path) {
                            if (err) app.fail(err); else app.notify(qsTr("Saved to %1").arg(path))
                        })
                    }
                }
                IconButton {
                    icon.source: "image://theme/icon-m-share"
                    onClicked: { page.actionsShown = false; app.shareLink(page.source, page.title) }
                }
                IconButton {
                    icon.source: "image://theme/icon-m-clipboard"
                    onClicked: { page.actionsShown = false; Clipboard.text = page.source; app.notify(qsTr("Link copied")) }
                }
                IconButton {
                    icon.source: "image://theme/icon-m-website"
                    onClicked: { page.actionsShown = false; app.openExternal(page.source) }
                }
            }
        }
    }
}
