import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    property int postId: post ? post.id : 0
    property var post: null
    property var focusComment: null         // thread view rooted here
    signal postEdited(var post)

    property string sort: {
        var v = app.pref("defaultCommentSort")
        return v && api.commentSorts.indexOf(v) >= 0 ? v : (api.commentSorts.length ? api.commentSorts[0] : "Hot")
    }
    property var items: []
    property var collapsed: ({})
    property var missing: ({})
    property int stateRev: 0
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false
    property int postRev: 0
    property int loadingMoreFor: 0
    property int loadGen: 0
    property var crossPosts: []
    // the post's picture: the server's, the first one in its text, or a video site's (setting)
    readonly property string thumb: (page.postRev, app.postPicture(post))
    // Comments newer than the previous visit are marked; 0 = never opened before. Kept while
    // the page is open, so a refresh doesn't take the marks away.
    property real previousVisit: -1
    function noteVisit(list) {
        if (previousVisit < 0) previousVisit = app.lastVisit(postId)
        var newest = Date.now()                 // a phone clock that runs behind mustn't make read ones new
        for (var i = 0; i < list.length; i++) newest = Math.max(newest, list[i].publishedMs || 0)
        app.visitedThread(postId, newest)
    }
    function isNew(c) { return previousVisit > 0 && c.publishedMs > previousVisit && !api.isMine(c.creatorId) }
    // The comments of the cross-posts follow under this post's own, per community, like on
    // PieFed's website. They load when the end comes near. source: 0 = this post, n = more[n - 1].
    property var more: []
    property int source: 0
    function setMore(list) {
        var blocked = {}, mine = (api.site && api.site.blocks && api.site.blocks.communities) || []
        for (var b = 0; b < mine.length; b++) blocked[mine[b].id] = true
        more = list.filter(function(x) { return x.id !== postId && x.comments > 0 && !blocked[x.community.id] })
                   .sort(function(a, b) { return b.comments - a.comments })
        if (exhausted && source === 0) nextSource()         // our own comments were in first
    }
    function nextSource() {
        if (focusComment || source >= more.length) { exhausted = true; return }
        source++
        nextPage = ""; exhausted = false
        fillTimer.restart()
    }
    // A short list is at its end already, so no scrolling will ask for the rest.
    Timer {
        id: fillTimer
        interval: 50
        onTriggered: if (list.contentHeight - list.contentY - list.height < list.height * 1.5) page.loadMore()
    }
    readonly property bool canMod: !!post && api.loggedIn && api.canModerate(post.community.id)
    readonly property bool mine: !!post && api.isMine(post.creatorId)

    // ---- loading ----
    function loadPost() {
        api.getPost(postId, function(err, p) {
            if (err) { app.fail(err); return }
            crossPosts = p.crossPosts || []
            app.markOpened(p)       // before it goes to the feed: this copy still says unread
            post = p
            postRev++
            if (more.length === 0) setMore(crossPosts)
            page.postEdited(p)
            page.keepSnapshot()
        })
    }

    function reloadComments() {
        model.clear(); items = []; collapsed = {}; missing = {}
        nextPage = ""; exhausted = false; source = 0
        loading = false; loadGen++         // drop replies for the previous sort/thread
        loadMore()
    }

    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        var from = source
        api.getComments(from > 0 ? more[from - 1].id : postId, sort, nextPage, focusComment ? focusComment.id : 0, function(err, res) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); nextSource(); return }
            var before = items.length
            if (from === 0 && !focusComment) noteVisit(res.items)
            var known = {}
            for (var k = 0; k < items.length; k++) known[items[k].id] = true
            var list = res.items
            if (focusComment && !known[focusComment.id] && !(list.length && list[0].id === focusComment.id)) {
                var hasFocus = false
                for (var f = 0; f < list.length; f++) if (list[f].id === focusComment.id) hasFocus = true
                if (!hasFocus) list = [focusComment].concat(list)
            }
            var fold = app.settings.collapseReplies && !focusComment
            for (var i = 0; i < list.length; i++) {
                if (known[list[i].id]) continue
                if (fold && list[i].depth === 0 && list[i].childCount > 0) collapsed[list[i].id] = true
                items.push(list[i])
                model.append({ i: items.length - 1, rev: 0, src: from })
            }
            nextPage = res.nextPage
            // done: no next page, or one with nothing new in it
            if (!res.nextPage || items.length === before) nextSource()
            else fillTimer.restart()
            recomputeMissing()
            page.keepSnapshot()
            if (page.placeComment && page.keepPlace) {
                page.holdPlace()
                if (page.rowOf(page.placeComment) < 0) {        // not loaded yet: a few more pages at most
                    if (++page.placeTries < 6 && !page.exhausted) loadMore()
                    else { page.placeComment = 0; page.placeY = 0; page.holdPlace() }      // gone: the top of the post
                }
            }
        })
    }

    // Replies the server reported (child_count) but didn't send (depth cap).
    function recomputeMissing() {
        var loaded = {}
        for (var i = 0; i < items.length; i++) {
            var parts = items[i].path.split(".")
            for (var j = 1; j < parts.length - 1; j++)
                loaded[parts[j]] = (loaded[parts[j]] || 0) + 1
        }
        var m = {}
        for (var k = 0; k < items.length; k++) {
            var c = items[k]
            var miss = c.childCount - (loaded[c.id] || 0)
            if (miss > 0) m[c.id] = miss
        }
        missing = m
        stateRev++
    }

    function loadReplies(c) {
        loadingMoreFor = c.id
        api.getComments(c.postId || postId, sort, "", c.id, function(err, res) {
            loadingMoreFor = 0
            if (err) { app.fail(err); return }
            // Drop c's current subtree from the model, then insert the fresh one.
            var row = -1
            for (var j = 0; j < model.count; j++) if (items[model.get(j).i].id === c.id) { row = j; break }
            if (row < 0) return
            while (row + 1 < model.count && items[model.get(row + 1).i].path.indexOf(c.path + ".") === 0)
                model.remove(row + 1)
            var at = row + 1, from = model.get(row).src
            for (var i = 0; i < res.items.length; i++) {
                var n = res.items[i]
                if (n.id === c.id || n.path.indexOf(c.path + ".") !== 0) continue
                items.push(n)
                model.insert(at++, { i: items.length - 1, rev: 0, src: from })
            }
            recomputeMissing()
        })
    }

    function hidden(c) {
        var parts = c.path.split(".")
        for (var i = 1; i < parts.length - 1; i++)
            if (collapsed[parts[i]]) return true
        return false
    }

    function toggle(c) {
        var m = collapsed
        if (m[c.id]) delete m[c.id]; else m[c.id] = true
        collapsed = m
        stateRev++
    }

    function rowOf(id) {
        for (var j = 0; j < model.count; j++) if (items[model.get(j).i].id === id) return j
        return -1
    }
    function bump(row) { if (row >= 0) model.setProperty(row, "rev", model.get(row).rev + 1) }

    // ---- comment actions ----
    function voteComment(c, newVote) {
        var old = c.myVote
        c.score = U.rescore(c.score, old, newVote); c.myVote = newVote; bump(rowOf(c.id))
        api.voteComment(c.id, newVote, function(err) {
            // rows may have moved meanwhile: look the comment up again
            if (err) { c.score = U.rescore(c.score, newVote, old); c.myVote = old; bump(rowOf(c.id)); app.fail(err) }
        })
    }

    function saveComment(c) {
        app.commentAction(c, "save", function() { bump(rowOf(c.id)) })
    }

    function reply(parent) {
        var d = pageStack.push(Qt.resolvedUrl("ComposeCommentPage.qml"),
                               { postId: parent && parent.postId ? parent.postId : page.postId, parentComment: parent || null })
        d.done.connect(function(c) {
            var at = 0, from = 0
            if (parent) {
                var prow = rowOf(parent.id)
                at = prow + 1
                if (prow >= 0) from = model.get(prow).src
                while (at < model.count && items[model.get(at).i].path.indexOf(parent.path + ".") === 0) at++
                if (collapsed[parent.id]) toggle(parent)
            }
            items.push(c)
            model.insert(at, { i: items.length - 1, rev: 0, src: from })
            if (post && from === 0) { post.comments++; postRev++ }
        })
    }

    function editComment(c) {
        var d = pageStack.push(Qt.resolvedUrl("ComposeCommentPage.qml"), { postId: c.postId || page.postId, editing: c })
        d.done.connect(function(fresh) {
            c.body = fresh.body; c.updatedMs = fresh.updatedMs || Date.now(); bump(rowOf(c.id))
        })
    }

    function deleteComment(c, row) {
        var restore = c.deleted
        var run = function() {
            api.deleteComment(c.id, !restore, function(err) {
                if (err) { app.fail(err); return }
                c.deleted = !restore; bump(rowOf(c.id))
            })
        }
        if (restore) run(); else row.remorseDelete(run)
    }

    function askReason(title, label, required, cb) {
        var d = pageStack.push(Qt.resolvedUrl("../components/TextInputPage.qml"),
                               { title: title, label: label, required: required })
        d.accepted.connect(function() { cb(d.value) })
    }

    function reportComment(c) {
        askReason(qsTr("Report comment"), qsTr("Reason"), true, function(reason) {
            api.reportComment(c.id, reason, function(err) { if (err) app.fail(err); else app.notify(qsTr("Reported")) })
        })
    }

    function removeComment(c) {
        askReason(c.removed ? qsTr("Restore comment") : qsTr("Remove comment"), qsTr("Reason (mod log)"), false, function(reason) {
            api.removeComment(c.id, !c.removed, reason, function(err) {
                if (err) { app.fail(err); return }
                c.removed = !c.removed; bump(rowOf(c.id))
            })
        })
    }

    // Everything the pull-down menu doesn't hold, on its own page (scrolls; a long
    // pull-down menu doesn't fit).
    function moreActions() {
        if (!post) return
        var keys = [], labels = []
        function add(k, l) { keys.push(k); labels.push(l) }
        add("community", qsTr("Go to %1").arg(post.community.name))
        add("browser", qsTr("Open in browser"))
        add("share", qsTr("Share…"))
        add("copy", qsTr("Copy link"))
        if (api.loggedIn) add("crosspost", qsTr("Crosspost…"))
        if (page.mine && !post.deleted) add("edit", qsTr("Edit"))
        if (page.mine && !post.removed) add("delete", post.deleted ? qsTr("Restore") : qsTr("Delete"))
        if (api.loggedIn && !page.mine) add("report", qsTr("Report"))
        if (app.canNotify("post")) add("notify", app.notifyLabel("post", post))
        if (app.canBlockUser(post)) add("blockUser", qsTr("Block user %1").arg(post.creator.name))
        if (app.canBlockCommunity(post)) add("blockCommunity", qsTr("Block community %1").arg(post.community.name))
        var sections = {}
        app.postTools(post, keys, labels, sections)
        var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"), { title: qsTr("More"), options: keys, labels: labels, sections: sections, current: "" })
        p.selected.connect(page.postMore)
        return p
    }
    function postMore(k) {
        if (k === "community") app.openCommunity(post.community)
        else if (k === "browser") app.openExternal(post.apId)
        else if (k === "share") app.shareLink(post.apId, post.title)
        else if (k === "copy") { Clipboard.text = post.apId; app.notify(qsTr("Link copied")) }
        else if (k === "crosspost") app.crosspost(post)
        else if (k === "edit") {
            var d = pageStack.push(Qt.resolvedUrl("ComposePostPage.qml"), { editing: post, community: post.community })
            d.done.connect(function(p) { page.post = p; page.postRev++; page.postEdited(p) })
        }
        else if (k === "delete") {
            var del = !post.deleted
            var go = function() { page.postFlag(function(cb) { api.deletePost(post.id, del, cb) }, "deleted", del) }
            if (del) remorse.execute(qsTr("Deleting post"), go); else go()
        }
        else if (k === "report")
            page.askReason(qsTr("Report post"), qsTr("Reason"), true, function(reason) {
                api.reportPost(post.id, reason, function(err) { if (err) app.fail(err); else app.notify(qsTr("Reported")) })
            })
        else app.postAction(post, k, function() { postRev++; page.postEdited(post) }, function() { app.closePage(page) })
    }

    // Jump between top-level comments (Sync's comment navigation button).
    function jumpTopLevel(dir) {
        var cur = list.indexAt(10, list.contentY + Theme.itemSizeSmall)
        if (cur < 0) cur = dir > 0 ? -1 : model.count
        for (var r = cur + dir; r >= 0 && r < model.count; r += dir) {
            var c = items[model.get(r).i]
            if ((c.depth || 0) === 0 && !hidden(c)) {
                list.positionViewAtIndex(r, ListView.Beginning)
                return
            }
        }
        if (dir < 0) list.scrollToTop()
    }

    // ---- post actions ----
    function votePost(newVote) {
        var old = post.myVote
        post.score = U.rescore(post.score, old, newVote); post.myVote = newVote; postRev++
        api.votePost(post.id, newVote, function(err) {
            if (err) { post.score = U.rescore(post.score, newVote, old); post.myVote = old; postRev++; app.fail(err) }
            else page.postEdited(post)
        })
    }

    function postFlag(call, key, value, okText) {
        call(function(err) {
            if (err) { app.fail(err); return }
            post[key] = value; postRev++
            page.postEdited(post)
            if (okText) app.notify(okText)
        })
    }

    // ---- where you are in the post ----
    // Until you scroll yourself, the view stays where it should be while pictures load and the
    // post's height changes: at the top, or at the place you had when you last left the post.
    property bool keepPlace: true
    property real placeY: 0                 // how far into the post itself
    property int placeComment: 0            // or: this comment at the top
    property int placeTries: 0              // pages loaded to find it
    function holdPlace() {
        if (!keepPlace || list.moving || list.dragging) return
        if (placeComment) {         // held there while the post above it still grows
            var r = rowOf(placeComment)
            if (r >= 0) list.positionViewAtIndex(r, ListView.Beginning)
            return
        }
        list.contentY = list.originY + placeY
    }
    function rememberPlace() {
        if (focusComment || !postId) return
        var top = list.indexAt(list.width / 2, list.contentY + Theme.paddingSmall)
        if (top >= 0 && top < model.count) app.setPostPlace(postId, { commentId: items[model.get(top).i].id })
        else if (list.contentY - list.originY > Theme.itemSizeLarge) app.setPostPlace(postId, { y: list.contentY - list.originY })
        else app.setPostPlace(postId, null)
    }
    // the post and the comments loaded so far, for opening it again (app.keepPost)
    function keepSnapshot() {
        if (focusComment || !postId || !post) return
        var rows = []
        for (var r = 0; r < model.count; r++) rows.push({ i: model.get(r).i, src: model.get(r).src })
        app.keepPost(postId, { snap: { post: post, crossPosts: crossPosts, more: more, source: source, items: items,
                                       rows: rows, collapsed: collapsed, missing: missing, nextPage: nextPage,
                                       exhausted: exhausted, sort: sort } })
    }
    function restoreSnapshot(s) {
        post = s.post; crossPosts = s.crossPosts; more = s.more; source = s.source
        items = s.items; collapsed = s.collapsed; missing = s.missing
        nextPage = s.nextPage; exhausted = s.exhausted
        model.clear()
        for (var r = 0; r < s.rows.length; r++) model.append({ i: s.rows[r].i, rev: 0, src: s.rows[r].src })
        postRev++
    }
    // kept whenever scrolling stops (by the time the page is destroyed its list is gone)
    Timer { id: placeTimer; interval: 400; onTriggered: page.rememberPlace() }

    Component.onCompleted: {
        var been = focusComment ? null : app.postPlaces[postId]
        var place = been && been.place
        if (place) { placeComment = place.commentId || 0; placeY = place.y || 0 }
        if (been && been.snap && been.snap.sort === sort) {     // as it was: no server request
            restoreSnapshot(been.snap)
            holdPlace()
            return
        }
        loadPost()
        reloadComments()
    }

    ListModel { id: model }

    RemorsePopup { id: remorse }

    SilicaListView {
        cacheBuffer: height     // lay out comments a screen ahead
        id: list
        pressDelay: 0       // galleries in the rows need the touch before the page does
        anchors.fill: parent
        model: model

        PullDownMenu {
            // Short on purpose; the rest is on the "More…" page. Most used at the bottom.
            busy: page.loading
            MenuItem {
                visible: !!post
                text: qsTr("More…")
                onClicked: page.moreActions()
            }
            MenuItem {
                text: qsTr("Comments: %1").arg(U.prettySort(page.sort))
                onClicked: {
                    var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"),
                                           { title: qsTr("Comment sort"), options: api.commentSorts, current: page.sort })
                    p.selected.connect(function(v) { page.sort = v; page.reloadComments() })
                }
            }
            MenuItem {
                text: qsTr("Refresh")
                onClicked: { page.loadPost(); page.reloadComments() }
            }
            MenuItem {
                visible: !!post && api.loggedIn && !post.locked && !post.deleted && !post.removed
                text: qsTr("Reply")
                onClicked: page.reply(null)
            }
        }

        header: Column {
            width: list.width
            spacing: Theme.paddingMedium
            readonly property var p: (page.postRev, page.post)

            PageHeader { readonly property var p: (page.postRev, page.post); title: p ? p.community.title : ""; description: p ? p.community.qualifiedName : "" }

            BusyIndicator {
                visible: !p
                running: visible
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
            }

            EmojiLabel {
                visible: !!p
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                plain: p ? p.title : ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.highlightColor
            }

            BackgroundItem {
                visible: !!p
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: app.openPerson(p.creator)
                Avatar {
                    id: av
                    x: Theme.horizontalPageMargin
                    size: Theme.iconSizeSmallPlus
                    anchors.verticalCenter: parent.verticalCenter
                    source: p ? p.creator.avatar : ""
                    fallback: p ? p.creator.name : ""
                }
                EmojiLabel {
                    anchors { left: av.right; leftMargin: Theme.paddingMedium; right: parent.right
                              rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    plain: p ? app.whoFlair(p.creator) + " · " + U.ago(p.publishedMs)
                              + (p.updatedMs ? " · " + qsTr("edited %1").arg(U.ago(p.updatedMs)) : "") : ""
                }
            }

            Flow {
                visible: !!p && (p.featured || p.nsfw || p.locked || p.deleted || p.removed)
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                spacing: Theme.paddingSmall
                Tag { visible: !!p && p.featured; text: qsTr("pinned"); highlight: true }
                Tag { visible: !!p && p.nsfw; text: "NSFW"; warning: true }
                Tag { visible: !!p && p.locked; text: qsTr("locked") }
                Tag { visible: !!p && p.deleted; text: qsTr("deleted"); warning: true }
                Tag { visible: !!p && p.removed; text: qsTr("removed"); warning: true }
            }

            GalleryView {
                visible: !!p && !!p.gallery
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                height: visible ? width * 0.9 : 0
                images: p && p.gallery ? p.gallery : []
                hidden: !!p && !!p.nsfw && app.settings.blurNsfw
                onTapped: app.openGallery(p.gallery, index, p.title)
            }

            Image {
                id: postImage
                readonly property bool hosted: !!p && !p.videoUrl && app.isHostedVideo(p.url)     // a video site's page
                readonly property bool video: !!p && (!!p.videoUrl || hosted)
                // images in the body show inline there
                readonly property string src: p ? (video ? (page.thumb || "") : U.isImagePost(p) ? p.url : "") : ""
                // GIFs play (AnimatedImage); stills stay a plain Image, decoded at screen size
                readonly property bool gif: /\.gif(\?|$)/i.test(src)
                readonly property Item shown: gif ? gifImage : postImage
                // a video without a thumbnail still gets its box, with the play button
                readonly property bool bare: video && !src
                visible: !!src || bare
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                height: bare ? width * 0.56 : !!src && shown.status === Image.Ready ? Math.min(width * shown.implicitHeight / Math.max(1, shown.implicitWidth), page.height * 0.8)
                                                             : (!!src ? width * 0.5 : 0)
                source: !!src && !gif ? app.imgUrl(src, "full") : ""
                Rectangle { anchors.fill: parent; visible: postImage.bare; radius: Theme.paddingSmall; color: "black" }
                AnimatedImage {
                    id: gifImage
                    anchors.fill: parent
                    visible: postImage.gif
                    source: postImage.gif ? app.imgUrl(postImage.src, "full") : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    playing: postImage.gif && page.status === PageStatus.Active && Qt.application.active
                }
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize.width: width
                MouseArea {
                    anchors.fill: parent
                    onClicked: postImage.hosted ? app.openHostedVideo(p.url, p.title)
                             : postImage.video ? app.openVideo(p.videoUrl, p.title, p.url) : app.openImage(postImage.src, p.title)
                }
                Rectangle {
                    visible: postImage.video
                    anchors.centerIn: parent
                    width: Theme.itemSizeMedium; height: width; radius: width / 2
                    color: Theme.rgba("black", 0.55)
                    Icon { anchors.centerIn: parent; source: "image://theme/icon-l-play" }
                }
                Label {
                    visible: postImage.hosted
                    anchors { bottom: parent.bottom; bottomMargin: Theme.paddingMedium; horizontalCenter: parent.horizontalCenter }
                    width: parent.width - 2 * Theme.paddingLarge
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: "white"
                    text: !postImage.hosted ? "" : app.settings.thirdPartyVideos ? app.hostedVideoName(p.url)
                          : qsTr("%1: opens in the browser. Allow third-party videos in Settings to play it here.").arg(app.hostedVideoName(p.url))
                }
                BusyIndicator { anchors.centerIn: parent; running: parent.status === Image.Loading; size: BusyIndicatorSize.Medium }
                Label {
                    anchors.centerIn: parent
                    visible: !!p && p.nsfw && app.settings.blurNsfw && parent.status === Image.Ready
                    text: qsTr("NSFW — tap to view")
                    color: Theme.errorColor
                }
                opacity: !!p && p.nsfw && app.settings.blurNsfw && !bare ? 0.05 : 1
            }

            // a link's picture, large (tap: the link)
            MouseArea {
                id: bigLink
                objectName: "postBigLink"
                readonly property bool shown: !!p && !!p.url && !p.gallery && !U.isImagePost(p) && !app.isVideoPost(p)
                                              && !!page.thumb && app.settings.showThumbnails && !(p.nsfw && app.settings.blurNsfw)
                visible: shown
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                height: shown ? Math.min(width * (bigPic.implicitWidth > 0 ? bigPic.implicitHeight / bigPic.implicitWidth : 0.5625),
                                         Math.max(page.width, page.height) * 0.7) : 0
                onClicked: app.openLink(p.url)
                Image {
                    id: bigPic
                    anchors.fill: parent
                    source: bigLink.shown ? app.imgUrl(page.thumb, "full") : ""
                    sourceSize.width: Math.max(width, 1) * 1.5        // decoded at the size shown
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }
            }

            BackgroundItem {
                visible: !!p && !!p.url && !p.gallery && !U.isImagePost(p)
                height: Theme.itemSizeMedium
                width: parent.width
                onClicked: app.openLink(p.url)
                Image {
                    id: linkThumb
                    readonly property bool shown: !!p && !!page.thumb && !bigLink.shown
                    visible: shown
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    width: shown ? Theme.itemSizeSmall : 0
                    height: width
                    source: shown ? app.imgUrl(page.thumb, "thumb") : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: width
                    clip: true
                }
                EmojiIcon {
                    id: linkIcon
                    visible: !linkThumb.shown
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    size: Theme.iconSizeSmallPlus
                    emoji: U.isVideo(p ? p.url : "") ? "▶️" : "🔗"
                }
                Column {
                    anchors { left: linkThumb.shown ? linkThumb.right : linkIcon.right; leftMargin: Theme.paddingMedium
                              right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    Label {
                        width: parent.width
                        text: U.hostOf(p ? p.url : "")
                        color: Theme.highlightColor
                        font.pixelSize: Theme.fontSizeSmall
                    }
                    Label {
                        width: parent.width
                        text: p ? p.url : ""
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                    }
                }
            }

            MarkdownView {
                visible: !!p && !!p.body
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                text: p && p.body ? p.body : ""
                hideImages: !!p && !!p.nsfw && app.settings.blurNsfw
            }

            // PieFed: flair, poll, event, gallery, reactions (nothing on other servers)
            PostExtras {
                visible: !!p && !!(p.flair || p.poll || p.event || p.reactions)
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                post: p
                onPostUpdated: { page.post = post; page.postRev++; page.postEdited(post) }
            }

            ActionRow {
                visible: !!p
                x: Theme.horizontalPageMargin - Theme.paddingMedium
                width: parent.width - 2 * x
                post: p
                onAction: {
                    if (name === "upvote") page.votePost(p.myVote === 1 ? 0 : 1)
                    else if (name === "downvote") page.votePost(p.myVote === -1 ? 0 : -1)
                    else if (name === "more") page.moreActions()
                    else if (name === "comments") { if (model.count) list.positionViewAtIndex(0, ListView.Beginning) }
                    else app.postAction(page.post, name, function() { page.postRev++; page.postEdited(page.post) })
                }
            }

            // Cross-posts: one line. One: tap opens it; more: tap to pick one.
            BackgroundItem {
                objectName: "crossPosts"
                visible: page.crossPosts.length > 0
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: {
                    var cp = page.crossPosts
                    if (cp.length === 1) { app.openPost(cp[0]); return }
                    var keys = [], labels = []
                    for (var i = 0; i < cp.length; i++) {
                        keys.push("" + i)
                        labels.push(cp[i].community.qualifiedName + " · " + qsTr("%n comment(s)", "", cp[i].comments))
                    }
                    var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"), { title: qsTr("Cross-posted to"), options: keys, labels: labels, current: "" })
                    p.selected.connect(function(k) { app.openPost(cp[parseInt(k, 10)]) })
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeSmall
                    color: parent.highlighted ? Theme.highlightColor : Theme.secondaryHighlightColor
                    text: {
                        var cp = page.crossPosts, names = []
                        for (var i = 0; i < cp.length; i++) names.push(app.who(cp[i].community))
                        return cp.length === 1 ? qsTr("Also in %1 · %n comment(s)", "", cp[0].comments).arg(names[0])
                                               : qsTr("Also in %1").arg(names.join(", "))
                    }
                }
            }

            BackgroundItem {
                visible: !!page.focusComment
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: {
                    var fc = page.focusComment
                    if (fc.parentId) {
                        api.getComment(fc.parentId, function(err, parentC) {
                            if (err) { app.fail(err); return }
                            page.focusComment = parentC; page.reloadComments()
                        })
                    } else {
                        page.focusComment = null; page.reloadComments()
                    }
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                    text: page.focusComment && page.focusComment.parentId
                          ? qsTr("Single thread · tap to show parent") : qsTr("Single thread · tap to show all comments")
                }
            }

            SectionHeader { text: p ? qsTr("Comments · %1").arg(U.prettySort(page.sort)) : "" }
        }

        // whose comments these are, above each cross-post's; a tap opens that post
        section.property: "src"
        section.delegate: BackgroundItem {
            readonly property var from: page.more[parseInt(section) - 1] || null
            visible: !!from
            width: list.width
            height: from ? Theme.itemSizeSmall : 0
            onClicked: app.openPost(from)
            SectionHeader {
                anchors.verticalCenter: parent.verticalCenter
                text: from ? from.community.qualifiedName + " · " + from.comments : ""
            }
        }

        // The row takes its height from the comment inside: a hidden one (its thread folded
        // away) has none, so it leaves no gap. (A Loader that just went inactive kept its last
        // height; a sized Loader forces its size onto the comment, so neither works alone.)
        delegate: Item {
            width: list.width
            height: rowLoader.item ? rowLoader.item.height : 0
            Loader {
                id: rowLoader
                readonly property var srcPost: model.src > 0 ? page.more[model.src - 1] : page.post
                width: list.width
                property var c: (model.rev, page.items[model.i]) || U.EMPTY_COMMENT
                active: c.id !== 0 && !(page.stateRev, page.hidden(c))
                // no explicit height: a sized Loader would force its size onto the
                // row (rows got stuck at 0 after collapse/expand)
                sourceComponent: CommentItem {
                    id: ci
                    width: list.width
                    comment: c
                    opId: srcPost ? srcPost.creatorId : 0
                    hideImages: !!srcPost && !!srcPost.nsfw && app.settings.blurNsfw
                    threadLocked: !!srcPost && !!srcPost.locked
                    fresh: (page.previousVisit, page.isNew(c))
                    focused: !!page.focusComment && page.focusComment.id === c.id
                    collapsed: (page.stateRev, !!page.collapsed[c.id])
                    missingReplies: (page.stateRev, page.missing[c.id] || 0)
                    loadingMore: page.loadingMoreFor === c.id
                    onToggleCollapse: page.toggle(c)
                    onVoted: page.voteComment(c, newVote)
                    onReplyRequested: page.reply(c)
                    onEditRequested: page.editComment(c)
                    onDeleteRequested: page.deleteComment(c, ci)
                    onSaveRequested: page.saveComment(c)
                    onReportRequested: page.reportComment(c)
                    onRemoveRequested: page.removeComment(c)
                    onLoadMoreRequested: page.loadReplies(c)
                }
            }
        }

        // source > 0: a post without comments of its own can still have its cross-posts' ones
        onAtYEndChanged: if (atYEnd && (count > 0 || page.source > 0)) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if ((count > 0 || page.source > 0) && contentHeight - contentY - height < height * 1.5) page.loadMore()
        onMovementStarted: page.keepPlace = false          // you scroll: from now on the place is yours
        onMovementEnded: placeTimer.restart()
        onOriginYChanged: page.holdPlace()
        onContentHeightChanged: page.holdPlace()

        footer: Item {
            width: list.width
            height: Theme.itemSizeLarge
            BusyIndicator { anchors.centerIn: parent; running: page.loading; size: BusyIndicatorSize.Medium }
            Label {
                anchors.centerIn: parent
                visible: !page.loading && page.exhausted && list.count === 0
                text: qsTr("No comments yet")
                color: Theme.secondaryColor
            }
        }
        VerticalScrollDecorator {}
    }

    // Jumps to the next thread of comments. Gone at the end, where there is nothing to
    // jump to and it would sit on the last comment.
    Rectangle {
        visible: app.settings.commentNavButton && model.count > 3 && !list.atYEnd
        width: Theme.itemSizeMedium
        height: width
        radius: width / 2
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; bottom: parent.bottom; bottomMargin: Theme.paddingLarge * 2 }
        color: navArea.pressed ? Theme.highlightColor : Theme.rgba(Theme.highlightBackgroundColor, 0.8)
        z: 5
        Icon { anchors.centerIn: parent; source: "image://theme/icon-m-down" }
        MouseArea {
            id: navArea
            anchors.fill: parent
            onClicked: page.jumpTopLevel(1)
            onPressAndHold: page.jumpTopLevel(-1)
        }
    }
}
