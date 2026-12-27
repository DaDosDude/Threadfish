import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// A post in a feed. Layout follows app.postView (per account):
//   card      - medium card: header, title, body preview, picture, buttons
//   cardfull  - card with the picture over the full width at its own height
//   smallcard - small card: no body preview, a lower picture
//   list      - thumbnail left, title + two meta lines (long-press for the menu)
// The cards have their buttons in view (ActionRow); a long press opens "more".
// Every user action is emitted as action(name); pages forward to app.postAction().
PaddedListItem {
    id: pi
    openMenuOnPressAndHold: view === "list"
    onPressAndHold: if (view !== "list") { app.buzz(true); moreActions() }
    property var post
    property bool showCommunity: true
    property string view: app.postView === "slides" ? "card" : app.postView
    signal action(string name)


    // the post's picture: the server's, the first one in its text, or a video site's (setting)
    readonly property string thumb: app.postPicture(post)
    readonly property bool full: view === "cardfull"
    // cards: a link with a picture shows it large, with the site under it (List keeps the square)
    readonly property bool bigLink: view !== "list" && !mediaSrc && !isVideo && gallery.length === 0 && !!post.url
                                    && !!pi.thumb && app.settings.showThumbnails
    function openPostUrl() { if (webLink) app.openPostLink(post.url); else app.openLink(post.url) }
    // a web page (asks first in List view); not a picture, video or fediverse link, even when
    // the server calls the post a link
    readonly property bool webLink: !!post.url && !isImage && !isVideo && gallery.length === 0 && app.webLinkTarget(post.url) !== ""
    readonly property real maxPicture: Math.max(app.width, app.height) * 0.85     // "Full card": about one screen
    readonly property bool hideMedia: !!post.nsfw && app.settings.blurNsfw
    readonly property bool isImage: U.isImagePost(post)
    readonly property bool isVideo: !isImage && app.isVideoPost(post)     // a file, or a video site's page
    readonly property var gallery: post.gallery || []
    readonly property bool bareVideo: isVideo && !pi.thumb            // no picture: a black box
    readonly property color voteColor: post.myVote === 1 ? U.actionColor("upvote", Theme)
                                     : post.myVote === -1 ? U.actionColor("downvote", Theme) : Theme.secondaryColor
    // Big media box: images and videos (their thumbnail, if there is one).
    readonly property string mediaSrc: isImage ? post.url : (isVideo ? (pi.thumb || "") : "")
    readonly property string domain: post.url && !isImage && !post.gallery ? U.hostOf(post.url).replace(/^www\./, "") : ""
    // who posted it: name, flair, and @instance in grey (Settings: Show instance names)
    readonly property string authorHtml: {
        var u = U.splitName(post.creator.qualifiedName || post.creator.name)
        return "<b>" + u.name + "</b>" + app.flairHtml(post.creator, app.fs(Theme.fontSizeExtraSmall))
               + (app.settings.showInstanceNames && u.host ? "<font color='" + Theme.secondaryColor + "'>" + u.host + "</font>" : "")
    }
    readonly property string metaLine: {
        var parts = []
        parts.push(authorHtml)
        parts.push(U.timeLine(post))
        if (domain) parts.push(domain)
        if (app.settings.showUpvotePercent && U.upvotePercent(post)) parts.push(U.upvotePercent(post))
        return parts.join(" • ")
    }
    readonly property string communityLine: {
        var c = U.splitName(post.community.qualifiedName || post.community.name)
        return "<b><font color='" + Theme.highlightColor + "'>" + c.name + "</font></b><font color='"
               + Theme.secondaryColor + "'>" + (app.settings.showInstanceNames ? c.host : "") + "</font>"
    }

    function openImage() {
        if (pi.gallery.length) app.openGallery(pi.gallery, 0, post.title)
        else if (pi.isVideo) app.playPost(post)
        else if (pi.isImage) app.openImage(post.url, post.title)
        else return
        pi.action("viewed")
    }

    // ---------------------------------------------------------------- views
    Loader {
        width: pi.width
        sourceComponent: pi.view === "list" ? listView : cardView
    }

    Component {
        id: cardView
        Column {
            width: pi.width
            spacing: Theme.paddingSmall
            Item { width: 1; height: Theme.paddingMedium }

            // header: community icon, community@host / user@host • time • domain • %
            Row {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                spacing: Theme.paddingMedium
                Avatar {
                    visible: !!pi.showCommunity
                    size: Theme.iconSizeMedium * 0.75
                    anchors.verticalCenter: parent.verticalCenter
                    source: post.community.icon || ""
                    fallback: post.community.name
                }
                Column {
                    width: parent.width - (pi.showCommunity ? Theme.iconSizeMedium * 0.75 + Theme.paddingMedium : 0)
                    Label {
                        visible: !!pi.showCommunity
                        width: parent.width
                        textFormat: Text.StyledText
                        text: pi.communityLine
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: app.fs(Theme.fontSizeSmall)
                    }
                    Label {
                        width: parent.width
                        textFormat: Text.StyledText
                        text: pi.metaLine
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        color: Theme.secondaryHighlightColor
                        font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                    }
                }
            }

            // title (+ link thumbnail on the right)
            Item {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                height: Math.max(titleLabel.height, linkThumb.active ? linkThumb.height : 0)
                EmojiLabel {
                    id: titleLabel
                    width: parent.width - (linkThumb.active ? linkThumb.width + Theme.paddingMedium : 0)
                    plain: (post.featured ? "📌 " : "") + post.title
                    wrapMode: Text.Wrap
                    color: post.read ? Theme.secondaryColor : Theme.primaryColor
                    font.pixelSize: app.fs(Theme.fontSizeMedium)
                }
                // Optional parts are Loaders: rows only build what they show,
                // which keeps delegate creation cheap while scrolling.
                Loader {
                    id: linkThumb
                    active: !pi.bigLink && !pi.mediaSrc && !pi.isVideo && !pi.gallery.length && (!!pi.thumb || !!pi.domain) && app.settings.showThumbnails
                    visible: active
                    anchors.right: parent.right
                    width: Theme.itemSizeExtraLarge || Theme.itemSizeLarge * 1.3
                    height: width * 0.75
                    sourceComponent: Rectangle {
                    radius: Theme.paddingMedium
                    color: Theme.rgba(Theme.highlightBackgroundColor, 0.15)
                    clip: true
                    Image {
                        anchors.fill: parent
                        readonly property bool shown: !pi.hideMedia && !!pi.thumb
                        visible: shown
                        source: shown ? app.imgUrl(pi.thumb, "thumb") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: width
                    }
                    Icon { anchors.centerIn: parent; visible: !pi.thumb || pi.hideMedia; source: U.kindIcon(post.kind) }
                    MouseArea { objectName: "thumbArea"; anchors.fill: parent; onClicked: pi.clicked(null) }   // the post; its link is one tap away there
                    }
                }
            }

            // a link's picture, large: the picture, then the site and address; a tap opens the link
            Loader {
                id: bigLinkBox
                active: pi.bigLink
                visible: active
                x: pi.full ? 0 : Theme.horizontalPageMargin
                width: parent.width - 2 * x
                sourceComponent: Column {
                    id: lc
                    property real seen: app.pictureRatios[pi.thumb] || 0
                    readonly property real ratio: pi.hideMedia ? 0.5625 : (seen || 0.5625)
                    Item {
                        width: lc.width
                        height: pi.view === "smallcard" ? width * 0.45
                              : pi.full ? Math.min(width * lc.ratio, pi.maxPicture) : width * 0.75
                        clip: true
                        Rectangle { anchors.fill: parent; radius: pi.full ? 0 : Theme.paddingMedium; color: Theme.rgba(Theme.highlightBackgroundColor, 0.1) }
                        Image {
                            anchors.fill: parent
                            visible: !pi.hideMedia
                            source: !pi.hideMedia ? app.imgUrl(pi.thumb, "full") : ""
                            fillMode: pi.view === "smallcard" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            asynchronous: true
                            sourceSize.width: Math.max(width, 1) * 1.5        // decoded at the size shown
                            onStatusChanged: if (status === Image.Ready && implicitWidth > 0) {
                                var r = implicitHeight / implicitWidth
                                app.pictureRatios[pi.thumb] = r
                                lc.seen = r
                            }
                        }
                        Label {
                            anchors.centerIn: parent
                            visible: pi.hideMedia
                            text: qsTr("NSFW — tap to view")
                            color: Theme.errorColor
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                    // the site and the address
                    Rectangle {
                        width: lc.width
                        height: siteCol.height + 2 * Theme.paddingSmall
                        color: Theme.rgba(Theme.highlightBackgroundColor, 0.15)
                        Icon {
                            id: siteIcon
                            x: Theme.paddingMedium
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.iconSizeSmall; height: width
                            source: "image://theme/icon-m-link"
                        }
                        Column {
                            id: siteCol
                            anchors { left: siteIcon.right; leftMargin: Theme.paddingMedium; right: parent.right; rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                            Label {
                                width: parent.width
                                text: pi.domain || U.hostOf(post.url)
                                truncationMode: TruncationMode.Fade
                                font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                                color: Theme.highlightColor
                            }
                            Label {
                                width: parent.width
                                text: post.url
                                truncationMode: TruncationMode.Fade
                                font.pixelSize: app.fs(Theme.fontSizeTiny)
                                color: Theme.secondaryColor
                            }
                        }
                    }
                }
                MouseArea {
                    objectName: "bigLinkArea"
                    anchors.fill: parent
                    onClicked: pi.hideMedia ? pi.clicked(null) : pi.openPostUrl()
                    onPressAndHold: { app.buzz(true); pi.moreActions() }
                }
            }

            // body preview box
            Loader {
                active: (pi.view === "card" || pi.view === "cardfull") && !!post.body && !pi.mediaSrc && !pi.gallery.length
                visible: active
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                sourceComponent: Rectangle {
                height: bodyText.height + 2 * Theme.paddingMedium
                radius: Theme.paddingMedium
                color: "transparent"
                border.width: 1
                border.color: Theme.rgba(Theme.secondaryColor, 0.5)
                EmojiLabel {
                    id: bodyText
                    x: Theme.paddingMedium
                    y: Theme.paddingMedium
                    width: parent.width - 2 * x
                    plain: markdown.plain(post.body, 400)
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    font.pixelSize: app.fs(Theme.fontSizeSmall)
                }
                }
            }

            // gallery: swipe through it right here, tap for the viewer
            Loader {
                active: pi.gallery.length > 0 && app.settings.showThumbnails
                visible: active
                x: pi.full ? 0 : Theme.horizontalPageMargin
                width: parent.width - 2 * x
                sourceComponent: GalleryView {
                    height: pi.view === "smallcard" ? width * 0.45 : pi.full ? Math.min(pi.maxPicture, width * Math.max(0.75, Math.min(1.3, post.imageRatio || 1))) : width * 0.75
                    onHeld: { app.buzz(true); pi.moreActions() }
                    images: pi.gallery
                    hidden: pi.hideMedia
                    fillMode: pi.view === "smallcard" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    onTapped: { app.openGallery(pi.gallery, index, post.title); pi.action("viewed") }
                }
            }

            // image
            Loader {
                active: (!!pi.mediaSrc || pi.isVideo) && app.settings.showThumbnails
                visible: active
                x: pi.full ? 0 : Theme.horizontalPageMargin
                width: parent.width - 2 * x
                // Fixed height: a box that grows when the picture arrives makes the whole list
                // jump while scrolling. "Full card" takes the size the server tells, or the one
                // seen before; only when there is none it starts square and settles once loaded.
                sourceComponent: Item {
                id: box
                property real seen: app.pictureRatios[pi.mediaSrc] || 0
                readonly property real ratio: pi.hideMedia || pi.bareVideo ? 0.5625 : post.imageRatio || seen || (pi.isVideo ? 0.5625 : 1)
                readonly property bool cut: pi.full && width * ratio > pi.maxPicture + 1     // too tall: its top, and a hint
                height: pi.view === "smallcard" ? width * 0.45 : pi.full ? Math.min(width * ratio, pi.maxPicture) : width * 0.75
                clip: true
                Rectangle { anchors.fill: parent; radius: Theme.paddingMedium; color: pi.bareVideo ? "black" : Theme.rgba(Theme.highlightBackgroundColor, 0.1) }
                Image {
                    id: img
                    anchors.fill: parent
                    source: !pi.hideMedia ? app.imgUrl(pi.mediaSrc, "full") : ""
                    sourceSize.width: width
                    fillMode: pi.view === "smallcard" || box.cut ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    verticalAlignment: box.cut ? Image.AlignTop : Image.AlignVCenter
                    asynchronous: true
                    onStatusChanged: if (status === Image.Ready && pi.full && !post.imageRatio && implicitWidth > 0) {
                        var r = implicitHeight / implicitWidth
                        app.pictureRatios[pi.mediaSrc] = r
                        box.seen = r
                    }
                }
                Rectangle {
                    visible: box.cut
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: Theme.itemSizeLarge
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.rgba("black", 0.8) }
                    }
                    Label {
                        anchors { bottom: parent.bottom; bottomMargin: Theme.paddingMedium; horizontalCenter: parent.horizontalCenter }
                        text: qsTr("Tap for the whole picture")
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: "white"
                    }
                }
                Label {
                    anchors.centerIn: parent
                    visible: pi.hideMedia && !pi.bareVideo
                    text: qsTr("NSFW — tap to view")
                    color: Theme.errorColor
                }
                Rectangle {
                    visible: pi.isVideo && (!pi.hideMedia || pi.bareVideo)
                    anchors.centerIn: parent
                    width: Theme.itemSizeMedium; height: width; radius: width / 2
                    color: Theme.rgba("black", 0.55)
                    Icon { anchors.centerIn: parent; source: "image://theme/icon-l-play" }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: pi.openImage()
                    onPressAndHold: if (pi.isImage) app.peek(post.url); else { app.buzz(true); pi.moreActions() }
                    onReleased: app.unpeek()
                    onCanceled: app.unpeek()
                }
                }
            }

            Loader {
                active: !!(post.nsfw || post.locked || post.deleted || post.removed || post.flair || post.poll || post.event)
                visible: active
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                sourceComponent: Flow {
                spacing: Theme.paddingSmall
                Tag { visible: !!post.nsfw; text: "NSFW"; warning: true }
                Tag { visible: !!post.locked; text: qsTr("locked") }
                Tag { visible: !!post.deleted; text: qsTr("deleted"); warning: true }
                Tag { visible: !!post.removed; text: qsTr("removed"); warning: true }
                Tag { visible: !!post.poll; text: qsTr("poll"); highlight: true }
                Tag { visible: !!post.event; text: qsTr("event"); highlight: true }
                Repeater {
                    model: post.flair || []
                    Tag { text: modelData.title }
                }
                }
            }

            ActionRow {
                x: Theme.horizontalPageMargin - Theme.paddingMedium
                width: parent.width - 2 * x
                post: pi.post
                fontSize: app.fs(Theme.fontSizeExtraSmall)
                onAction: {
                    if (name === "more") pi.moreActions()
                    else if (name === "comments") pi.clicked(null)
                    else pi.action(name)
                }
            }
            Separator { width: parent.width; color: Theme.rgba(Theme.secondaryColor, 0.4) }
        }
    }

    Component {
        id: listView
        // thumbnail | title, then two single meta lines; long-press for the menu
        Item {
            width: pi.width
            height: Math.max(listThumb.height, listCol.height) + 2 * Theme.paddingMedium

            Rectangle {
                id: listThumb
                readonly property bool shown: app.settings.showThumbnails
                visible: shown
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                width: shown ? Theme.itemSizeLarge : 0
                height: width
                radius: Theme.paddingSmall
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.12)
                clip: true
                Image {
                    anchors.fill: parent
                    readonly property bool shown: !pi.hideMedia && !!pi.thumb
                    visible: shown
                    source: shown ? app.imgUrl(pi.thumb, "thumb") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: width
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !pi.thumb || pi.hideMedia || pi.isVideo
                    source: pi.hideMedia ? "image://theme/icon-m-warning"
                          : pi.isVideo ? "image://theme/icon-m-play" : U.kindIcon(post.kind)
                }
                Rectangle {                     // a link: tapping the picture opens it
                    objectName: "linkMark"
                    visible: pi.webLink && !!pi.thumb && !pi.hideMedia
                    anchors { right: parent.right; bottom: parent.bottom; margins: Theme.paddingSmall / 2 }
                    width: Theme.iconSizeSmall + Theme.paddingSmall; height: width
                    radius: width / 2
                    color: Theme.rgba("black", 0.7)
                    Icon { anchors.centerIn: parent; width: Theme.iconSizeSmall; height: width; source: "image://theme/icon-m-link"; color: "white" }
                }
                Rectangle {                     // gallery: how many pictures
                    visible: pi.gallery.length > 0
                    anchors { right: parent.right; bottom: parent.bottom; margins: Theme.paddingSmall / 2 }
                    width: galleryCount.width + Theme.paddingMedium
                    height: galleryCount.height + Theme.paddingSmall / 2
                    radius: height / 2
                    color: Theme.rgba("black", 0.7)
                    Row {
                        id: galleryCount
                        anchors.centerIn: parent
                        spacing: Theme.paddingSmall / 2
                        Icon { width: Theme.fontSizeTiny * 1.2; height: width; source: "image://theme/icon-m-image"; color: "white"; anchors.verticalCenter: parent.verticalCenter }
                        Label { text: pi.gallery.length; font.pixelSize: Theme.fontSizeTiny; font.bold: true; color: "white" }
                    }
                }
                MouseArea {
                    objectName: "thumbArea"
                    anchors.fill: parent
                    onClicked: (pi.isImage || pi.isVideo || pi.gallery.length) ? pi.openImage()
                               : !post.url ? pi.clicked(null)
                               : pi.openPostUrl()
                    onPressAndHold: if (pi.isImage) app.peek(post.url)
                    onReleased: app.unpeek()
                    onCanceled: app.unpeek()
                }
            }

            Column {
                id: listCol
                anchors { left: listThumb.right; leftMargin: listThumb.shown ? Theme.paddingMedium : Theme.horizontalPageMargin
                          right: parent.right; rightMargin: Theme.horizontalPageMargin }
                y: Theme.paddingMedium
                spacing: Theme.paddingSmall / 2
                EmojiLabel {
                    width: parent.width
                    plain: (post.featured ? "📌 " : "") + post.title
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    color: post.read ? Theme.secondaryColor : Theme.primaryColor
                    font.pixelSize: app.fs(Theme.fontSizeSmall)
                }
                Label {
                    width: parent.width
                    textFormat: Text.StyledText
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                    color: Theme.secondaryColor
                    text: (pi.showCommunity ? pi.communityLine : pi.authorHtml)
                          + " • " + U.timeLine(post) + (pi.domain ? " • " + pi.domain : "")
                          + (post.nsfw ? " • <font color='" + Theme.errorColor + "'>NSFW</font>" : "")
                }
                // score, comments, and who posted it (when the line above names the community)
                Row {
                    width: parent.width
                    spacing: Theme.paddingMedium
                    StatLine {
                        id: listStats
                        showScore: app.settings.showScores
                        score: post.score; myVote: post.myVote; comments: post.comments
                        unread: post.read ? post.unreadComments : 0
                        saved: !!post.saved
                        fontSize: app.fs(Theme.fontSizeExtraSmall)
                        color: pi.voteColor
                    }
                    Label {
                        objectName: "listAuthor"
                        visible: pi.showCommunity
                        width: parent.width - listStats.width - parent.spacing
                        anchors.verticalCenter: listStats.verticalCenter
                        textFormat: Text.StyledText
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: app.fs(Theme.fontSizeExtraSmall)
                        color: Theme.secondaryColor
                        text: pi.authorHtml
                    }
                }
            }
            Separator {
                anchors.bottom: parent.bottom
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                color: Theme.rgba(Theme.secondaryColor, 0.3)
            }
        }
    }

    // ---------------------------------------------------------------- menu
    // Everything else on its own page: a long context menu can't be scrolled
    // (scrolling closes it).
    function moreActions() {
        var keys = [], labels = []
        function add(k, l) { keys.push(k); labels.push(l) }
        if (post.url) add("open", pi.gallery.length ? qsTr("View images") : pi.isImage ? qsTr("View image") : pi.isVideo ? qsTr("Play video") : qsTr("Open link"))
        if (pi.isVideo) add("browser", qsTr("Open link in browser"))
        if (pi.showCommunity) add("community", qsTr("Go to %1").arg(post.community.name))
        add("user", qsTr("View %1").arg(post.creator.name))
        if (api.loggedIn) add("read", post.read ? qsTr("Mark unread") : qsTr("Mark read"))
        if (api.loggedIn) add("hide", qsTr("Hide"))
        add("favorite", app.isFavorite(post.community) ? qsTr("Unfavourite community") : qsTr("Favourite community"))
        add("send", qsTr("Share…"))
        add("share", qsTr("Copy link"))
        if (api.loggedIn) add("crosspost", qsTr("Crosspost…"))
        if (app.canNotify("post")) add("notify", app.notifyLabel("post", post))
        if (app.canBlockUser(post)) add("blockUser", qsTr("Block user %1").arg(post.creator.name))
        if (app.canBlockCommunity(post)) add("blockCommunity", qsTr("Block community %1").arg(post.community.name))
        var sections = {}
        app.postTools(post, keys, labels, sections)
        var p = pageStack.push(Qt.resolvedUrl("../pages/SelectionPage.qml"),
                               { title: post.title, options: keys, labels: labels, sections: sections, current: "" })
        var self = pi, theUrl = post.url, community = post.community
        p.selected.connect(function(k) {
            if (k === "browser") app.openExternal(theUrl)
            else if (k === "favorite") app.toggleFavorite(community)
            else self.action(k)
        })
        return p
    }

    // List view's long press: upvote / downvote / save / more (logged out: open link, more).
    menu: view === "list" ? listMenu : null
    Component { id: listMenu; ContextMenu {
        id: postMenu
        Item {
            visible: api.loggedIn
            width: parent ? parent.width : 0
            height: Theme.itemSizeMedium
            Row {
                anchors.centerIn: parent
                spacing: Theme.paddingLarge * 2
                VoteButton {
                    objectName: "menuUpvote"
                    up: true; active: post.myVote === 1
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: { pi.action("upvote"); postMenu.close() }
                }
                VoteButton {
                    objectName: "menuDownvote"
                    up: false; active: post.myVote === -1
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: { pi.action("downvote"); postMenu.close() }
                }
                IconButton {
                    objectName: "menuSave"
                    anchors.verticalCenter: parent.verticalCenter
                    icon.source: post.saved ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    onClicked: { pi.action("save"); postMenu.close() }
                }
                IconButton {
                    objectName: "menuMore"
                    anchors.verticalCenter: parent.verticalCenter
                    icon.source: "image://theme/icon-m-other"
                    onClicked: { postMenu.close(); pi.moreActions() }
                }
            }
        }
        MenuItem { visible: !api.loggedIn && !!post.url; text: pi.isImage ? qsTr("View image") : pi.isVideo ? qsTr("Play video") : qsTr("Open link"); onClicked: pi.action("open") }
        MenuItem { visible: !api.loggedIn; text: qsTr("More…"); onClicked: pi.moreActions() }
    } }
}
