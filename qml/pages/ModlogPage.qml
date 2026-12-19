import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Public mod log, for the whole instance, one community, or one person.
Page {
    id: page
    property int communityId: 0
    property string communityName: ""
    property int personId: 0
    property string personName: ""
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false

    function reload() { model.clear(); items = []; nextPage = ""; exhausted = false; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped
    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getModlog(nextPage, communityId, personId, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
            for (var i = 0; i < r.items.length; i++) {
                items.push(r.items[i])
                model.append({ i: items.length - 1 })
            }
            nextPage = r.nextPage
            exhausted = r.items.length === 0 || !r.nextPage
        })
    }
    function open(e) {
        if (e.comment && e.comment.id) app.openComment({ id: e.comment.id, postId: e.comment.postId || (e.post ? e.post.id : 0) })
        else if (e.post && e.post.id) app.openPost(e.post.id)
        else if (e.person && e.person.id) app.openPerson(e.person)
        else if (e.community && e.community.id) app.openCommunity(e.community)
    }

    Component.onCompleted: reload()
    ListModel { id: model }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: model

        header: PageHeader { title: qsTr("Mod log"); description: page.personName ? page.personName : page.communityName ? page.communityName : page.communityId ? qsTr("Community %1").arg(page.communityId) : api.instance }

        PullDownMenu {
            busy: page.loading
            MenuItem { text: qsTr("Refresh"); onClicked: page.reload() }
        }

        delegate: ListItem {
            id: row
            readonly property var e: page.items[model.i] || null
            readonly property bool ok: !!e
            contentHeight: col.height + 2 * Theme.paddingMedium

            Icon {
                id: ic
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                source: row.ok ? U.modlogIcon(row.e.kind) : ""
                opacity: row.ok && row.e.revert ? 0.5 : 1
            }
            Column {
                id: col
                anchors { left: ic.right; leftMargin: Theme.paddingMedium; right: parent.right; rightMargin: Theme.horizontalPageMargin }
                y: Theme.paddingMedium
                spacing: Theme.paddingSmall / 2
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                    text: row.ok ? U.modlogText(row.e) : ""
                }
                EmojiLabel {
                    width: parent.width
                    visible: text.length > 0
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    plain: row.ok && row.e.comment ? "“" + markdown.plain(row.e.comment.body, 200) + "”" : ""
                }
                Label {
                    width: parent.width
                    visible: row.ok && !!row.e.reason
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.highlightColor
                    text: row.ok ? qsTr("Reason: %1").arg(row.e.reason) : ""
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: row.ok ? U.ago(row.e.publishedMs)
                                   + (row.e.expiresMs > 0 ? " · " + qsTr("until %1").arg(Qt.formatDate(new Date(row.e.expiresMs))) : "")
                                   + (row.e.community && !page.communityId ? " · " + (row.e.community.qualifiedName || row.e.community.name) : "")
                                 : ""
                }
            }
            onClicked: if (ok) page.open(e)
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: qsTr("No mod actions")
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
