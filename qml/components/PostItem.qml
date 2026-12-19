import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// A post in a feed. Layout follows app.postView (per account):
//   card      - Sync large card: header, title, body preview, image, action bar
//   smallcard - card without body preview, compact image
//   list      - thumbnail left, title + two meta lines (long-press for the menu)
// Every user action is emitted as action(name); pages forward to app.postAction().
PaddedListItem {
    id: pi
    // No press highlight, as with comments: the row would light up whenever a scroll
    // starts on it. The long-press menu still marks its row.
    highlighted: menuOpen
    property var post
    property bool showCommunity: true
    property string view: app.postView === "slides" ? "card" : app.postView
    signal action(string name)


    readonly property bool hideMedia: !!post.nsfw && app.settings.blurNsfw
    readonly property bool isImage: U.isImagePost(post)
    readonly property bool isVideo: !isImage && app.isVideoPost(post)     // a file, or a video site's page
    readonly property var gallery: post.gallery || []
    readonly property bool bareVideo: isVideo && !post.thumbnail            // no picture: a black box
    readonly property color voteColor: post.myVote === 1 ? U.actionColor("upvote", Theme)
                                     : post.myVote === -1 ? U.actionColor("downvote", Theme) : Theme.secondaryColor
    // Big media box: images and videos (their thumbnail, if there is one).
    readonly property string mediaSrc: isImage ? post.url : (isVideo ? (post.thumbnail || "") : "")
    readonly property string domain: post.url && !isImage && !post.gallery ? U.hostOf(post.url).replace(/^www\./, "") : ""
    readonly property string metaLine: {
        var parts = []
        var u = U.splitName(post.creator.qualifiedName || post.creator.name)
        parts.push("<b>" + u.name + "</b><font color='" + Theme.secondaryColor + "'>" + (app.settings.showInstanceNames ? u.host : "") + "</font>")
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
                    active: !pi.mediaSrc && !pi.isVideo && !pi.gallery.length && (!!post.thumbnail || !!pi.domain) && app.settings.showThumbnails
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
                        readonly property bool shown: !pi.hideMedia && !!post.thumbnail
                        visible: shown
                        source: shown ? app.imgUrl(post.thumbnail, "thumb") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: width
                    }
                    Icon { anchors.centerIn: parent; visible: !post.thumbnail || pi.hideMedia; source: U.kindIcon(post.kind) }
                    MouseArea { objectName: "thumbArea"; anchors.fill: parent; onClicked: pi.clicked(null) }   // the post; its link is one tap away there
                    }
                }
            }

            // body preview box
            Loader {
                active: pi.view === "card" && !!post.body && !pi.mediaSrc && !pi.gallery.length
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
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                sourceComponent: GalleryView {
                    height: pi.view === "smallcard" ? width * 0.45 : width * 0.75
                    images: pi.gallery
                    hidden: pi.hideMedia
                    fillMode: pi.view === "smallcard" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    onTapped: app.openGallery(pi.gallery, index, post.title)
                }
            }

            // image
            Loader {
                active: (!!pi.mediaSrc || pi.isVideo) && app.settings.showThumbnails
                visible: active
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                // Fixed height: a box that grows when the picture arrives makes
                // the whole list jump while scrolling.
                sourceComponent: Item {
                height: pi.view === "smallcard" ? width * 0.45 : width * 0.75
                clip: true
                Rectangle { anchors.fill: parent; radius: Theme.paddingMedium; color: pi.bareVideo ? "black" : Theme.rgba(Theme.highlightBackgroundColor, 0.1) }
                Image {
                    id: img
                    anchors.fill: parent
                    source: !pi.hideMedia ? app.imgUrl(pi.mediaSrc, "full") : ""
                    sourceSize.width: width
                    fillMode: pi.view === "smallcard" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    asynchronous: true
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
                    onPressAndHold: if (pi.isImage) app.peek(post.url)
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

            // score, comments, saved: one line of text (votes and the rest: long-press menu)
            StatLine {
                x: Theme.horizontalPageMargin
                showScore: app.settings.showScores
                score: post.score; myVote: post.myVote; comments: post.comments
                unread: post.read ? post.unreadComments : 0
                saved: !!post.saved
                fontSize: app.fs(Theme.fontSizeExtraSmall)
                color: pi.voteColor
            }
            Item { width: 1; height: Theme.paddingSmall }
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
                    readonly property bool shown: !pi.hideMedia && !!post.thumbnail
                    visible: shown
                    source: shown ? app.imgUrl(post.thumbnail, "thumb") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: width
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !post.thumbnail || pi.hideMedia || pi.isVideo
                    source: pi.hideMedia ? "image://theme/icon-m-warning"
                          : pi.isVideo ? "image://theme/icon-m-play" : U.kindIcon(post.kind)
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
                    onClicked: (pi.isImage || pi.isVideo || pi.gallery.length) ? pi.openImage() : pi.clicked(null)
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
                    text: (pi.showCommunity ? pi.communityLine : "<b>" + U.splitName(post.creator.name).name + "</b>")
                          + " • " + U.timeLine(post) + (pi.domain ? " • " + pi.domain : "")
                          + (post.nsfw ? " • <font color='" + Theme.errorColor + "'>NSFW</font>" : "")
                }
                StatLine {
                    showScore: app.settings.showScores
                    score: post.score; myVote: post.myVote; comments: post.comments
                    unread: post.read ? post.unreadComments : 0
                    saved: !!post.saved
                    fontSize: app.fs(Theme.fontSizeExtraSmall)
                    color: pi.voteColor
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

    // Long press: upvote / downvote / save / more (logged out: open link, more).
    menu: Component { ContextMenu {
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
