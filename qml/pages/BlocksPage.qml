import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"

// Blocked users, communities and instances; tap to unblock.
Page {
    id: page
    readonly property var blocks: (api.site && api.site.blocks) || ({})
    property string kind: "persons"     // persons | communities | instances
    property var busy: ({})

    function unblock(item) {
        var cb = function(err) {
            if (err) { app.fail(err); return }
            app.notify(qsTr("Unblocked"))
            api.refreshSite()
        }
        if (kind === "persons") api.blockPerson(item.id, false, cb)
        else if (kind === "communities") api.blockCommunity(item.id, false, cb)
        else api.blockInstance(item.id, false, cb)
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.blocks[page.kind] || []

        header: Column {
            width: list.width
            PageHeader { title: qsTr("Blocked") }
            Row {
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium
                Repeater {
                    model: [["persons", qsTr("Users")], ["communities", qsTr("Communities")], ["instances", qsTr("Instances")]]
                    delegate: BackgroundItem {
                        width: bl.width + 2 * Theme.paddingMedium
                        height: Theme.itemSizeExtraSmall
                        highlighted: down || page.kind === modelData[0]
                        onClicked: page.kind = modelData[0]
                        Label {
                            id: bl
                            anchors.centerIn: parent
                            text: modelData[1] + " (" + (page.blocks[modelData[0]] || []).length + ")"
                            color: page.kind === modelData[0] ? Theme.highlightColor : Theme.primaryColor
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }
            }
        }

        delegate: ListItem {
            id: row
            contentHeight: Theme.itemSizeSmall
            Avatar {
                id: av
                readonly property bool shown: page.kind !== "instances"
                visible: shown
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.iconSizeSmallPlus
                source: modelData.avatar || modelData.icon || ""
                fallback: modelData.name || modelData.domain || "?"
            }
            Label {
                anchors { left: av.shown ? av.right : parent.left; leftMargin: av.shown ? Theme.paddingMedium : Theme.horizontalPageMargin
                          right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                truncationMode: TruncationMode.Fade
                text: modelData.qualifiedName || modelData.name || modelData.domain || ""
                color: row.highlighted ? Theme.highlightColor : Theme.primaryColor
            }
            onClicked: openMenu()
            menu: Component { ContextMenu {
                MenuItem { text: qsTr("Unblock"); onClicked: page.unblock(modelData) }
                MenuItem {
                    visible: page.kind === "persons"
                    text: qsTr("View profile")
                    onClicked: app.openPerson(modelData)
                }
                MenuItem {
                    visible: page.kind === "communities"
                    text: qsTr("Open community")
                    onClicked: app.openCommunity(modelData)
                }
            } }
        }
        ViewPlaceholder {
            enabled: list.count === 0
            text: qsTr("Nothing blocked")
            hintText: page.kind === "instances" ? qsTr("Block an instance from a user's or community's pulley menu") : ""
        }
        VerticalScrollDecorator {}
    }
}
