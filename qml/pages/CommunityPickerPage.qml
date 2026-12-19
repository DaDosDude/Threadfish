import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Pick a community: typing filters the subscriptions at once (any part of the
// name, so "dos" finds "msdos"); Enter also searches the whole server.
Page {
    id: page
    signal picked(var community)
    property bool loading: false
    property var subs: []
    property int gen: 0

    property alias filterField: field

    // Rows change in place: only what differs is touched while you type.
    function show(list) {
        for (var i = 0; i < list.length; i++) {
            var c = JSON.stringify(list[i])
            if (i >= model.count) model.append({ c: c })
            else if (model.get(i).c !== c) model.setProperty(i, "c", c)
        }
        if (model.count > list.length) model.remove(list.length, model.count - list.length)
    }
    function filtered(q) { return U.filterCommunities(subs, q) }

    function loadSubs() {
        loading = true
        var g = ++gen
        api.getCommunities({ type: "Subscribed", sort: api.communitySorts.indexOf("NameAsc") >= 0 ? "NameAsc" : api.communitySorts[0] },
                           function(err, r) {
                               if (g !== gen) return
                               loading = false
                               if (err) { app.fail(err); return }
                               // moderated communities count as the user's own too
                               var list = r ? r.items : [], seen = {}
                               for (var i = 0; i < list.length; i++) seen[list[i].id] = true
                               var own = api.site.follows || []
                               for (var j = 0; j < own.length; j++) if (own[j].moderated && !seen[own[j].id]) list.push(own[j])
                               list.sort(function(a, b) { return String(a.name).toLowerCase() < String(b.name).toLowerCase() ? -1 : 1 })
                               subs = list
                               show(subs)
                           })
    }
    // Enter: matching subscriptions first, then what the server finds
    function load(q) {
        q = (q || "").trim()
        if (q.length < 2) { show(filtered(q)); return }
        var mine = filtered(q)
        show(mine)
        loading = true
        var g = ++gen
        api.search(q, "Communities", "", 0, function(err, r) {
            if (g !== gen) return
            loading = false
            if (err) { app.fail(err); return }
            var seen = {}, out = mine.slice(0)
            for (var i = 0; i < mine.length; i++) seen[mine[i].id] = true
            var found = r ? r.communities : []
            for (var j = 0; j < found.length; j++) if (!seen[found[j].id]) out.push(found[j])
            show(out)
        })
    }

    Component.onCompleted: loadSubs()
    ListModel { id: model }

    // Above the list, not in its header: Qt 5.6 rebuilds a header when the model
    // changes, and the keyboard closed after every letter.
    Column {
        id: top
        width: parent.width
        z: 1
        PageHeader { title: qsTr("Choose community") }
        SearchField {
            id: field
            width: parent.width
            placeholderText: qsTr("Search communities")
            EnterKey.iconSource: "image://theme/icon-m-search"
            EnterKey.onClicked: page.load(text)
            onTextChanged: { page.gen++; page.loading = false; page.show(page.filtered(text)) }
        }
    }

    SilicaListView {
        id: list
        anchors { top: top.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        clip: true
        model: model
        currentIndex: -1        // a current row would take the focus from the field
        delegate: BackgroundItem {
            readonly property var c: JSON.parse(model.c)
            height: Theme.itemSizeMedium
            Avatar {
                id: ic
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                source: c.icon
                fallback: c.name
            }
            Column {
                anchors { left: ic.right; leftMargin: Theme.paddingMedium; right: parent.right
                          rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                EmojiLabel { width: parent.width; plain: c.title; truncationMode: TruncationMode.Fade }
                Label {
                    width: parent.width
                    text: c.qualifiedName
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    truncationMode: TruncationMode.Fade
                }
            }
            onClicked: { page.picked(c); pageStack.pop() }
        }
        ViewPlaceholder { enabled: list.count === 0 && !page.loading; text: qsTr("No communities") }
        BusyIndicator { anchors.centerIn: parent; running: page.loading; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
