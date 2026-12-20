import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    Component.onCompleted: api.refreshAvatars()

    SilicaListView {
        id: list
        anchors.fill: parent
        model: api.accounts

        header: Column {
            width: list.width
            PageHeader { title: qsTr("Accounts"); description: "Threadfish " + appVersion }
            BackgroundItem {
                visible: api.ready && !api.loggedIn
                height: Theme.itemSizeMedium
                Column {
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    Label { text: qsTr("Browsing anonymously"); color: Theme.highlightColor }
                    Label {
                        text: api.instance + " · " + api.apiLabel
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryHighlightColor
                    }
                }
                onClicked: app.resetToFeed()
            }
        }

        PullDownMenu {
            MenuItem {
                text: qsTr("Settings")
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                text: qsTr("Browse an instance anonymously")
                onClicked: pageStack.push(Qt.resolvedUrl("LoginPage.qml"), { anonymous: true })
            }
            MenuItem {
                text: qsTr("Add account")
                onClicked: pageStack.push(Qt.resolvedUrl("LoginPage.qml"))
            }
        }

        delegate: ListItem {
            id: row
            contentHeight: Theme.itemSizeMedium
            readonly property bool current: index === api.currentAccount
            Avatar {
                id: pic
                always: true
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                source: modelData.avatar
                fallback: modelData.username || "?"
            }
            Column {
                anchors { left: pic.right; leftMargin: Theme.paddingMedium; right: unread.left
                          rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                Label {
                    width: parent.width
                    text: modelData.username + "@" + modelData.instance
                    truncationMode: TruncationMode.Fade
                    color: row.current || row.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.bold: row.current
                }
                Label {
                    width: parent.width
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: modelData.software + " " + modelData.version
                          + (modelData.api ? " · " + qsTr("forced API %1").arg(modelData.api) : "")
                          + (row.current ? " · " + qsTr("active") : "")
                }
            }
            CountBadge {
                id: unread
                anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                count: (api.unreadAll.each || [])[index] || 0
            }
            onClicked: {
                api.switchAccount(index)
                app.resetToFeed()
            }
            menu: Component { ContextMenu {
                MenuItem {
                    visible: index > 0
                    text: qsTr("Move to top")
                    onClicked: api.moveAccount(index, 0)
                }
                MenuItem {
                    text: qsTr("Log in again")
                    onClicked: pageStack.push(Qt.resolvedUrl("LoginPage.qml"),
                                              { presetInstance: modelData.instance, presetUser: modelData.username, presetApi: modelData.api || "" })
                }
                MenuItem {
                    text: qsTr("Remove")
                    onClicked: {
                        var i = index
                        row.remorseDelete(function() { api.removeAccount(i) })
                    }
                }
            } }
        }

        ViewPlaceholder {
            enabled: list.count === 0 && !api.ready
            text: qsTr("No accounts")
            hintText: qsTr("Pull down to log in to a Lemmy or PieFed instance, or browse one anonymously")
        }
        VerticalScrollDecorator {}
    }
}
