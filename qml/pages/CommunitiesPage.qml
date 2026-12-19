import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    function scrollToTop() { list.positionViewAtBeginning() }
    property string listingType: api.loggedIn ? "Subscribed" : "All"
    property string sort: api.communitySorts.length ? api.communitySorts[0] : ""
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false

    function reload() { model.clear(); nextPage = ""; exhausted = false; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped
    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getCommunities({ type: listingType, sort: sort, page: nextPage, showNsfw: app.settings.showNsfw }, function(err, res) {
            if (gen !== loadGen) return
            loading = false
            if (err) { app.fail(err); exhausted = true; return }
            for (var i = 0; i < res.items.length; i++) model.append({ c: JSON.stringify(res.items[i]) })
            nextPage = res.nextPage
            exhausted = res.items.length === 0 || !res.nextPage
        })
    }
    function pick(title, options, current, cb) {
        var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"), { title: title, options: options, current: current })
        p.selected.connect(cb)
    }

    Component.onCompleted: reload()
    ListModel { id: model }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: model
        header: Column {
            width: list.width
            PageHeader { title: qsTr("Explore"); description: U.prettySort(page.listingType) + " · " + U.prettySort(page.sort) }
            SearchField {
                width: parent.width
                placeholderText: qsTr("Search communities")
                EnterKey.iconSource: "image://theme/icon-m-search"
                EnterKey.onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"), { type: "Communities", query: text, autoRun: true })
            }
        }

        PullDownMenu {
            busy: page.loading
            MenuItem {
                text: qsTr("Random community")
                onClicked: {
                    var pg = api.apiLabel.indexOf("v4") >= 0 ? "" : "" + (1 + Math.floor(Math.random() * 10))
                    api.getCommunities({ type: "All", sort: api.communitySorts[0], page: pg }, function(err, r) {
                        if (err || !r.items.length) { app.fail(err || "couldnt_find_community"); return }
                        app.openCommunity(r.items[Math.floor(Math.random() * r.items.length)])
                    })
                }
            }
            MenuItem {
                text: qsTr("Find community")
                onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"), { type: "Communities" })
            }
            MenuItem {
                text: qsTr("Open by name…")
                onClicked: {
                    var d = pageStack.push(Qt.resolvedUrl("../components/TextInputPage.qml"),
                                           { title: qsTr("Open community"), label: "name@instance", acceptText: qsTr("Open") })
                    d.accepted.connect(function() { app.openCommunity(d.value.trim().replace(/^!/, "")) })
                }
            }
            MenuItem {
                text: qsTr("Show: %1").arg(U.prettySort(page.listingType))
                onClicked: page.pick(qsTr("Show"), api.communityListingTypes, page.listingType,
                                     function(v) { page.listingType = v; page.reload() })
            }
            MenuItem {
                text: qsTr("Sort: %1").arg(U.prettySort(page.sort))
                onClicked: page.pick(qsTr("Sort"), api.communitySorts, page.sort,
                                     function(v) { page.sort = v; page.reload() })
            }
        }

        delegate: ListItem {
            id: row
            readonly property var c: JSON.parse(model.c)
            contentHeight: Theme.itemSizeMedium
            Avatar {
                id: icon
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                source: c.icon
                fallback: c.name
            }
            Column {
                anchors { left: icon.right; leftMargin: Theme.paddingMedium; right: parent.right
                          rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                EmojiLabel {
                    width: parent.width
                    plain: c.title + (c.nsfw ? " · NSFW" : "")
                    truncationMode: TruncationMode.Fade
                    color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    text: c.qualifiedName + " · " + qsTr("%1 subs").arg(U.count(c.subscribers))
                          + (c.subscribed === "Subscribed" ? " · ✓" : c.subscribed === "Pending" ? " · …" : "")
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                }
            }
            onClicked: app.openCommunity(c)
            menu: Component { ContextMenu {
                MenuItem {
                    visible: api.loggedIn
                    text: c.subscribed === "NotSubscribed" ? qsTr("Subscribe") : qsTr("Unsubscribe")
                    onClicked: api.followCommunity(c.id, c.subscribed === "NotSubscribed", function(err, fresh) {
                        if (err) { app.fail(err); return }
                        model.setProperty(index, "c", JSON.stringify(fresh))
                    })
                }
                MenuItem {
                    text: qsTr("Info")
                    onClicked: pageStack.push(Qt.resolvedUrl("CommunityInfoPage.qml"), { community: c })
                }
            } }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder { enabled: list.count === 0 && !page.loading; text: qsTr("No communities") }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
