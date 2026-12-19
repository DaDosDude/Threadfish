import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    property string type: api.searchTypes.indexOf("Posts") >= 0 ? "Posts" : api.searchTypes[0]
    property var community: null           // restrict to a community (posts/comments)
    property string query: ""
    property bool autoRun: false
    Component.onCompleted: if (autoRun && query) run(query)
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: true

    property int loadGen: 0
    function run(q) {
        query = q.trim()
        if (!query) return
        model.clear(); items = []; nextPage = ""; exhausted = false
        loading = false; loadGen++        // a new search drops the old one's replies
        // Paste of a URL or handle: resolve it directly.
        if (/^(https?:\/\/|[!@][A-Za-z0-9_]+@)/.test(query)) { app.openLink(query); return }
        loadMore()
    }

    function loadMore() {
        if (loading || exhausted || !query) return
        loading = true
        var gen = loadGen
        api.search(query, type, nextPage, community ? community.id : 0, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
            var n = 0, i
            var push = function(kind, data) { items.push({ kind: kind, data: data }); model.append({ i: items.length - 1, rev: 0 }); n++ }
            for (i = 0; i < r.communities.length; i++) push("community", r.communities[i])
            for (i = 0; i < r.users.length; i++) push("user", r.users[i])
            for (i = 0; i < r.posts.length; i++)
                if (!community || r.posts[i].community.id === community.id) push("post", r.posts[i])
            for (i = 0; i < r.comments.length; i++)
                if (!community || r.comments[i].community.id === community.id) push("comment", r.comments[i])
            nextPage = r.nextPage
            exhausted = n === 0 || !r.nextPage
        })
    }

    ListModel { id: model }

    SilicaListView {
        id: list
        pressDelay: 0       // galleries in the rows need the touch before the page does
        anchors.fill: parent
        model: model

        header: Column {
            width: list.width
            PageHeader { title: qsTr("Search"); description: (page.community ? page.community.qualifiedName : api.instance) + " · " + page.type }
            SearchField {
                id: field
                width: parent.width
                placeholderText: qsTr("Search, or paste a link / !community@host")
                text: page.query
                EnterKey.iconSource: "image://theme/icon-m-search"
                EnterKey.onClicked: { page.run(text); focus = false }
                Component.onCompleted: forceActiveFocus()
            }
        }

        PullDownMenu {
            busy: page.loading
            MenuItem {
                visible: !!page.community
                text: qsTr("Search everywhere")
                onClicked: { page.community = null; page.run(page.query) }
            }
            MenuItem {
                text: qsTr("Type: %1").arg(page.type)
                onClicked: {
                    var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"),
                                           { title: qsTr("Search type"), options: api.searchTypes, current: page.type })
                    p.selected.connect(function(v) { page.type = v; page.run(page.query) })
                }
            }
        }

        delegate: Loader {
            width: list.width
            property var entry: (model.rev, page.items[model.i]) || { kind: "post", data: U.EMPTY_POST }
            property int row: index
            sourceComponent: entry.kind === "post" ? postC : entry.kind === "comment" ? commentC : simpleC
        }

        Component {
            id: postC
            PostItem {
                readonly property var entry: parent ? parent.entry : null
                width: list.width
                post: entry ? entry.data : U.EMPTY_POST
                onClicked: app.openPost(entry.data)
                onAction: { var r = parent.row; app.postAction(entry.data, name, function() { model.setProperty(r, "rev", model.get(r).rev + 1) }) }
            }
        }
        Component {
            id: commentC
            CommentItem {
                readonly property var entry: parent ? parent.entry : null
                width: list.width
                comment: entry ? entry.data : U.EMPTY_COMMENT
                flat: true
                onToggleCollapse: app.openComment(entry.data)
                onReplyRequested: app.openComment(entry.data)
                onVoted: { var r = parent.row; app.commentAction(entry.data, U.voteActionFor(entry.data.myVote, newVote), function() { model.setProperty(r, "rev", model.get(r).rev + 1) }) }
            }
        }
        Component {
            id: simpleC
            BackgroundItem {
                readonly property var entry: parent ? parent.entry : null
                width: list.width
                height: Theme.itemSizeMedium
                Avatar {
                    id: av
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    source: entry.kind === "community" ? entry.data.icon : entry.data.avatar
                    fallback: entry.data.name
                }
                Column {
                    anchors { left: av.right; leftMargin: Theme.paddingMedium; right: parent.right
                              rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    EmojiLabel {
                        width: parent.width
                        truncationMode: TruncationMode.Fade
                        plain: entry.kind === "community" ? entry.data.title : entry.data.displayName
                    }
                    Label {
                        width: parent.width
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        text: entry.kind === "community"
                              ? "!" + entry.data.qualifiedName + " · " + qsTr("%1 subs").arg(U.count(entry.data.subscribers))
                              : "@" + entry.data.qualifiedName + " · " + qsTr("%1 posts").arg(U.count(entry.data.postCount))
                    }
                }
                onClicked: entry.kind === "community" ? app.openCommunity(entry.data) : app.openPerson(entry.data)
            }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading && !!page.query
            text: qsTr("No results")
            hintText: api.software === "piefed" ? qsTr("PieFed searches one type at a time — pull down to change it") : ""
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
