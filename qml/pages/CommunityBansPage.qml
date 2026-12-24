import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Who is banned from a community (PieFed: moderators, admins). Tap: the person;
// long press: unban.
Page {
    id: page
    property var community
    property var items: []
    property int nextPage: 1
    property bool loading: false
    property string failure: ""

    function loadMore() {
        if (loading || !nextPage) return
        loading = true
        api.pf("community_bans", { community_id: community.id, page: nextPage, limit: 50 }, function(err, r) {
            loading = false
            if (err) { failure = app.errorText(err); nextPage = 0; return }
            var got = (r.items || []).filter(function(b) { return b.banned_user && !b.expired })
            items = items.concat(got)
            nextPage = r.next_page ? parseInt(r.next_page, 10) || 0 : 0
        })
    }
    function reload() { items = []; nextPage = 1; failure = ""; loadMore() }
    Component.onCompleted: loadMore()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.items
        header: PageHeader { title: qsTr("Banned"); description: page.community.qualifiedName }
        PullDownMenu {
            MenuItem { text: qsTr("Refresh"); onClicked: page.reload() }
        }
        delegate: ListItem {
            id: row
            readonly property var b: modelData
            contentHeight: Theme.itemSizeMedium
            Column {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    text: row.b.banned_user.user_name || row.b.banned_user.name
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: (row.b.expires_at ? qsTr("until %1").arg(row.b.expires_at.substring(0, 10)) : qsTr("permanent"))
                          + (row.b.reason ? " · " + row.b.reason : "")
                }
            }
            onClicked: app.openPerson(row.b.banned_user.id)
            menu: Component { ContextMenu {
                MenuItem {
                    text: qsTr("Unban")
                    onClicked: row.remorseDelete(function() {
                        api.banFromCommunity(page.community.id, row.b.banned_user.id, false, false, "", 0, function(err) {
                            if (err) { app.fail(err); return }
                            app.notify(qsTr("Unbanned"))
                            page.items = page.items.filter(function(x) { return x !== row.b })
                        })
                    })
                }
            } }
        }
        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.failure ? qsTr("Could not read the bans") : qsTr("Nobody is banned")
            hintText: page.failure
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
