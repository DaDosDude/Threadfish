import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Everyone banned from the instance (admins; Lemmy: 0.19 /user/banned, 1.0 its own
// users with banned_only). Tap: the person; long press: unban.
Page {
    id: page
    property var items: []
    property var nextPage: 1            // 0.19: a page number; 1.0: a cursor; 0: no more
    property bool loading: false
    property string failure: ""

    // 0.19 {banned: [PersonView]}, 1.0 {items: [LocalUserView], next_page}
    function personOf(x) { return x.person || x }
    function loadMore() {
        if (loading || !nextPage) return
        loading = true
        var args = { limit: 50 }
        if (nextPage !== 1) args[typeof nextPage === "string" ? "page_cursor" : "page"] = nextPage
        api.pf("banned_users", args, function(err, r) {
            loading = false
            if (err) { failure = app.errorText(err); nextPage = 0; return }
            var got = (r.banned || r.items || []).map(personOf)
            items = items.concat(got)
            nextPage = r.next_page || 0         // 0.19 sends everyone at once
        })
    }
    function reload() { items = []; nextPage = 1; failure = ""; loadMore() }
    Component.onCompleted: loadMore()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.items
        header: PageHeader { title: qsTr("Banned from the instance"); description: api.instance }
        PullDownMenu {
            MenuItem { text: qsTr("Refresh"); onClicked: page.reload() }
        }
        delegate: ListItem {
            id: row
            readonly property var p: modelData
            contentHeight: Theme.itemSizeSmall
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                truncationMode: TruncationMode.Fade
                text: row.p.name + "@" + U.hostOf(row.p.actor_id || row.p.ap_id || "")
                color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
            }
            onClicked: app.openPerson(row.p.id)
            menu: Component { ContextMenu {
                MenuItem {
                    text: qsTr("Unban")
                    onClicked: row.remorseDelete(function() {
                        api.banFromSite(row.p.id, false, false, "", 0, function(err) {
                            if (err) { app.fail(err); return }
                            app.notify(qsTr("%1 unbanned").arg(row.p.name))
                            page.items = page.items.filter(function(x) { return x !== row.p })
                        })
                    })
                }
            } }
        }
        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.failure ? qsTr("Could not read the list") : qsTr("Nobody is banned")
            hintText: page.failure
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
