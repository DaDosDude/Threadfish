import QtQuick 2.0
import QtQuick.Window 2.2
import Sailfish.Silica 1.0
import Nemo.Configuration 1.0
import "components"
import "components/Utils.js" as U
import "components/MediaHosts.js" as MediaHosts

ApplicationWindow {
    id: app

    // Pages reach this window through the "app" context property that
    // main.cpp sets after loading; push the first page only once it exists.
    Timer {
        interval: 0
        running: true
        // The setup wizard is for fresh installs only: anyone with an account
        // or an anonymous instance already goes straight to the feed.
        onTriggered: {
            if (api.ready) settingsGroup.setupDone = true
            pageStack.push(api.ready ? Qt.resolvedUrl("pages/FeedPage.qml")
                         : !settingsGroup.setupDone ? Qt.resolvedUrl("pages/SetupPage.qml")
                         : Qt.resolvedUrl("pages/AccountsPage.qml"), {}, PageStackAction.Immediate)
        }
    }
    cover: Qt.resolvedUrl("cover/CoverPage.qml")
    allowedOrientations: defaultAllowedOrientations

    // ---- settings (dconf: /apps/harbour-threadfish) ----
    ConfigurationGroup {
        id: settingsGroup
        path: "/apps/harbour-threadfish"
        property bool showNsfw: false
        property bool blurNsfw: true
        property bool markReadOnOpen: true
        property bool hideRead: false
        property bool showThumbnails: true
        property bool compactPosts: false
        property bool showScores: true
        property bool notifications: true
        property int pollMinutes: 15
        property bool notifyClosed: false       // opt-in: a timer checks while the app is closed
        property string defaultListing: ""      // "" = Subscribed when logged in, else All
        property string defaultSort: ""         // "" = backend default
        property string communitySort: ""       // communities, topics, feeds; "" = the default post sort
        property string defaultCommentSort: ""
        property bool openLinksInApp: true      // route fediverse links in-app
        // Sync-style layout
        property string postView: "card"         // card | cardfull | smallcard | list | slides
        property bool inboxShowRead: false      // inbox lists read items too
        property bool solidBackground: false    // plain black/white pages instead of the ambience picture
        property bool markReadOnScroll: false
        property bool showUpvotePercent: true
        property bool commentNavButton: true
        property real fontScale: 1.0
        property string filterKeywords: ""
        property string filterCommunities: ""
        property bool setupDone: false
        // reading
        property bool hideBots: false
        property bool collapseReplies: false
        property bool showAvatars: true
        property bool showInstanceNames: true
        property string filterCommentKeywords: ""
        property bool rememberCommunitySort: true
        property string openLinksWith: "external"   // external | inapp (non-fediverse links)
        // behaviour
        property bool confirmDiscard: true
        property bool haptics: true
        property bool upvoteOnSave: false
        property bool askUnsave: true            // a moment to undo before something leaves Saved
        property bool askOpenLink: true          // List: "Open the link?" before a tap on a link's picture opens it
        property bool commentHint: false         // told once that a long press hides a comment
        property bool drawerSubsOpen: false     // sidebar: subscription list expanded
        property bool hideMicroblogs: true      // PieFed: Mastodon-style posts in the local "microblogs" community
        // media
        property string imageQuality: "auto"     // auto | saver | full
        property bool autoplaySlides: true
        property bool muteVideos: true
        property bool loopVideos: true
        property bool thirdPartyVideos: false   // play videos from other sites' pages in the app (contacts that site)
        property bool colorEmoji: true          // emoji as colour pictures; off: Sailfish's own font
        property bool gifsInText: false         // GIFs inside comments and post text play (off: first frame, tap to play)
    }
    property alias settings: settingsGroup

    // Font sizes scale with the user's setting.
    function fs(size) { return Math.round(size * settingsGroup.fontScale) }

    // ---- favourites / recently visited (per account) ----
    property int localRev: 0
    function favorites() { localRev; return api.accountValue("favorites", []) || [] }
    function isFavorite(c) {
        var f = favorites()
        for (var i = 0; i < f.length; i++) if (f[i].id === c.id) return true
        return false
    }
    // ---- per-account view and sort ----
    // Post view, default feed, post sort and comment sort belong to the account;
    // without its own choice an account uses the general setting.
    readonly property var perAccountKeys: ["postView", "defaultListing", "defaultSort", "communitySort", "defaultCommentSort"]
    function pref(key) {
        localRev; api.currentAccount
        var v = api.ready ? api.accountValue("pref/" + key) : undefined
        return v === undefined || v === null ? settingsGroup[key] : v
    }
    function setPref(key, v) {
        if (api.ready) api.setAccountValue("pref/" + key, v)
        else settingsGroup[key] = v
        localRev++
    }
    readonly property string postView: pref("postView") || "card"
    function slim(c) { return { id: c.id, name: c.name, title: c.title, qualifiedName: c.qualifiedName, icon: c.icon || "" } }
    function toggleFavorite(c) {
        var f = favorites(), out = [], found = false
        for (var i = 0; i < f.length; i++) { if (f[i].id === c.id) found = true; else out.push(f[i]) }
        if (!found) out.push(slim(c))
        out.sort(function(a, b) { return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1 })
        api.setAccountValue("favorites", out)
        localRev++
        notify(found ? qsTr("Removed from favourites") : qsTr("Added to favourites"))
    }
    // ---- when a thread was last opened (per account), to mark what is new in it
    readonly property int maxVisits: 300
    function visits() {
        try { return JSON.parse(api.accountValue("threadVisits", "{}") || "{}") } catch (e) { return {} }
    }
    function lastVisit(postId) { return visits()[postId] || 0 }
    function visitedThread(postId, when) {
        var v = visits()
        v[postId] = when
        var ids = Object.keys(v)
        if (ids.length > maxVisits) {           // forget the ones opened longest ago
            ids.sort(function(a, b) { return v[b] - v[a] })
            for (var i = maxVisits; i < ids.length; i++) delete v[ids[i]]
        }
        api.setAccountValue("threadVisits", JSON.stringify(v))
    }
    function recent() { localRev; return api.accountValue("recent", []) || [] }
    function visited(c) {
        if (!c || !c.id) return
        var r = recent(), out = [slim(c)]
        for (var i = 0; i < r.length && out.length < 8; i++) if (r[i].id !== c.id) out.push(r[i])
        api.setAccountValue("recent", out)
        localRev++
    }

    // ---- PieFed: "tell me about new activity" on a post, comment, community or user
    function canNotify(kind) { return api.pfRev >= 0 && api.loggedIn && api.pfAvailable(kind + "_subscribe") }
    function notifyLabel(kind, o) {
        if (o && o.subscribedActivity) return qsTr("Stop notifying me")
        return kind === "post" ? qsTr("Notify me of new comments") : kind === "comment" ? qsTr("Notify me of replies")
                                                                   : qsTr("Notify me of new posts")
    }
    function toggleNotify(kind, o, changed) {
        var want = !o.subscribedActivity, args = { subscribe: want }
        args[{ post: "post_id", comment: "comment_id", community: "community_id", user: "person_id" }[kind]] = o.id
        api.pf(kind + "_subscribe", args, function(err) {
            if (err) { fail(err); return }
            o.subscribedActivity = want
            notify(want ? qsTr("You'll be notified") : qsTr("Notifications off"))
            if (changed) changed()
        })
    }
    // PieFed doesn't tell apps whom you follow, so what was done here is remembered.
    function followsUser(p) { return !!p && (pref("followedUsers") || "").split(",").indexOf("" + p.id) >= 0 }
    function followUser(p, on, changed) {
        api.pf(on ? "user_follow" : "user_unfollow", { user_id: p.id }, function(err) {
            if (err) { fail(err); return }
            var ids = (pref("followedUsers") || "").split(",").filter(function(x) { return x && x !== "" + p.id })
            if (on) ids.push("" + p.id)
            setPref("followedUsers", ids.join(","))
            notify(on ? qsTr("Following %1").arg(p.name) : qsTr("No longer following %1").arg(p.name))
            if (changed) changed()
        })
    }

    // ---- blocking from a post's menu. Open feeds drop the posts on blocked().
    signal blocked(string kind, int id)         // kind: user | community
    function canBlockUser(p) { return api.loggedIn && !!p && !!p.creator && !api.isMine(p.creator.id) }
    // not the ones you moderate yourself (api.canModerate is true everywhere for an admin)
    function canBlockCommunity(p) {
        return api.loggedIn && !!p && !!p.community && p.community.id > 0 && ((api.site && api.site.moderates) || []).indexOf(p.community.id) < 0
    }
    function block(kind, who) {
        var name = who.qualifiedName || who.name, id = who.id
        var done = function(err) {
            if (err) { fail(err); return }
            notify(qsTr("Blocked %1").arg(name))
            blocked(kind, id)
        }
        if (kind === "user") api.blockPerson(id, true, done)
        else api.blockCommunity(id, true, done)
    }
    // ---- moderator and admin tools for a post: the same in the feed and on its page.
    // Adds them to a SelectionPage's lists, each group under its own title.
    function postTools(post, keys, labels, sections) {
        var mine = api.isMine(post.creatorId || post.creator.id), who = post.creator.name
        function add(k, l) { keys.push(k); labels.push(l) }
        if (api.loggedIn && api.canModerate(post.community.id)) {
            sections[keys.length] = qsTr("Moderator")
            add("modRemove", post.removed ? qsTr("Restore post") : qsTr("Remove post"))
            add("modLock", post.locked ? qsTr("Unlock comments") : qsTr("Lock comments"))
            add("modPin", post.featuredCommunity ? qsTr("Unpin from community") : qsTr("Pin in community"))
            if (api.pfAvailable("post_nsfw")) add("modNsfw", post.nsfw ? qsTr("Not NSFW") : qsTr("Mark as NSFW"))
            if (api.pfAvailable("post_votes")) add("modVotes", qsTr("See who voted"))
            add("modReports", qsTr("Reports in %1").arg(post.community.name))
            if (!mine && app.canBanIn(post.community))
                add("banCommunity", post.creatorBannedFromCommunity ? qsTr("Unban %1 from community").arg(who) : qsTr("Ban %1 from community").arg(who))
        }
        if (api.isAdmin) {
            var at = keys.length
            if (api.pfAvailable("post_feature_local")) add("pinLocal", post.featuredLocal ? qsTr("Unpin from instance") : qsTr("Pin to instance"))
            if (!mine) add("banSite", post.creator.banned ? qsTr("Unban %1 from instance").arg(who) : qsTr("Ban %1 from instance").arg(who))
            if (api.modCaps.purge) add("purgePost", qsTr("Purge post"))
            if (api.modCaps.purge && !mine) add("purgeUser", qsTr("Purge user %1").arg(who))
            if (keys.length > at) sections[at] = qsTr("Admin")
        }
    }
    // Changes a flag once the server agreed.
    function setPostFlag(post, key, value, text, changed, call) {
        call(function(err) {
            if (err) { fail(err); return }
            post[key] = value
            notify(text)
            if (changed) changed()
        })
    }
    // Opening a post, or just its picture, gallery or video, makes it read (setting).
    function markOpened(post, changed) {
        if (!api.loggedIn || !settings.markReadOnOpen || !post || post.read) return
        post.read = true
        if (changed) changed()
        api.markPostRead(post.id, true, function(err) {
            if (err) { post.read = false; if (changed) changed() }      // no message: you only looked at something
        })
    }
    // Saving is instant; taking something off Saved gives a moment to undo (setting).
    function setSaved(item, kind, changed, removed) {
        var want = !item.saved
        var go = function() {
            item.saved = want
            if (changed) changed()
            notify(want ? qsTr("Saved") : qsTr("Removed from saved"))
            var cb = function(err) {
                // PieFed calls it an error when it already was the way we want it
                if (!err || /already been bookmarked|was not bookmarked/i.test(err)) return
                item.saved = !want; fail(err); if (changed) changed()
            }
            if (kind === "post") api.savePost(item.id, want, cb); else api.saveComment(item.id, want, cb)
        }
        if (want && settings.upvoteOnSave && item.myVote !== 1) {
            if (kind === "post") postAction(item, "upvote", changed, removed); else commentAction(item, "upvote", changed)
        }
        if (want || !settings.askUnsave) go()
        else Remorse.popupAction(pageStack.currentPage, qsTr("Removing from saved"), go)
    }
    // ---- shared post / comment actions (buttons, menus) ----
    // changed(): re-render; removed(): drop from the list.
    // Optimistic: the UI changes at once and rolls back if the server says no.
    function postAction(post, action, changed, removed) {
        if (action === "upvote" || action === "downvote" || action === "save") buzz(false)
        switch (action) {
        case "upvote": case "downvote":
            var want = action === "upvote" ? 1 : -1, old = post.myVote, nv = old === want ? 0 : want
            post.score = U.rescore(post.score, old, nv); post.myVote = nv
            if (nv === 1) post.upvotes++; if (old === 1) post.upvotes--
            if (nv === -1) post.downvotes++; if (old === -1) post.downvotes--
            if (changed) changed()
            api.votePost(post.id, nv, function(err) {
                if (err) { post.score = U.rescore(post.score, nv, old); post.myVote = old; fail(err); if (changed) changed() }
            })
            break
        case "save":
            setSaved(post, "post", changed, removed)
            break
        case "hide":
            if (removed) removed()
            api.hidePost(post.id, true, function(err) { if (err) fail(err) })
            break
        case "read":
            var nowRead = !post.read
            post.read = nowRead; if (changed) changed()
            api.markPostRead(post.id, nowRead, function(err) {
                if (err) { post.read = !nowRead; fail(err); if (changed) changed() }
            })
            break
        case "reply":
            pageStack.push(Qt.resolvedUrl("pages/ComposeCommentPage.qml"), { postId: post.id })
            break
        case "share":
            Clipboard.text = post.apId; notify(qsTr("Link copied"))
            break
        case "send":
            shareLink(post.apId, post.title)
            break
        case "crosspost":
            crosspost(post)
            break
        case "viewed":
            markOpened(post, changed)
            break
        case "open":
            if (post.gallery || U.isImagePost(post) || isVideoPost(post)) markOpened(post, changed)
            if (post.gallery) openGallery(post.gallery, 0, post.title)
            else if (U.isImagePost(post)) openImage(post.url, post.title)
            else if (isVideoPost(post)) playPost(post)
            else if (post.url) openLink(post.url); else openPost(post)
            break
        case "community":
            openCommunity(post.community)
            break
        case "user":
            openPerson(post.creator)
            break
        case "notify":
            toggleNotify("post", post, changed)
            break
        case "modRemove":
            var gone = !post.removed
            askReason(gone ? qsTr("Remove post") : qsTr("Restore post"), qsTr("Reason (mod log)"), false, function(reason) {
                setPostFlag(post, "removed", gone, gone ? qsTr("Post removed") : qsTr("Post restored"), changed,
                            function(cb) { api.removePost(post.id, gone, reason, cb) })
            })
            break
        case "modLock":
            var lock = !post.locked
            setPostFlag(post, "locked", lock, lock ? qsTr("Locked") : qsTr("Unlocked"), changed, function(cb) { api.lockPost(post.id, lock, "", cb) })
            break
        case "modPin":
            var pin = !post.featuredCommunity
            setPostFlag(post, "featuredCommunity", pin, pin ? qsTr("Pinned") : qsTr("Unpinned"), function() {
                post.featured = post.featuredCommunity || post.featuredLocal; if (changed) changed()
            }, function(cb) { api.featurePost(post.id, pin, cb) })
            break
        case "pinLocal":
            var pinL = !post.featuredLocal
            setPostFlag(post, "featuredLocal", pinL, pinL ? qsTr("Pinned to the instance") : qsTr("Unpinned from the instance"), function() {
                post.featured = post.featuredCommunity || post.featuredLocal; if (changed) changed()
            }, function(cb) { api.pf("post_feature_local", { post_id: post.id, featured: pinL }, cb) })
            break
        case "modNsfw":
            var nsfw = !post.nsfw
            setPostFlag(post, "nsfw", nsfw, nsfw ? qsTr("Marked as NSFW") : qsTr("No longer NSFW"), changed,
                        function(cb) { api.pf("post_nsfw", { post_id: post.id, nsfw_status: nsfw }, cb) })
            break
        case "modVotes":
            pageStack.push(Qt.resolvedUrl("pages/VotesPage.qml"), { postId: post.id })
            break
        case "modReports":
            pageStack.push(Qt.resolvedUrl("pages/ReportsPage.qml"), { communityId: post.community.id, communityName: post.community.qualifiedName })
            break
        case "banCommunity":
            banUser(post.creator, post.community, "community", !post.creatorBannedFromCommunity,
                    function(banned) { post.creatorBannedFromCommunity = banned; if (changed) changed() })
            break
        case "banSite":
            banUser(post.creator, null, "site", !post.creator.banned,
                    function(banned) { post.creator.banned = banned; if (changed) changed() })
            break
        case "purgePost":
            purge("post", post.id, qsTr("post"), removed)
            break
        case "purgeUser":
            purge("person", post.creator.id, post.creator.name)
            break
        case "blockUser":
            block("user", post.creator)
            break
        case "blockCommunity":
            block("community", post.community)
            break
        }
    }

    function commentAction(c, action, changed) {
        if (action === "upvote" || action === "downvote" || action === "save") buzz(false)
        switch (action) {
        case "upvote": case "downvote":
            var want = action === "upvote" ? 1 : -1, old = c.myVote, nv = old === want ? 0 : want
            c.score = U.rescore(c.score, old, nv); c.myVote = nv
            if (changed) changed()
            api.voteComment(c.id, nv, function(err) {
                if (err) { c.score = U.rescore(c.score, nv, old); c.myVote = old; fail(err); if (changed) changed() }
            })
            break
        case "save":
            setSaved(c, "comment", changed)
            break
        case "share":
            Clipboard.text = c.apId; notify(qsTr("Link copied"))
            break
        case "send":
            shareLink(c.apId, qsTr("Comment by %1").arg(c.creator.name))
            break
        case "user":
            openPerson(c.creator)
            break
        case "reply": case "collapse":
            openComment(c)      // pages with a thread handle these themselves
            break
        }
    }

    // ---- long-press image peek ----
    property string peekUrl: ""
    function peek(url) { peekUrl = url || "" }
    function unpeek() { peekUrl = "" }

    // ---- page background ----
    // Silica shows the ambience picture behind pages. Solid: black with a dark
    // ambience, white with a light one (text colours follow the ambience).
    readonly property color pageBackground: settingsGroup.solidBackground
                                            ? (Theme.colorScheme === Theme.DarkOnLight ? "white" : "black")
                                            : "transparent"
    function applyBackground() {
        for (var p = pageStack.currentPage; p; p = pageStack.previousPage(p))
            if (p.backgroundColor !== undefined) p.backgroundColor = pageBackground
    }
    onPageBackgroundChanged: applyBackground()
    // kept posts belong to one server: a post number means something else elsewhere
    Connections { target: api; onAccountChanged: app.forgetPosts() }
    Connections { target: pageStack; onCurrentPageChanged: app.applyBackground() }

    property Item rootFeed: null            // the main feed at the bottom of the stack

    function resetToFeed() {
        rootFeed = null             // the old one is destroyed later; the new feed registers itself
        pageStack.clear()
        pageStack.push(Qt.resolvedUrl("pages/FeedPage.qml"), {}, PageStackAction.Immediate)
    }
    // ---- navigation helpers used everywhere ----
    function openPost(postOrId) {
        if (typeof postOrId === "object")
            pageStack.push(Qt.resolvedUrl("pages/PostPage.qml"), { post: postOrId, postId: postOrId.id })
        else
            pageStack.push(Qt.resolvedUrl("pages/PostPage.qml"), { postId: postOrId })
    }
    function openComment(comment) {
        // thread view rooted at this comment
        pageStack.push(Qt.resolvedUrl("pages/PostPage.qml"),
                       { postId: comment.postId, focusComment: comment })
    }
    function openCommunity(c) {
        if (typeof c === "object") visited(c)
        if (typeof c === "object")
            pageStack.push(Qt.resolvedUrl("pages/FeedPage.qml"), { communityId: c.id, community: c })
        else if (typeof c === "number")
            pageStack.push(Qt.resolvedUrl("pages/FeedPage.qml"), { communityId: c })
        else
            pageStack.push(Qt.resolvedUrl("pages/FeedPage.qml"), { communityName: U.localName(c, U.hostOf(api.baseUrl)) })
    }
    function openPerson(p) {
        if (typeof p === "object")
            pageStack.push(Qt.resolvedUrl("pages/PersonPage.qml"), { personKey: "" + p.id, person: p })
        else
            pageStack.push(Qt.resolvedUrl("pages/PersonPage.qml"), { personKey: U.localName("" + p, U.hostOf(api.baseUrl)) })
    }
    function openImage(url, title) {
        // no slide-in: the image just appears
        pageStack.push(Qt.resolvedUrl("pages/ImageViewerPage.qml"), { source: U.thumb(url, 0), title: title || "" }, PageStackAction.Immediate)
    }
    function openGallery(images, index, title) {
        pageStack.push(Qt.resolvedUrl("pages/ImageViewerPage.qml"),
                       { images: images, index: index || 0, source: U.thumb(images[index || 0], 0), title: title || "" }, PageStackAction.Immediate)
    }
    function openVideo(url, title, pageUrl) {
        pageStack.push(Qt.resolvedUrl("pages/VideoPage.qml"),
                       { source: U.videoSrc(url), title: title || "", pageUrl: pageUrl || url })
    }
    // ---- videos on other sites' pages (components/MediaHosts.js) ----
    // The site is only contacted from here, only when the user allowed it: after a
    // tap, or for the slide on screen in Slides. Otherwise the page opens like any
    // web link.
    function isHostedVideo(url) { return MediaHosts.surely(url) }
    // a page that may hold a video (a Mastodon post): look, then play it or open the page
    function mayHoldVideo(url) { return settings.thirdPartyVideos && MediaHosts.supported(url) && !MediaHosts.surely(url) }
    function openMaybeVideo(url, title) {
        notify(qsTr("Looking up…"))
        resolveHosted(url, function(err, video) {
            if (err || !video) openWeb(url)
            else openVideo(video, title || "", url)
        })
    }
    function hostedVideoName(url) { return MediaHosts.hostName(url) }
    function isVideoPost(p) { return !!p && (!!p.videoUrl || (!!p.url && isHostedVideo(p.url))) }
    function playPost(p) {
        if (p.videoUrl) openVideo(p.videoUrl, p.title, p.url)
        else openHostedVideo(p.url, p.title)
    }
    property var _hosted: ({})          // page address -> { video, at }: links expire, so kept 20 min
    // The picture of a post that has a link: the server's; else the first picture in its own
    // text (free: it came with the post); else, for a video page, the video site's (setting).
    function postPicture(post) {
        if (!post) return ""
        if (post.thumbnail) return post.thumbnail
        if (!post.url) return ""
        return (post.body ? markdown.firstImage(post.body) : "") || videoPoster(post.url)
    }
    // A picture for a video post without one, from the video site (Third-party videos on):
    // page address -> picture ("" while asking or when there is none). Asked once per address.
    property var _posters: ({})
    property int postersRev: 0
    function videoPoster(url) {
        postersRev
        if (!settings.thirdPartyVideos || !url || !MediaHosts.hasPoster(url)) return ""
        if (_posters[url] !== undefined) return _posters[url]
        _posters[url] = ""
        MediaHosts.poster(url, function(pic) { if (pic) { _posters[url] = pic; postersRev++ } })
        return _posters[url]        // known at once when it follows from the address (YouTube)
    }
    function resolveHosted(url, cb) {
        if (!settings.thirdPartyVideos) { cb("not_allowed"); return }
        var known = _hosted[url]
        if (known && Date.now() - known.at < 1200000) { cb("", known.video); return }
        MediaHosts.resolve(url, function(err, video) {
            if (!err) _hosted[url] = { video: video, at: Date.now() }
            cb(err, video)
        })
    }
    function openHostedVideo(url, title) {
        if (!settings.thirdPartyVideos) { openWeb(url); return }
        var p = pageStack.push(Qt.resolvedUrl("pages/VideoPage.qml"),
                               { source: "", resolving: true, title: title || "", pageUrl: url })
        resolveHosted(url, function(err, video) {
            if (!p || p.pageUrl === undefined) return       // closed meanwhile
            p.resolving = false
            if (err) p.failure = qsTr("%1 didn't give a video for this page").arg(MediaHosts.hostName(url))
            else p.source = video
        })
    }
    // Image URL following the quality setting. size: "full" (screen-wide
    // media) or "thumb" (list thumbnails). Fixed sizes keep URLs stable, so
    // the disk cache hits and sources don't change while items lay out.
    readonly property int mediaPx: Math.round(Math.min(Screen.width, Screen.height)) || 1080
    function imgUrl(url, size) {
        var px = size === "thumb" ? 320 : mediaPx
        if (settings.imageQuality === "full") return U.thumb(url, size === "thumb" ? px : 0)
        return U.thumb(url, settings.imageQuality === "saver" ? px / 2 : px)
    }
    function openExternal(url) {
        Qt.openUrlExternally(url)
    }
    // Ordinary web links: in-app browser or the system browser (setting).
    function openWeb(url) {
        if (settings.openLinksWith === "inapp" && /^https?:/i.test(url))
            pageStack.push(Qt.resolvedUrl("pages/BrowserPage.qml"), { url: url })
        else
            openExternal(url)
    }

    // ---- reading filters ----
    // name@host, with the host left out when the setting is off.
    function who(person) {
        if (!person) return ""
        var q = person.qualifiedName || person.name || ""
        return settings.showInstanceNames ? q : U.splitName(q).name
    }
    // PieFed: what someone calls themselves in this community, behind their name.
    function flairOf(person) {
        var f = person && person.flair ? ("" + person.flair).trim() : ""
        return !f ? "" : " [" + (f.length > 24 ? f.substring(0, 23).trim() + "…" : f) + "]"
    }
    function whoFlair(person) { return who(person) + flairOf(person) }
    // The same for StyledText, with emoji as pictures.
    function flairHtml(person, size) {
        var f = flairOf(person)
        if (!f) return ""
        return (settings.colorEmoji ? markdown.emojify(f, Math.round(size * 1.15)) : "")
               || f.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }
    readonly property var postViews: ["smallcard", "card", "cardfull", "list", "slides"]
    function postViewName(v) {
        return ({ smallcard: qsTr("Small card"), card: qsTr("Medium card"), cardfull: qsTr("Full card"), list: qsTr("List"), slides: qsTr("Slides") })[v] || v
    }
    // PieFed: subscribe to a feed, or be notified of new posts in a topic (what PieFed
    // offers for topics). done() after the server agreed; g is changed in place.
    function groupLabel(kind, g) {
        return kind === "feed" ? (g.subscribed ? qsTr("Unsubscribe") : qsTr("Subscribe"))
                               : (g.activityAlert ? qsTr("Stop notifying me") : qsTr("Notify me of new posts"))
    }
    function toggleGroup(kind, g, done) {
        var feed = kind === "feed", want = feed ? !g.subscribed : !g.activityAlert
        var args = { subscribe: want }
        args[feed ? "feed_id" : "topic_id"] = g.id
        api.pf(feed ? "feed_subscribe" : "topic_subscribe", args, function(err) {
            if (err) { fail(err); return }
            if (feed) g.subscribed = want; else g.activityAlert = want
            notify(feed ? (want ? qsTr("Subscribed to %1").arg(g.name) : qsTr("Unsubscribed from %1").arg(g.name))
                        : (want ? qsTr("You'll be notified of new posts in %1").arg(g.name) : qsTr("No more notifications for %1").arg(g.name)))
            if (feed) api.refreshSite()
            if (done) done()
        })
    }
    // Posts you opened, up to 10 MB in memory (gone after a restart; the oldest go first): the
    // post and the comments loaded so far ("snap"), and where you were ({ commentId } or { y }).
    // Opening one again shows it as it was, without asking the server; Refresh loads it fresh.
    readonly property int keptPostsBytes: 10 * 1024 * 1024
    property var postPlaces: ({})
    property var _placeOrder: []
    function setPostPlace(postId, place) { keepPost(postId, { place: place }) }
    function keepPost(postId, fields) {
        var o = _placeOrder.filter(function(id) { return id !== postId })
        var v = postPlaces[postId] || {}
        for (var k in fields) v[k] = fields[k]
        if (fields.snap) v.bytes = JSON.stringify(fields.snap).length * 2      // UTF-16 in memory
        postPlaces[postId] = v
        o.push(postId)
        var total = 0
        for (var i = 0; i < o.length; i++) total += (postPlaces[o[i]] && postPlaces[o[i]].bytes) || 0
        while (total > keptPostsBytes && o.length > 1) {
            var gone = o.shift()
            total -= (postPlaces[gone] && postPlaces[gone].bytes) || 0
            delete postPlaces[gone]
        }
        _placeOrder = o
    }
    function forgetPosts() { postPlaces = {}; _placeOrder = [] }       // tests; and account switches
    // Names of people by id, looked up once (who made a PieFed feed).
    property var personNames: ({})
    // Heights of pictures whose size the server didn't tell, once seen.
    property var pictureRatios: ({})
    function postHidden(p) {
        return settings.hideBots && !!p.creator && !!p.creator.bot
    }
    // Comments stay in the thread (replies hang off them) but fold away.
    function commentHidden(c) {
        if (settings.hideBots && c.creator && c.creator.bot) return true
        var ks = (settings.filterCommentKeywords || "").toLowerCase().split(","), b = (c.body || "").toLowerCase()
        for (var i = 0; i < ks.length; i++) { var k = ks[i].trim(); if (k && b.indexOf(k) >= 0) return true }
        return false
    }

    // ---- haptics (QtFeedback, loaded only if available) ----
    Loader {
        id: hapticsLoader
        active: settingsGroup.haptics
        source: active ? "components/Haptics.qml" : ""
    }
    function buzz(strong) { if (hapticsLoader.item) hapticsLoader.item.play(!!strong) }

    // Where an ordinary web link goes: "inapp" (the in-app page), "browser", or "" (it is
    // something else: a picture, a video, a fediverse link that opens in Threadfish).
    function webLinkTarget(url) {
        var l = U.parseLink(url)
        if (l.type === "image" || U.isVideo(url) || (settings.thirdPartyVideos && isHostedVideo(url)) || mayHoldVideo(url)) return ""
        if (settings.openLinksInApp && api.ready && l.type !== "external") return ""
        return settings.openLinksWith === "inapp" && /^https?:/i.test(url) ? "inapp" : "browser"
    }
    // Route a tapped link: images to the viewer, fediverse objects in-app
    // (directly on this instance, via resolve_object elsewhere).
    function openLink(url) {
        var l = U.parseLink(url)
        if (l.type === "image") { openImage(url); return }
        if (U.isVideo(url)) { openVideo(url); return }
        if (settings.thirdPartyVideos && isHostedVideo(url)) { openHostedVideo(url); return }
        if (mayHoldVideo(url)) { openMaybeVideo(url); return }
        if (!settings.openLinksInApp || !api.ready || l.type === "external") { openWeb(url); return }
        var local = l.host === "" || l.host === U.hostOf(api.baseUrl)
        if (l.type === "community") { openCommunity(l.name); return }
        if (l.type === "user") { openPerson(l.name); return }
        if (local && l.type === "post") { openPost(l.id); return }
        if (local && l.type === "comment") {
            api.getComment(l.id, function(err, c) {
                if (err) openWeb(url); else openComment(c)
            })
            return
        }
        notify(qsTr("Looking up…"))
        api.resolveObject(url, function(err, r) {
            if (err || !r) { openWeb(url); return }
            if (r.post) openPost(r.post)
            else if (r.comment) openComment(r.comment)
            else if (r.community) openCommunity(r.community)
            else if (r.person) openPerson(r.person)
            else openWeb(url)
        })
    }

    // ---- moderation helpers ----
    function askReason(title, label, required, cb) {
        var d = pageStack.push(Qt.resolvedUrl("components/TextInputPage.qml"),
                               { title: title, label: label, required: required })
        d.accepted.connect(function() { cb(d.value) })
    }
    // PieFed bans only from communities on its own instance
    function canBanIn(community) { return !api.modCaps.localCommunityBanOnly || !community || community.local !== false }
    // scope: "community" | "site"; done(banned) afterwards
    function banUser(person, community, scope, ban, done) {
        var d = pageStack.push(Qt.resolvedUrl("pages/BanDialog.qml"),
                               { person: person, community: community || null, scope: scope, ban: ban })
        if (done) d.banDone.connect(function() { done(ban) })
    }
    // kind: post | comment | person | community. Purge deletes from the database.
    function purge(kind, id, what, done) {
        if (!api.modCaps.purge) { notify(qsTr("This server can't purge from the app")); return }
        askReason(qsTr("Purge %1").arg(what), qsTr("Reason. This deletes it permanently."), !!api.modCaps.reasonRequired, function(reason) {
            api.purge(kind, id, reason, function(err) {
                if (err) { fail(err); return }
                notify(qsTr("Purged"))
                if (done) done()
            })
        })
    }
    function blockInstance(instanceId, domain) {
        api.blockInstance(instanceId, true, function(err) {
            if (err) fail(err); else notify(qsTr("Blocked %1").arg(domain))
        })
    }
    // Settings backup: every ConfigurationGroup value except bookkeeping.
    readonly property var settingKeys: ["showNsfw", "blurNsfw", "markReadOnOpen", "hideRead", "showThumbnails", "compactPosts",
        "showScores", "notifications", "notifyClosed", "pollMinutes", "defaultListing", "defaultSort", "communitySort", "defaultCommentSort", "openLinksInApp",
        "postView", "inboxShowRead", "solidBackground", "markReadOnScroll", "showUpvotePercent", "commentNavButton", "fontScale",
        "filterKeywords", "filterCommunities", "imageQuality", "autoplaySlides", "muteVideos", "loopVideos", "thirdPartyVideos", "colorEmoji",
        "hideBots", "collapseReplies", "showAvatars", "showInstanceNames", "filterCommentKeywords", "rememberCommunitySort",
        "openLinksWith", "confirmDiscard", "haptics", "upvoteOnSave", "askUnsave", "askOpenLink", "hideMicroblogs", "gifsInText"]
    function exportableSettings() {
        var out = {}
        for (var i = 0; i < settingKeys.length; i++) out[settingKeys[i]] = settingsGroup[settingKeys[i]]
        return out
    }
    function importSettings(map) {
        if (!map || (Object.keys(map).length === 0)) return false
        for (var i = 0; i < settingKeys.length; i++)
            if (map[settingKeys[i]] !== undefined) settingsGroup[settingKeys[i]] = map[settingKeys[i]]
        localRev++
        return true
    }
    // ---- sharing ----
    Loader {
        id: shareLoader
        active: false
        source: "components/ShareHelper.qml"
    }
    // System share sheet; copies the link if Sailfish.Share isn't available.
    function shareLink(url, title) {
        shareLoader.active = true
        if (shareLoader.item) shareLoader.item.shareLink(url, title)
        else { Clipboard.text = url; notify(qsTr("Link copied")) }
    }
    // New post prefilled the way Lemmy's website crossposts: same title,
    // link and body, with a "cross-posted from" line and the body quoted.
    function crosspost(post) {
        if (!api.loggedIn) { notify(qsTr("Log in to crosspost")); return }
        var quoted = post.body ? "\n\n" + post.body.split("\n").map(function(l) { return "> " + l }).join("\n") : ""
        pageStack.push(Qt.resolvedUrl("pages/ComposePostPage.qml"),
                       { titleText: post.title, urlText: post.url || "", bodyText: "cross-posted from: " + post.apId + quoted,
                         initialNsfw: !!post.nsfw, initialAltText: post.altText || "", crosspostOf: post })
    }

    // For async callbacks: close `page` only if the user is still on it.
    function closePage(page) { if (pageStack.currentPage === page) pageStack.pop() }
    function openModTools() { pageStack.push(Qt.resolvedUrl("pages/ModToolsPage.qml")) }

    function notify(msg) { errorNotice.text = msg; errorNotice.show() }
    function errorText(err) { return U.error(err) }
    function fail(err) { notify(U.error(err)) }

    // ---- unread polling + system notifications ----
    Timer {
        interval: Math.max(1, settings.pollMinutes) * 60 * 1000
        // in the background only for notifications; coming back checks at once anyway
        running: api.loggedIn && (Qt.application.active || settings.notifications)
        repeat: true
        triggeredOnStart: true
        onTriggered: { api.refreshUnread(); api.checkNotifications(Qt.application.active) }     // the cover counts all accounts
    }
    Connections {
        target: Qt.application
        onActiveChanged: if (Qt.application.active && api.loggedIn) api.refreshUnread()
    }
    Connections {
        target: api
        onAuthExpired: app.notify(qsTr("Session expired — log in again from Accounts"))
    }
    function syncNotifyOptions() { api.setNotifyOptions(settings.notifications, settings.notifyClosed, settings.pollMinutes) }
    Connections {
        target: settingsGroup
        onNotificationsChanged: app.syncNotifyOptions()
        onNotifyClosedChanged: app.syncNotifyOptions()
        onPollMinutesChanged: app.syncNotifyOptions()
    }
    // a tap on a notification (also the one that started the app)
    function openNotification() {
        var p = typeof phone !== "undefined" ? phone.takePending().split("\n") : []
        if (p.length < 2) return
        app.activate()
        showNotification(p[0], p[1])
    }
    function showNotification(account, target) {
        var other = api.switchToAccountKey(account)
        if (other || !pageStack.currentPage) resetToFeed()
        if (target === "modtools")
            pageStack.push(Qt.resolvedUrl("pages/ModToolsPage.qml"), {}, PageStackAction.Immediate)
        else
            pageStack.push(Qt.resolvedUrl("pages/InboxPage.qml"), { kind: target.split(":")[1] || "reply" }, PageStackAction.Immediate)
    }
    // A link's picture in List view: open the link, after a question (setting).
    function openPostLink(url) {
        if (settings.askOpenLink) pageStack.push(Qt.resolvedUrl("pages/OpenLinkDialog.qml"), { url: url })
        else openLink(url)
    }
    // Opens a link once the page stack is still (after a dialog closed).
    property string _linkSoon: ""
    function openLinkSoon(url) { _linkSoon = url; linkSoon.start() }
    Timer {
        id: linkSoon
        interval: 50; repeat: true
        onTriggered: if (!pageStack.busy) { stop(); var u = app._linkSoon; app._linkSoon = ""; if (u) app.openLink(u) }
    }
    Timer {
        id: openSoon
        interval: 300; repeat: true; running: true      // once at the start, then per tap
        onTriggered: if (!pageStack.busy && pageStack.currentPage) { 
            stop(); app.syncNotifyOptions(); app.openNotification()
            if (api.currentAccount >= 0 && !api.loggedIn && api.tokenStorage === "locked")
                app.notify(qsTr("Your login is still locked by Sailfish OS. Swipe left and tap your account to unlock it, this is needed only once."))
        }
    }
    Connections { target: typeof phone !== "undefined" ? phone : null; ignoreUnknownSignals: true; onOpened: openSoon.start() }

    Rectangle {
        id: peekOverlay
        parent: app.contentItem ? app.contentItem : app
        anchors.fill: parent
        z: 10000
        visible: app.peekUrl !== ""
        color: Theme.rgba("black", 0.85)
        MediaImage {
            id: peekImage
            anchors.fill: parent
            anchors.margins: Theme.paddingLarge
            source: app.imgUrl(app.peekUrl, "full")
        }
        BusyIndicator { anchors.centerIn: parent; running: parent.visible && peekImage.status === Image.Loading; size: BusyIndicatorSize.Large }
    }

    Notice {
        id: errorNotice
        duration: Notice.Long
        verticalOffset: -Theme.paddingLarge
    }
}
