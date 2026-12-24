import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// PieFed's topics (the server's own grouping of communities, with sub-topics) or
// feeds (lists of communities people made), from api.getTopics / getFeeds. Tap: their posts.
Page {
    id: page
    property string kind: "topic"       // topic | feed
    property var rows: []               // flattened tree: { item, depth }
    property bool loading: false
    property string failure: ""

    function flatten(list, depth, out) {
        for (var i = 0; i < (list || []).length; i++) {
            out.push({ item: list[i], depth: depth })
            flatten(list[i].children, depth + 1, out)
        }
        return out
    }
    // Feeds: who made each one. PieFed sends only a number; the name is looked up for the
    // rows on screen, once per person (kept for the session in app.personNames).
    property int namesRev: 0
    function authorOf(g) {
        if (kind !== "feed" || !g.userId) return ""
        namesRev
        var known = app.personNames[g.userId]
        if (known !== undefined) return known
        app.personNames[g.userId] = ""
        api.pf("person_name", { person_id: g.userId }, function(err, r) {
            var p = r && r.person_view ? r.person_view.person : null
            if (err || !p) return
            app.personNames[g.userId] = (p.user_name || p.name) + "@" + U.hostOf(p.actor_id || "")
            page.namesRev++
        })
        return ""
    }
    function reload() {
        loading = true; failure = ""
        var done = function(err, list) {
            loading = false
            if (err) { failure = app.errorText(err); return }
            rows = flatten(list, 0, [])
        }
        if (kind === "topic") api.getTopics(done); else api.getFeeds(done)
    }
    Component.onCompleted: reload()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.rows
        header: PageHeader { title: page.kind === "topic" ? qsTr("Topics") : qsTr("Feeds"); description: api.instance }
        PullDownMenu {
            busy: page.loading
            MenuItem { text: qsTr("Refresh"); onClicked: page.reload() }
        }
        delegate: ListItem {
            id: row
            objectName: "groupRow"
            readonly property var g: modelData.item
            property int rev: 0
            contentHeight: Theme.itemSizeMedium
            onClicked: page.open(row.g)
            // long press: subscribe to a feed, or notifications for a topic
            menu: api.loggedIn ? groupMenu : null
            Component { id: groupMenu; ContextMenu {
                MenuItem {
                    text: (row.rev, app.groupLabel(page.kind, row.g))
                    onClicked: app.toggleGroup(page.kind, row.g, function() { row.rev++ })
                }
            } }
            Column {
                x: Theme.horizontalPageMargin + modelData.depth * Theme.paddingLarge * 2
                width: parent.width - x - Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    text: row.g.name
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: (page.authorOf(row.g) ? qsTr("by %1").arg(page.authorOf(row.g)) + " · " : "")
                          + qsTr("%n communities", "", row.g.communitiesCount || (row.g.communities || []).length)
                          + (row.g.subscribers ? " · " + qsTr("%1 subscribers").arg(U.count(row.g.subscribers)) : "")
                          + ((row.rev, row.g.subscribed) ? " · " + qsTr("subscribed") : "")
                          + ((row.rev, row.g.activityAlert) ? " · " + qsTr("notifying") : "")
                          + (row.g.nsfw ? " · NSFW" : "")
                }
            }
        }
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.failure ? qsTr("Could not load the list") : page.kind === "topic" ? qsTr("No topics") : qsTr("No feeds")
            hintText: page.failure
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
    function open(g) {
        var props = { groupTitle: g.name, group: g, groupKind: kind }
        props[kind === "topic" ? "topicId" : "feedId"] = g.id
        pageStack.push(Qt.resolvedUrl("FeedPage.qml"), props)
    }
}
