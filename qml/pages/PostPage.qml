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
    readonly property bool canMod: !!post && api.loggedIn && api.canModerate(post.community.id)
    readonly property bool mine: !!post && api.isMine(post.creatorId)

    // ---- loading ----
    function loadPost() {
        api.getPost(postId, function(err, p) {
            if (err) { app.fail(err); return }
            crossPosts = p.crossPosts || []
            post = p
            postRev++
            if (app.settings.markReadOnOpen && api.loggedIn && !p.read)
                api.markPostRead(p.id, true, function() {})
            page.postEdited(p)
        })
    }

    function reloadComments() {
        model.clear(); items = []; collapsed = {}; missing = {}
        nextPage = ""; exhausted = false
        loading = false; loadGen++         // drop replies for the previous sort/thread
        loadMore()
    }

    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getComments(postId, sort, nextPage, focusComment ? focusComment.id : 0, function(err, res) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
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
                model.append({ i: items.length - 1, rev: 0 })
            }
            nextPage = res.nextPage
            exhausted = res.items.length === 0 || !res.nextPage
            recomputeMissing()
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
        api.getComments(postId, sort, "", c.id, function(err, res) {
            loadingMoreFor = 0
            if (err) { app.fail(err); return }
            // Drop c's current subtree from the model, then insert the fresh one.
            var row = -1
            for (var j = 0; j < model.count; j++) if (items[model.get(j).i].id === c.id) { row = j; break }
            if (row < 0) return
            while (row + 1 < model.count && items[model.get(row + 1).i].path.indexOf(c.path + ".") === 0)
                model.remove(row + 1)
            var at = row + 1
            for (var i = 0; i < res.items.length; i++) {
                var n = res.items[i]
                if (n.id === c.id || n.path.indexOf(c.path + ".") !== 0) continue
                items.push(n)
                model.insert(at++, { i: items.length - 1, rev: 0 })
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
        var d = pageStack.push(Qt.resolvedUrl("ComposeCommentPage.qml"), { postId: page.postId, parentComment: parent || null })
        d.done.connect(function(c) {
            var at = 0
            if (parent) {
                var prow = rowOf(parent.id)
                at = prow + 1
                while (at < model.count && items[model.get(at).i].path.indexOf(parent.path + ".") === 0) at++
                if (collapsed[parent.id]) toggle(parent)
            }
            items.push(c)
            model.insert(at, { i: items.length - 1, rev: 0 })
            if (post) { post.comments++; postRev++ }
        })
    }

    function editComment(c) {
        var d = pageStack.push(Qt.resolvedUrl("ComposeCommentPage.qml"), { postId: page.postId, editing: c })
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
        if (page.canMod) add("moderate", qsTr("Moderate…"))
        if (app.canNotify("post")) add("notify", app.notifyLabel("post", post))
        if (app.canBlockUser(post)) add("blockUser", qsTr("Block user %1").arg(post.creator.name))
        if (app.canBlockCommunity(post)) add("blockCommunity", qsTr("Block community %1").arg(post.community.name))
        var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"), { title: qsTr("More"), options: keys, labels: labels, current: "" })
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
        else if (k === "moderate") modMenu.open = true
        else if (k === "notify" || k === "blockUser" || k === "blockCommunity") app.postAction(post, k)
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

    Component.onCompleted: {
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
                visible: !!post && api.loggedIn
                text: post && post.saved ? qsTr("Unsave") : qsTr("Save")
                onClicked: { var s = !post.saved; page.postFlag(function(cb) { api.savePost(post.id, s, cb) }, "saved", s) }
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
                Label {
                    anchors { left: av.right; leftMargin: Theme.paddingMedium; right: parent.right
                              rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: p ? app.who(p.creator) + " · " + U.ago(p.publishedMs)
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
                readonly property string src: p ? (video ? (p.thumbnail || "") : U.isImagePost(p) ? p.url : "") : ""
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

            BackgroundItem {
                visible: !!p && !!p.url && !p.gallery && !U.isImagePost(p)
                height: Theme.itemSizeMedium
                width: parent.width
                onClicked: app.openLink(p.url)
                Image {
                    id: linkThumb
                    readonly property bool shown: !!p && !!p.thumbnail
                    visible: shown
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    width: shown ? Theme.itemSizeSmall : 0
                    height: width
                    source: shown ? app.imgUrl(p.thumbnail, "thumb") : ""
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

            Row {
                visible: !!p
                x: Theme.horizontalPageMargin - Theme.paddingMedium
                spacing: Theme.paddingLarge
                VoteControls {
                    score: p ? p.score : 0
                    myVote: p ? p.myVote : 0
                    showScore: app.settings.showScores
                    onVote: page.votePost(newVote)
                }
                StatLine {
                    anchors.verticalCenter: parent.verticalCenter
                    showScore: false
                    comments: p ? p.comments : 0
                    saved: !!p && !!p.saved
                    fontSize: Theme.fontSizeSmall
                }
            }

            Column {
                visible: page.crossPosts.length > 0
                width: parent.width
                SectionHeader { text: qsTr("Cross-posted to") }
                Repeater {
                    model: page.crossPosts
                    delegate: BackgroundItem {
                        height: Theme.itemSizeExtraSmall
                        onClicked: app.openPost(modelData)
                        Label {
                            x: Theme.horizontalPageMargin
                            width: parent.width - 2 * x
                            anchors.verticalCenter: parent.verticalCenter
                            truncationMode: TruncationMode.Fade
                            font.pixelSize: Theme.fontSizeSmall
                            text: modelData.community.qualifiedName + " · " + qsTr("%n comment(s)", "", modelData.comments)
                        }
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

        delegate: Loader {
            id: rowLoader
            width: list.width
            property var c: (model.rev, page.items[model.i]) || U.EMPTY_COMMENT
            active: c.id !== 0 && !(page.stateRev, page.hidden(c))
            // no explicit height: a sized Loader would force its size onto the
            // row (rows got stuck at 0 after collapse/expand)
            sourceComponent: CommentItem {
                id: ci
                width: list.width
                comment: c
                opId: page.post ? page.post.creatorId : 0
                hideImages: !!page.post && !!page.post.nsfw && app.settings.blurNsfw
                threadLocked: !!page.post && page.post.locked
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

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()

        footer: Item {
            width: list.width
            height: Theme.itemSizeLarge
            BusyIndicator { anchors.centerIn: parent; running: page.loading; size: BusyIndicatorSize.Medium }
            Label {
                anchors.centerIn: parent
                visible: !page.loading && list.count === 0
                text: qsTr("No comments yet")
                color: Theme.secondaryColor
            }
        }
        VerticalScrollDecorator {}
    }

    // comment navigation button
    Rectangle {
        visible: app.settings.commentNavButton && model.count > 3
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

    // Moderator actions for the post.
    Rectangle {
        id: modMenu
        property bool open: false
        anchors.fill: parent
        color: Theme.rgba("black", 0.6)
        visible: open
        z: 10
        MouseArea { anchors.fill: parent; onClicked: modMenu.open = false }
        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.horizontalPageMargin
            Button {
                width: parent.width
                text: page.post && page.post.locked ? qsTr("Unlock") : qsTr("Lock")
                onClicked: {
                    modMenu.open = false
                    var l = !page.post.locked
                    page.postFlag(function(cb) { api.lockPost(page.post.id, l, "", cb) }, "locked", l, l ? qsTr("Locked") : qsTr("Unlocked"))
                }
            }
            Item { width: 1; height: Theme.paddingMedium }
            Button {
                width: parent.width
                text: page.post && page.post.featured ? qsTr("Unpin") : qsTr("Pin in community")
                onClicked: {
                    modMenu.open = false
                    var f = !page.post.featured
                    page.postFlag(function(cb) { api.featurePost(page.post.id, f, cb) }, "featured", f)
                }
            }
            Item { width: 1; height: Theme.paddingMedium }
            Button {
                width: parent.width
                visible: !page.mine
                text: qsTr("Ban author from community")
                onClicked: { modMenu.open = false; app.banUser(page.post.creator, page.post.community, "community", true) }
            }
            Item { width: 1; height: Theme.paddingMedium; visible: !page.mine }
            Button {
                width: parent.width
                visible: api.isAdmin && !page.mine
                text: qsTr("Ban author from instance")
                onClicked: { modMenu.open = false; app.banUser(page.post.creator, null, "site", true) }
            }
            Item { width: 1; height: Theme.paddingMedium; visible: api.isAdmin && !page.mine }
            Button {
                width: parent.width
                visible: api.isAdmin && !!api.modCaps.purge
                text: qsTr("Purge post")
                onClicked: {
                    modMenu.open = false
                    app.purge("post", page.post.id, qsTr("post"), function() { app.closePage(page) })
                }
            }
            Item { width: 1; height: Theme.paddingMedium; visible: api.isAdmin && !!api.modCaps.purge }
            Button {
                width: parent.width
                text: qsTr("Post reports")
                onClicked: { modMenu.open = false; pageStack.push(Qt.resolvedUrl("ReportsPage.qml"),
                             { communityId: page.post.community.id, communityName: page.post.community.qualifiedName }) }
            }
            Item { width: 1; height: Theme.paddingMedium }
            Button {
                width: parent.width
                text: page.post && page.post.removed ? qsTr("Restore post") : qsTr("Remove post")
                onClicked: {
                    modMenu.open = false
                    var r = !page.post.removed
                    page.askReason(r ? qsTr("Remove post") : qsTr("Restore post"), qsTr("Reason (mod log)"), false, function(reason) {
                        page.postFlag(function(cb) { api.removePost(page.post.id, r, reason, cb) }, "removed", r)
                    })
                }
            }
        }
    }
}
