import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// User profile with posts/comments; on your own profile also Saved.
Page {
    id: page
    function scrollToTop() { list.positionViewAtBeginning() }
    property string personKey            // id, "name" or "name@host"
    property var person: null
    property var moderates: []
    property string mode: "all"          // all | posts | comments
    property bool saved: false
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false
    readonly property bool isMe: !!person && api.isMine(person.id)

    function loadDetails() {
        api.getPerson(personKey, function(err, d) {
            if (err) { app.fail(err); return }
            person = d.person
            moderates = d.moderates || []
            personKey = "" + d.person.id
        })
    }

    function reload() { model.clear(); items = []; nextPage = ""; exhausted = false; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped

    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var key = saved ? (api.username || personKey) : personKey
        var gen = loadGen
        api.getPersonContent(key, nextPage, saved, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
            var batch = []
            for (var i = 0; i < r.posts.length; i++) batch.push({ kind: "post", data: r.posts[i] })
            for (var j = 0; j < r.comments.length; j++) batch.push({ kind: "comment", data: r.comments[j] })
            batch.sort(function(a, b) { return b.data.publishedMs - a.data.publishedMs })
            for (var k = 0; k < batch.length; k++) {
                items.push(batch[k])
                if (mode === "all" || mode === batch[k].kind + "s")
                    model.append({ i: items.length - 1, rev: 0 })
            }
            exhausted = batch.length === 0 || !r.nextPage || r.nextPage === nextPage
            nextPage = r.nextPage
            if (model.count < 5 && !exhausted) loadMore()
        })
    }

    function refilter() {
        model.clear()
        for (var i = 0; i < items.length; i++)
            if (mode === "all" || mode === items[i].kind + "s") model.append({ i: i, rev: 0 })
    }

    function bump(row) { model.setProperty(row, "rev", model.get(row).rev + 1) }

    Component.onCompleted: { loadDetails(); reload() }
    ListModel { id: model }

    RemorsePopup { id: adminRemorse }
    SilicaListView {
        id: list
        pressDelay: 0       // galleries in the rows need the touch before the page does
        anchors.fill: parent
        model: model

        PullDownMenu {
            busy: page.loading
            MenuItem {
                visible: !!page.person
                text: qsTr("Open in browser")
                onClicked: app.openExternal(page.person.actorId)
            }
            MenuItem {
                visible: !!page.person
                text: qsTr("Copy handle")
                onClicked: { Clipboard.text = "@" + page.person.qualifiedName; app.notify(qsTr("Copied")) }
            }
            MenuItem {
                visible: api.loggedIn && !!page.person && !page.isMe
                text: page.person && page.person.blocked ? qsTr("Unblock user") : qsTr("Block user")
                onClicked: {
                    var b = !page.person.blocked
                    api.blockPerson(page.person.id, b, function(err) {
                        if (err) { app.fail(err); return }
                        var p = page.person; p.blocked = b; page.person = null; page.person = p
                        app.notify(b ? qsTr("Blocked") : qsTr("Unblocked"))
                    })
                }
            }
            MenuItem {
                visible: api.isAdmin && !!page.person && !page.isMe && api.pfAvailable("admin_add") && !!page.person.local
                text: page.person && page.person.isAdmin ? qsTr("Remove as admin") : qsTr("Make admin")
                onClicked: {
                    var p = page.person, add = !p.isAdmin
                    adminRemorse.execute(add ? qsTr("Making %1 admin").arg(p.name) : qsTr("Removing %1 as admin").arg(p.name), function() {
                        api.pf("admin_add", { person_id: p.id, added: add }, function(err) {
                            if (err) { app.fail(err); return }
                            p.isAdmin = add; page.person = null; page.person = p
                            app.notify(add ? qsTr("%1 is now an admin").arg(p.name) : qsTr("%1 is no longer an admin").arg(p.name))
                        })
                    })
                }
            }
            MenuItem {
                visible: api.isAdmin && !!page.person && !page.isMe && !!api.modCaps.purge
                text: qsTr("Purge user")
                onClicked: app.purge("person", page.person.id, page.person.name, function() { app.closePage(page) })
            }
            MenuItem {
                visible: api.isAdmin && !!page.person && !page.isMe
                text: page.person && page.person.banned ? qsTr("Unban from instance") : qsTr("Ban from instance")
                onClicked: app.banUser(page.person, null, "site", !page.person.banned, function() {
                    var p = page.person; p.banned = !p.banned; page.person = null; page.person = p
                })
            }
            MenuItem {
                visible: !!page.person
                text: qsTr("Mod log")
                onClicked: pageStack.push(Qt.resolvedUrl("ModlogPage.qml"),
                                          { personId: page.person.id, personName: page.person.qualifiedName || page.person.name })
            }
            MenuItem {
                visible: page.isMe
                text: qsTr("Edit profile and account")
                onClicked: pageStack.push(Qt.resolvedUrl("AccountSettingsPage.qml"))
            }
            MenuItem {
                visible: api.loggedIn && !!page.person && !page.isMe && page.person.instanceId > 0
                         && U.hostOf(page.person.actorId) !== U.hostOf(api.baseUrl)
                text: qsTr("Block instance %1").arg(page.person ? U.hostOf(page.person.actorId) : "")
                onClicked: app.blockInstance(page.person.instanceId, U.hostOf(page.person.actorId))
            }
            MenuItem {
                visible: api.pfRev >= 0 && api.loggedIn && !!page.person && !page.isMe && api.pfAvailable("user_follow")
                text: app.followsUser(page.person) ? qsTr("Unfollow") : qsTr("Follow")
                onClicked: app.followUser(page.person, !app.followsUser(page.person), function() {
                    var p = page.person; page.person = null; page.person = p
                })
            }
            MenuItem {
                visible: !!page.person && !page.isMe && app.canNotify("user")
                text: app.notifyLabel("user", page.person)
                onClicked: app.toggleNotify("user", page.person, function() { var p = page.person; page.person = null; page.person = p })
            }
            MenuItem {
                visible: api.loggedIn && !!page.person && !page.isMe
                text: qsTr("Send message")
                onClicked: pageStack.push(Qt.resolvedUrl("MessagePage.qml"), { recipient: page.person })
            }
            MenuItem {
                visible: page.isMe
                text: page.saved ? qsTr("Show my content") : qsTr("Show saved")
                onClicked: { page.saved = !page.saved; page.reload() }
            }
            MenuItem {
                text: qsTr("Show: %1").arg(page.mode === "all" ? qsTr("Everything") : page.mode === "posts" ? qsTr("Posts") : qsTr("Comments"))
                onClicked: { page.mode = page.mode === "all" ? "posts" : page.mode === "posts" ? "comments" : "all"; page.refilter() }
            }
        }

        header: Column {
            width: list.width
            spacing: Theme.paddingMedium

            PageHeader { title: page.saved ? qsTr("Saved") : (page.person ? page.person.displayName : page.personKey); description: page.person ? page.person.qualifiedName : "" }
            Image {
                readonly property bool shown: !!page.person && !!page.person.banner && !page.saved
                visible: shown
                width: parent.width
                height: shown ? width / 3 : 0
                source: shown ? app.imgUrl(page.person.banner, "full") : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: width
                clip: true
            }
            Row {
                visible: !!page.person && !page.saved
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingLarge
                Avatar {
                    always: true
                    source: page.person ? page.person.avatar : ""
                    fallback: page.person ? page.person.name : ""
                    size: Theme.iconSizeLarge
                    MouseArea { anchors.fill: parent; enabled: !!page.person && !!page.person.avatar; onClicked: app.openImage(page.person.avatar) }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Label {
                        text: page.person ? qsTr("%1 posts · %2 comments").arg(U.count(page.person.postCount)).arg(U.count(page.person.commentCount)) : ""
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.highlightColor
                    }
                    Label {
                        text: page.person && page.person.publishedMs ? qsTr("Joined %1").arg(U.date(page.person.publishedMs)) : ""
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                    }
                    Label {
                        visible: !!page.person && !!(page.person.isAdmin || page.person.bot || page.person.banned || page.person.blocked)
                        text: page.person ? [page.person.isAdmin ? qsTr("admin") : "", page.person.bot ? qsTr("bot") : "",
                                             page.person.banned ? qsTr("banned") : "", page.person.blocked ? qsTr("blocked") : ""]
                                            .filter(function(s) { return s }).join(" · ") : ""
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryHighlightColor
                    }
                }
            }
            MarkdownView {
                visible: !!page.person && !!page.person.bio && !page.saved
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                text: page.person && page.person.bio ? page.person.bio : ""
            }
            Label {
                visible: page.moderates.length > 0 && !page.saved
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("Moderates: %1").arg(page.moderates.map(function(c) { return c.qualifiedName }).join(", "))
            }
            SectionHeader {
                text: page.mode === "all" ? qsTr("Overview") : page.mode === "posts" ? qsTr("Posts") : qsTr("Comments")
            }
        }

        delegate: Loader {
            width: list.width
            property var entry: (model.rev, page.items[model.i]) || { kind: "post", data: U.EMPTY_POST }
            sourceComponent: entry.kind === "post" ? postDelegate : commentDelegate
            property int row: index
        }

        Component {
            id: postDelegate
            PostItem {
                // created outside the Loader's context: read state via parent
                readonly property var entry: parent ? parent.entry : null
                readonly property int row: parent ? parent.row : -1
                width: list.width
                post: entry ? entry.data : U.EMPTY_POST
                onAction: { var r = row; app.postAction(entry.data, name, function() { page.bump(r) }, function() { model.remove(r) }) }
                onClicked: app.openPost(entry.data)
            }
        }
        Component {
            id: commentDelegate
            CommentItem {
                readonly property var entry: parent ? parent.entry : null
                readonly property int row: parent ? parent.row : -1
                width: list.width
                comment: entry ? entry.data : U.EMPTY_COMMENT
                flat: true
                onToggleCollapse: app.openComment(entry.data)
                onVoted: { var r = row; app.commentAction(entry.data, U.voteActionFor(entry.data.myVote, newVote), function() { page.bump(r) }) }
                onReplyRequested: app.openComment(entry.data)
                onEditRequested: app.openComment(entry.data)
                onSaveRequested: {
                    var c = entry.data, r = row
                    app.commentAction(c, "save", function() { page.bump(r) })
                }
                onDeleteRequested: app.openComment(entry.data)
                onReportRequested: app.openComment(entry.data)
                onRemoveRequested: app.openComment(entry.data)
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
                text: page.saved ? qsTr("Nothing saved") : qsTr("Nothing here")
                color: Theme.secondaryColor
            }
        }
        VerticalScrollDecorator {}
    }
}
