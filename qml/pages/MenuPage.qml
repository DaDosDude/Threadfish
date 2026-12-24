import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Attached to the right of the main feed (swipe left from the feed): account,
// destinations, feeds, favourites, recent and all subscriptions.
// Long-press a community to (un)favourite it.
Page {
    id: page
    allowedOrientations: Orientation.All

    property var feedPage: null         // the main feed this page is attached to
    property string filterText: ""
    property bool accountsOpen: false

    function destinations() {
        var out = [], li = api.loggedIn
        var add = function(name, label, icon, count) { out.push({ name: name, label: label, icon: icon, count: count || 0 }) }
        if (li) add("inbox", qsTr("Inbox"), "image://theme/icon-m-mail", api.unread)
        if (li) add("profile", qsTr("Profile"), "image://theme/icon-m-person")
        if (li) add("saved", qsTr("Saved"), "image://theme/icon-m-favorite")
        add("explore", qsTr("Explore communities"), "image://theme/icon-m-region")
        if (api.software === "piefed") add("topics", qsTr("Topics"), "image://theme/icon-m-levels")
        if (api.software === "piefed") add("feeds", qsTr("Feeds"), "image://theme/icon-m-note")
        if (li && api.isModerator)
            add("moderation", qsTr("Moderation"), "image://theme/icon-m-remote-security",
                (api.unreadDetail.reports || 0) + (api.unreadDetail.registrations || 0))
        add("settings", qsTr("Settings"), "image://theme/icon-m-developer-mode")
        return out
    }

    function filterCommunitiesTest(list, q) { return U.filterCommunities(list, q) }   // tests
    function go(dest) { if (feedPage) feedPage.goTo(dest) }
    function feed(listingType) {
        if (feedPage) { feedPage.listingType = listingType; feedPage.reload() }
        pageStack.navigateBack()
    }
    // A login saved by 0.8.8 or older that Sailfish Secrets hasn't unlocked since the
    // phone restarted: the account is still there. Unlocked once, the app keeps it itself.
    readonly property bool locked: api.currentAccount >= 0 && !api.loggedIn && api.tokenStorage === "locked"
    // unread per account, and how many the other accounts have together
    readonly property var unreadEach: api.unreadAll.each || []
    readonly property int unreadElsewhere: Math.max(0, (api.unreadAll.total || 0) - (unreadEach[api.currentAccount] || 0))
    readonly property string myAvatar: api.currentAccount >= 0 && api.accounts[api.currentAccount] ? api.accounts[api.currentAccount].avatar : ""
    onAccountsOpenChanged: if (accountsOpen) api.refreshAvatars()
    function switchTo(i) {
        accountsOpen = false
        api.switchAccount(i)
        app.resetToFeed()
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: 0

        PullDownMenu {
            MenuItem {
                text: qsTr("Accounts")
                onClicked: page.go("accounts")
            }
            MenuItem {
                text: qsTr("Search")
                onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"))
            }
        }

        header: Column {
            width: list.width

            PageHeader { title: qsTr("Threadfish") }

            // account: tap to show the other accounts, one more tap switches
            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeLarge
                onClicked: if (page.locked) api.unlockTokens(true)
                           else if (api.accounts.length > 1) page.accountsOpen = !page.accountsOpen
                           else page.go("accounts")
                Avatar {
                    id: me
                    always: true
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    source: page.myAvatar || api.site.avatar || ""      // the kept one: there at once, also offline
                    fallback: api.username || "?"
                }
                Column {
                    anchors { left: me.right; leftMargin: Theme.paddingMedium; right: elsewhere.left
                              rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                    EmojiLabel {
                        width: parent.width
                        plain: api.loggedIn ? (api.site.displayName || api.username) : page.locked ? api.username : qsTr("Anonymous")
                        truncationMode: TruncationMode.Fade
                        color: Theme.highlightColor
                    }
                    Label {
                        width: parent.width
                        text: page.locked ? qsTr("Login is locked · tap to unlock")
                            : (api.loggedIn ? api.username + "@" : "") + api.instance + " · " + api.software
                              + (api.accounts.length > 1 ? (page.accountsOpen ? " ▴" : " ▾") : "")
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                    }
                }
                // something unread on another account, while the list is closed
                CountBadge {
                    id: elsewhere
                    objectName: "unreadElsewhere"
                    anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    count: page.accountsOpen ? 0 : page.unreadElsewhere
                }
            }

            Column {
                width: parent.width
                visible: page.accountsOpen
                Repeater {
                    model: page.accountsOpen ? api.accounts : []
                    delegate: BackgroundItem {
                        visible: index !== api.currentAccount
                        width: parent.width
                        height: index !== api.currentAccount ? Theme.itemSizeSmall : 0
                        onClicked: page.switchTo(index)
                        Avatar {
                            id: otherAvatar
                            always: true
                            x: Theme.horizontalPageMargin + (me.width - width) / 2
                            anchors.verticalCenter: parent.verticalCenter
                            size: Theme.iconSizeSmallPlus
                            source: modelData.avatar
                            fallback: modelData.username || "?"
                        }
                        Label {
                            anchors { left: otherAvatar.right; leftMargin: Theme.paddingMedium; right: otherUnread.left; rightMargin: Theme.paddingMedium }
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.username ? modelData.username + "@" + modelData.instance
                                                     : qsTr("Anonymous") + " · " + modelData.instance
                            truncationMode: TruncationMode.Fade
                            font.pixelSize: Theme.fontSizeSmall
                        }
                        CountBadge {
                            id: otherUnread
                            anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                            count: page.unreadEach[index] || 0
                        }
                    }
                }
                DrawerRow {
                    text: qsTr("Manage accounts")
                    icon: "image://theme/icon-m-developer-mode"
                    onClicked: { page.accountsOpen = false; page.go("accounts") }
                }
            }

            Repeater {
                model: page.destinations()
                delegate: DrawerRow {
                    objectName: "menu_" + modelData.name
                    text: modelData.label
                    icon: modelData.icon
                    count: modelData.count
                    onClicked: page.go(modelData.name)
                }
            }

            SectionHeader { text: qsTr("Feeds") }
            Repeater {
                model: api.listingTypes
                delegate: DrawerRow {
                    text: U.prettySort(modelData)
                    icon: ({ Subscribed: "image://theme/icon-m-favorite-selected", Local: "image://theme/icon-m-home",
                             All: "image://theme/icon-m-region", Popular: "image://theme/icon-m-up",
                             Suggested: "image://theme/icon-m-like" })[modelData] || "image://theme/icon-m-levels"
                    selected: !!page.feedPage && page.feedPage.listingType === modelData
                    visible: api.loggedIn || ["Subscribed", "ModeratorView", "Moderating"].indexOf(modelData) < 0
                    onClicked: page.feed(modelData)
                }
            }

            SectionHeader { text: qsTr("Favourites"); visible: favRepeater.count > 0 }
            Repeater {
                id: favRepeater
                model: (app.localRev, app.favorites())
                delegate: CommunityRow {
                    community: modelData
                    favorite: true
                    onClicked: app.openCommunity(modelData)
                    onPressAndHold: app.toggleFavorite(modelData)
                }
            }

            SectionHeader { text: qsTr("Recent"); visible: recentRepeater.count > 0 }
            Repeater {
                id: recentRepeater
                model: (app.localRev, app.recent().slice(0, 5))
                delegate: CommunityRow {
                    community: modelData
                    favorite: (app.localRev, app.isFavorite(modelData))
                    onClicked: app.openCommunity(modelData)
                    onPressAndHold: app.toggleFavorite(modelData)
                }
            }

            BackgroundItem {
                visible: api.loggedIn
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: app.settings.drawerSubsOpen = !app.settings.drawerSubsOpen
                Label {
                    anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                    text: qsTr("Subscriptions (%1)").arg((api.site.follows || []).length)
                          + (app.settings.drawerSubsOpen ? "  ▴" : "  ▾")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                }
            }
            SearchField {
                visible: api.loggedIn && app.settings.drawerSubsOpen && (api.site.follows || []).length > 8
                width: parent.width
                placeholderText: qsTr("Filter subscriptions")
                EnterKey.onClicked: focus = false
                onTextChanged: page.filterText = text
            }
            Repeater {
                model: app.settings.drawerSubsOpen ? U.filterCommunities(api.site.follows || [], page.filterText) : []
                delegate: CommunityRow {
                    community: modelData
                    favorite: (app.localRev, app.isFavorite(modelData))
                    onClicked: app.openCommunity(modelData)
                    onPressAndHold: app.toggleFavorite(modelData)
                }
            }
            Item { width: 1; height: Theme.paddingLarge }
        }

        VerticalScrollDecorator {}
    }
}
