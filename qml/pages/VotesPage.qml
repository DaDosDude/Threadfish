import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Who voted on a post or comment (moderators and admins; PieFed and Lemmy).
Page {
    id: page
    property int postId: 0              // one of the two
    property int commentId: 0
    property var items: []
    property var nextPage: 1           // PieFed and Lemmy 0.19: a number; Lemmy 1.0: a cursor. 0: no more
    property bool loading: false
    property string failure: ""

    function loadMore() {
        if (loading || !nextPage) return
        loading = true
        var args = { page: nextPage, limit: 50 }
        args[postId ? "post_id" : "comment_id"] = postId || commentId
        api.pf(postId ? "post_votes" : "comment_votes", args, function(err, r) {
            loading = false
            if (err) { failure = app.errorText(err); nextPage = 0; return }
            var got = r.votes || []
            items = items.concat(got)
            // Lemmy 0.19 doesn't say whether there is more: a full page means maybe
            if (r.next_page !== undefined) nextPage = r.next_page || 0
            else nextPage = got.length >= 50 ? nextPage + 1 : 0
        })
    }
    Component.onCompleted: loadMore()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.items
        header: PageHeader { title: qsTr("Votes") }
        delegate: ListItem {
            contentHeight: Theme.itemSizeSmall
            Label {
                id: mark
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.score > 0 ? "▲" : "▼"
                color: modelData.score > 0 ? Theme.highlightColor : Theme.secondaryColor
            }
            Label {
                anchors { left: mark.right; leftMargin: Theme.paddingMedium; right: parent.right
                          rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                text: modelData.person.qualifiedName
                truncationMode: TruncationMode.Fade
            }
            onClicked: app.openPerson(modelData.person)
        }
        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.failure ? qsTr("Could not read the votes") : qsTr("No votes")
            hintText: page.failure
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
