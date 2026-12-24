import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Entry point for moderators and admins: report queue, registration
// applications, the instance's banned list, mod log, and the communities you moderate.
Page {
    id: page
    readonly property var mods: (api.site && api.site.moderates) || []

    Component.onCompleted: api.refreshUnread()

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem { text: qsTr("Refresh"); onClicked: { api.refreshSite(); api.refreshUnread() } }
        }

        Column {
            id: col
            width: parent.width

            PageHeader { title: qsTr("Moderation"); description: (api.isAdmin ? qsTr("Admin") : qsTr("Moderator")) + " · " + api.username + "@" + api.instance }

            DrawerRow {
                icon: "image://theme/icon-m-warning"
                text: qsTr("Reports")
                count: api.unreadDetail.reports || 0
                onClicked: pageStack.push(Qt.resolvedUrl("ReportsPage.qml"))
            }
            DrawerRow {
                visible: api.isAdmin
                icon: "image://theme/icon-m-person"
                text: qsTr("Registration applications")
                count: api.unreadDetail.registrations || 0
                onClicked: pageStack.push(Qt.resolvedUrl("RegistrationsPage.qml"))
            }
            DrawerRow {
                visible: api.isAdmin && api.pfAvailable("banned_users")
                icon: "image://theme/icon-m-dismiss"
                text: qsTr("Banned from the instance")
                onClicked: pageStack.push(Qt.resolvedUrl("BannedPage.qml"))
            }
            DrawerRow {
                icon: "image://theme/icon-m-document"
                text: qsTr("Mod log")
                onClicked: pageStack.push(Qt.resolvedUrl("ModlogPage.qml"))
            }

            SectionHeader {
                visible: page.mods.length > 0
                text: qsTr("Communities you moderate")
            }
            Label {
                visible: page.mods.length > 0
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("Tap for that community's reports, long-press for more")
            }
            Repeater {
                model: page.mods
                delegate: ListItem {
                    id: modRow
                    property var info: null
                    contentHeight: Theme.itemSizeSmall
                    Component.onCompleted: api.getCommunity("" + modelData, function(err, c) { if (!err && c) modRow.info = c })
                    Label {
                        x: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 2 * x
                        truncationMode: TruncationMode.Fade
                        text: modRow.info ? modRow.info.qualifiedName : qsTr("Community %1").arg(modelData)
                        color: modRow.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                    onClicked: pageStack.push(Qt.resolvedUrl("ReportsPage.qml"),
                                              { communityId: modelData, communityName: modRow.info ? modRow.info.qualifiedName : "" })
                    menu: Component { ContextMenu {
                        MenuItem {
                            text: qsTr("Open community")
                            onClicked: app.openCommunity(modRow.info || modelData)
                        }
                        MenuItem {
                            text: qsTr("Mod log")
                            onClicked: pageStack.push(Qt.resolvedUrl("ModlogPage.qml"),
                                                      { communityId: modelData, communityName: modRow.info ? modRow.info.qualifiedName : "" })
                        }
                    } }
                }
            }
        }
        VerticalScrollDecorator {}
    }
}
