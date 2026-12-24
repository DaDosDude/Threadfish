import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U
import "../components/LocalFeed.js" as LocalFeed

// Front page, one community, or a PieFed topic or feed. The main feed has MenuPage attached to its
// right (swipe left): account, destinations, feeds, communities.
Page {
    id: page
    property int communityId: 0
    property string communityName: ""
    property var community: null

    readonly property bool isCommunity: communityId > 0 || communityName.length > 0
    // PieFed: the posts of a topic or a feed (GroupsPage)
    property int topicId: 0
    property int feedId: 0
    property string groupTitle: ""
    property var group: null            // the topic or feed itself (subscribe, notifications)
    property string groupKind: ""
    readonly property bool isGroup: topicId > 0 || feedId > 0
    readonly property bool isMain: !isCommunity && !isGroup
    readonly property bool slides: app.postView === "slides"
    function startListing() {
        var l = app.pref("defaultListing")
        return l && api.listingTypes.indexOf(l) >= 0 ? l : (api.loggedIn ? "Subscribed" : "All")
    }
    // The main feed: All, Subscribed, Local… each keep their own sort (pref sortAll, …),
    // else the default post sort (Settings).
    function startSort() {
        var own = isCommunity || isGroup ? app.pref("communitySort") : app.pref("sort" + listingType)
        if (own && api.postSorts.indexOf(own) >= 0) return own
        var v = app.pref("defaultSort")
        return v && api.postSorts.indexOf(v) >= 0 ? v : api.defaultPostSort
    }
    property string listingType: startListing()
    onListingTypeChanged: if (isMain) sort = startSort()
    property string sort: startSort()
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false
    property bool offline: false
    property var items: []
    property var seen: ({})
    readonly property bool canPost: api.loggedIn && (!isCommunity || (!!community && (!community.postingRestricted || api.canModerate(community.id))))
    function scrollToTop() { list.scrollToTop() }
    function chooseSort() { pick(qsTr("Sort"), api.postSorts, sort, function(v) { page.setSort(v) }) }
    function search() {
        pageStack.push(Qt.resolvedUrl("SearchPage.qml"), isCommunity && community ? { community: community } : {})
    }

    // The menu page sits to the right of the main feed.
    property Item menuPage: null
    onStatusChanged: if (status === PageStatus.Active && isMain && !canNavigateForward)
                         menuPage = pageStack.pushAttached(Qt.resolvedUrl("MenuPage.qml"), { feedPage: page })

    readonly property string cacheKey: "feed:" + (isCommunity ? "c" + (communityId || communityName) : topicId ? "t" + topicId : feedId ? "f" + feedId : listingType) + ":" + sort

    function reload() {
        model.clear()      // before resetting items: rows bind to items[i]
        items = []
        seen = {}
        nextPage = ""
        exhausted = false
        offline = false
        showingCache = false
        loading = false
        loadGen++                // drop replies for the previous feed
        readUpTo = -1
        skipRun = 0; fillRun = 0; sparse = false
        loadMore()
        if (isCommunity)
            api.getCommunity(communityId > 0 ? "" + communityId : communityName, function(err, c) {
                if (err) { app.fail(err); return }
                community = c
                if (!communityId) communityId = c.id
                app.visited(c)
            })
    }

    function accept(p) {
        if (seen[p.id]) return false
        if (p.nsfw && !app.settings.showNsfw && !(isCommunity && community && community.nsfw)) return false
        if (p.read && app.settings.hideRead && isMain) return false
        if (p.creatorBlocked || p.hidden) return false
        if (app.postHidden(p)) return false
        // PieFed files Mastodon-style posts under a local "microblogs" community.
        // Its website and newer servers leave them out of Local; older ones don't, so filter here too.
        if (skipsMicroblogs
                && p.community && p.community.local && p.community.name === "microblogs") return false
        if (U.filtered(p, app.settings.filterKeywords, isCommunity ? "" : app.settings.filterCommunities)) return false
        return true
    }

    function addItems(list) {
        var added = 0
        for (var i = 0; i < list.length; i++) {
            var p = list[i]
            if (!accept(p)) continue
            seen[p.id] = true
            items.push(p)
            model.append({ i: items.length - 1, rev: 0 })
            added++
        }
        return added
    }

    // First page: show the saved copy at once, then swap in the fresh one
    // (or, if the user already scrolled, append what's new below).
    property bool showingCache: false
    property int loadGen: 0
    property int skipRun: 0
    readonly property bool skipsMicroblogs: isMain && listingType === "Local" && api.software === "piefed" && app.settings.hideMicroblogs
    property bool sparse: false         // a page held few posts that aren't microblogs: get several at once
    property var localMix: null         // a small server's local communities, combined (LocalFeed.js)
    function fetchPosts(opts, cb) {
        if (!skipsMicroblogs) { api.getPosts(opts, cb); return }
        opts.limit = 50                 // most of them may be skipped
        if (opts.page !== "") {
            if (localMix) LocalFeed.next(localMix, api, cb)
            else if (sparse) LocalFeed.ahead(api, opts, 4, cb)
            else api.getPosts(opts, cb)
            return
        }
        var gen = loadGen
        LocalFeed.communities(api, function(list) {
            if (gen !== loadGen) return
            localMix = list ? LocalFeed.start(list, opts.sort) : null
            if (localMix) LocalFeed.next(localMix, api, cb); else api.getPosts(opts, cb)
        })
    }
    // Few posts left after filtering: no scrolling will ask for the next page.
    Timer {
        id: fillTimer
        interval: 50
        onTriggered: if (!page.slides && page.fillRun < 10 && list.contentHeight - list.contentY - list.height < list.height * 0.5) { page.fillRun++; page.loadMore() }
    }
    property int fillRun: 0
    function loadMore() {
        if (loading || exhausted || !api.ready) return
        loading = true
        var first = nextPage === ""
        if (first && model.count === 0) {
            var saved = api.cacheGet(cacheKey)
            if (saved && saved.length) { addItems(saved); showingCache = true }
        }
        var opts = { sort: sort, type: listingType, page: nextPage }
        if (communityId > 0) opts.communityId = communityId
        else if (communityName) opts.communityName = communityName
        else if (topicId > 0) opts.topicId = topicId
        else if (feedId > 0) opts.feedId = feedId
        var gen = loadGen
        fetchPosts(opts, function(err, res) {
            if (gen !== loadGen) return           // feed or sort changed meanwhile
            loading = false
            if (err) {
                exhausted = true
                if (showingCache) {
                    offline = true
                    app.notify(qsTr("Offline — showing saved copy"))
                } else {
                    app.fail(err)
                }
                return
            }
            if (first) api.cachePut(cacheKey, res.items)
            if (first && showingCache) {
                showingCache = false
                if (list.contentY - list.originY < list.height / 2) {
                    model.clear(); items = []; seen = {}; readUpTo = -1
                } else {
                    // keep what's on screen up to date
                    for (var u = 0; u < res.items.length; u++) {
                        var r = rowOfPost(res.items[u].id)
                        if (r >= 0) { items[model.get(r).i] = res.items[u]; bump(r) }
                    }
                }
            }
            var added = addItems(res.items)
            sparse = skipsMicroblogs && !localMix && added < 10 * (res.pages || 1)
            var asked = nextPage
            nextPage = res.nextPage
            // a cursor that doesn't move would fetch the same page forever
            exhausted = res.items.length === 0 || !res.nextPage || (!first && res.nextPage === asked)
            // filters swallowed a page: try the next one, a few times in a row at most
            skipRun = added === 0 ? skipRun + 1 : 0
            if (added === 0 && !exhausted && skipRun < 5) loadMore()
            else if (added > 0 && added < 10 && !exhausted) fillTimer.restart()
        })
    }

    function bump(row) { if (row >= 0 && row < model.count) model.setProperty(row, "rev", model.get(row).rev + 1) }
    function itemAt(row) { return items[model.get(row).i] }
    function rowOfPost(id) {
        for (var j = 0; j < model.count; j++) if (itemAt(j).id === id) return j
        return -1
    }

    function act(post, action) {
        app.postAction(post, action,
                       function() { page.bump(page.rowOfPost(post.id)) },
                       function() { var r = page.rowOfPost(post.id); if (r >= 0) model.remove(r) })
    }

    Connections {
        target: app
        onBlocked: {
            if (kind === "community" && page.isCommunity) return        // looking at it right now
            for (var r = model.count - 1; r >= 0; r--) {
                var p = page.itemAt(r)
                if ((kind === "user" ? p.creator.id : p.community.id) === id) model.remove(r)
            }
            if (model.count < 10) page.loadMore()
        }
    }

    function openPostAt(row) {
        var p = itemAt(row)
        if (api.loggedIn && app.settings.markReadOnOpen) { p.read = true; bump(row) }
        var pp = pageStack.push(Qt.resolvedUrl("PostPage.qml"), { post: p, postId: p.id })
        pp.postEdited.connect(page.postUpdated)
    }

    function postUpdated(p) {
        for (var k = 0; k < items.length; k++)
            if (items[k].id === p.id) {
                items[k] = p
                for (var j = 0; j < model.count; j++) if (model.get(j).i === k) { bump(j); break }
            }
    }

    function pick(title, options, current, cb, labels) {
        var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"),
                               { title: title, options: options, current: current, labels: labels || [] })
        p.selected.connect(cb)
    }

    function moreMenu() {
        var opts = ["view", "refresh", "hideread"]
        var labels = [qsTr("View: %1").arg(U.prettySort(app.postView)), qsTr("Refresh"),
                      app.settings.hideRead ? qsTr("Show read posts") : qsTr("Hide read posts")]
        if (isGroup && group && api.loggedIn) { opts.push("group"); labels.push(app.groupLabel(groupKind, group)) }
        if (isCommunity && community) {
            if (api.loggedIn) { opts.push("subscribe"); labels.push(community.subscribed !== "NotSubscribed" ? qsTr("Unsubscribe") : qsTr("Subscribe")) }
            opts.push("favorite"); labels.push(app.isFavorite(community) ? qsTr("Remove from favourites") : qsTr("Add to favourites"))
            opts.push("info"); labels.push(qsTr("Community info"))
        }
        opts.push("settings"); labels.push(qsTr("Settings"))
        pick(qsTr("More"), opts, "", function(v) {
            if (v === "view") pick(qsTr("Post view"), app.postViews, app.postView,
                                   function(m) { app.setPref("postView", m) }, app.postViews.map(app.postViewName))
            else if (v === "refresh") reload()
            else if (v === "hideread") { app.settings.hideRead = !app.settings.hideRead; reload() }
            else if (v === "subscribe") toggleSubscribe()
            else if (v === "group") app.toggleGroup(groupKind, group)
            else if (v === "favorite") app.toggleFavorite(community)
            else if (v === "info") pageStack.push(Qt.resolvedUrl("CommunityInfoPage.qml"), { community: community })
            else if (v === "settings") pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
        }, labels)
    }

    function toggleSubscribe() {
        var follow = community.subscribed === "NotSubscribed"
        api.followCommunity(community.id, follow, function(err, c) {
            if (err) { app.fail(err); return }
            var merged = community
            merged.subscribed = c.subscribed || (follow ? "Pending" : "NotSubscribed")
            community = null
            community = merged
            api.refreshSite()
        })
    }

    function goTo(dest) {
        if (dest === "explore") pageStack.push(Qt.resolvedUrl("CommunitiesPage.qml"))
        else if (dest === "topics") pageStack.push(Qt.resolvedUrl("GroupsPage.qml"), { kind: "topic" })
        else if (dest === "feeds") pageStack.push(Qt.resolvedUrl("GroupsPage.qml"), { kind: "feed" })
        else if (dest === "inbox") pageStack.push(Qt.resolvedUrl("InboxPage.qml"))
        else if (dest === "profile") app.openPerson(api.username)
        else if (dest === "saved") pageStack.push(Qt.resolvedUrl("PersonPage.qml"), { personKey: api.username, saved: true })
        else if (dest === "settings") pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
        else if (dest === "accounts") pageStack.push(Qt.resolvedUrl("AccountsPage.qml"))
        else if (dest === "moderation") app.openModTools()
    }

    // ---- mark read on scroll ----
    property int readUpTo: -1
    function markScrolledRead() {
        if (!app.settings.markReadOnScroll || !api.loggedIn || slides) return
        var first = list.indexAt(10, list.contentY + 5)
        if (first < 0) return
        for (var r = readUpTo + 1; r < first; r++) {
            var p = itemAt(r)
            if (!p.read) {
                p.read = true
                bump(r)
                api.markPostRead(p.id, true, function() {})
            }
        }
        readUpTo = Math.max(readUpTo, first - 1)
    }
    Timer { id: readTimer; interval: 700; onTriggered: page.markScrolledRead() }

    property string accountKey: api.currentAccount + "|" + api.instance + "|" + api.apiLabel + "|" + api.loggedIn
    onAccountKeyChanged: if (isMain) {
        listingType = startListing()
        sort = startSort()
        reload()
    }
    onSlidesChanged: { var r = list.currentIndex; list.positionViewAtIndex(Math.max(0, r), ListView.Beginning) }
    // Per-community sort memory (Settings → Remember sort per community).
    readonly property string sortKey: "sort/" + (communityId || communityName)
    function setSort(v) {
        sort = v
        if (isCommunity && app.settings.rememberCommunitySort) api.setAccountValue(sortKey, v)
        if (isMain) app.setPref("sort" + listingType, v)     // per feed (All, Local…) and account
        reload()
    }
    Component.onCompleted: {
        if (isMain && !app.rootFeed) app.rootFeed = page
        if (isCommunity) {      // its own default (Settings), unless this community has a remembered one
            var cs = app.pref("communitySort")
            if (cs && api.postSorts.indexOf(cs) >= 0) sort = cs
        }
        if (isCommunity && app.settings.rememberCommunitySort) {
            var s = api.accountValue(sortKey, "")
            if (s && api.postSorts.indexOf(s) >= 0) sort = s
        }
        reload()
    }

    ListModel { id: model }

    SilicaListView {
        id: list
        pressDelay: 0       // galleries in the rows need the touch before the page does
        anchors.fill: parent
        model: model
        snapMode: page.slides ? ListView.SnapOneItem : ListView.NoSnap
        highlightRangeMode: page.slides ? ListView.StrictlyEnforceRange : ListView.NoHighlightRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: page.slides ? height : 0
        cacheBuffer: page.slides ? height : 2 * height

        onContentYChanged: {
            if (app.settings.markReadOnScroll) readTimer.restart()
            // Fetch the next page while 1.5 screens are still left to read.
            if (!page.slides && count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        }

        header: Item {
            width: list.width
            height: page.slides ? 0 : header.height
            PageHeader {
                id: header
                visible: !page.slides
                title: page.isCommunity ? (page.community ? page.community.title : page.communityName)
                     : page.isGroup ? page.groupTitle
                                        : U.prettySort(page.listingType)
                description: U.prettySort(page.sort) + (page.offline ? " · " + qsTr("offline") : "")
                             + (page.isCommunity && page.community ? " · " + qsTr("%1 subscribers").arg(U.count(page.community.subscribers)) : "")
            }
        }

        // Most used at the bottom (the first one reached).
        PullDownMenu {
            busy: page.loading
            MenuItem {
                text: qsTr("More…")
                onClicked: page.moreMenu()
            }
            MenuItem {
                visible: page.isMain && api.loggedIn && api.unread > 0
                text: qsTr("Inbox (%1)").arg(api.unread)
                onClicked: page.goTo("inbox")
            }
            MenuItem {
                text: qsTr("Search")
                onClicked: page.search()
            }
            MenuItem {
                text: qsTr("Sort: %1").arg(U.prettySort(page.sort))
                onClicked: page.chooseSort()
            }
            MenuItem {
                visible: page.canPost
                text: qsTr("New post")
                onClicked: pageStack.push(Qt.resolvedUrl("ComposePostPage.qml"), page.isCommunity ? { community: page.community } : {})
            }
            MenuItem {
                text: qsTr("Refresh")
                onClicked: { page.reload(); api.refreshUnread() }
            }
        }

        delegate: Loader {
            width: list.width
            property var p: (model.rev, page.items[model.i]) || U.EMPTY_POST
            property int row: index
            sourceComponent: page.slides ? slideDelegate : cardDelegate
        }

        Component {
            id: cardDelegate
            PostItem {
                readonly property int row: parent ? parent.row : -1
                width: list.width
                post: parent ? parent.p : U.EMPTY_POST
                showCommunity: !page.isCommunity
                onAction: page.act(post, name)
                onClicked: page.openPostAt(row)
            }
        }
        Component {
            id: slideDelegate
            PostSlide {
                readonly property int row: parent ? parent.row : -1
                width: list.width
                height: list.height
                post: parent ? parent.p : U.EMPTY_POST
                current: list.currentIndex === row
                pageActive: page.status === PageStatus.Active
                onAction: page.act(post, name)
                onOpened: page.openPostAt(row)
            }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        onCurrentIndexChanged: if (page.slides && currentIndex >= count - 5) page.loadMore()

        footer: Item {
            width: list.width
            height: page.slides ? 0 : Theme.itemSizeLarge
            BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count > 0; size: BusyIndicatorSize.Medium }
            Label {
                anchors.centerIn: parent
                visible: page.exhausted && list.count > 0 && !page.loading
                text: page.offline ? qsTr("Offline copy") : qsTr("That's everything")
                color: Theme.secondaryColor
                font.pixelSize: Theme.fontSizeSmall
            }
        }

        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: api.ready ? qsTr("Nothing here") : qsTr("No instance")
            hintText: !api.ready ? qsTr("Pull down to add an account")
                    : (page.isMain && page.listingType === "Subscribed") ? qsTr("Subscribe to communities, or swipe left to switch feed")
                    : page.skipsMicroblogs ? qsTr("Only microblogs here, and those are hidden in Local (Settings). Or try another sort")
                    : qsTr("Try another sort")
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }


}
