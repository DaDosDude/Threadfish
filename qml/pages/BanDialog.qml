import QtQuick 2.0
import Sailfish.Silica 1.0

// Ban or unban a person from one community (moderators) or from the whole
// instance (admins). Options follow what the server supports (api.modCaps).
Dialog {
    id: dialog
    property var person                 // canonical Person
    property var community: null        // canonical Community, for scope "community"
    property string scope: "community"  // community | site
    property bool ban: true
    signal banDone()                    // not "done": Silica's Dialog has that one (page then fails to load)

    readonly property var caps: api.modCaps
    readonly property bool showExpiry: ban && (scope === "community" || caps.siteBanExpiry)
    readonly property bool showRemove: scope === "site" || caps.communityBanRemoveData
    readonly property bool reasonRequired: ban && !!caps.reasonRequired
    readonly property int reasonMax: scope === "site" ? (caps.siteBanReasonMax || 0) : 0
    readonly property var days: [0, 1, 3, 7, 30, 90, 365]

    canAccept: !reasonRequired || reasonField.text.trim().length > 0
    // A typed word can still be uncommitted pre-edit text: commit and retry.
    onAcceptBlocked: { Qt.inputMethod.commit(); if (canAccept) accept() }

    onAccepted: {
        var reason = reasonField.text.trim()
        var d = showExpiry ? days[expiry.currentIndex] : 0
        var cb = function(err) {
            if (err) { app.fail(err); return }
            app.notify(ban ? qsTr("%1 banned").arg(person.name) : qsTr("%1 unbanned").arg(person.name))
            dialog.banDone()
        }
        if (scope === "site")
            api.banFromSite(person.id, ban, removeSwitch.checked, reason, d, cb)
        else
            api.banFromCommunity(community.id, person.id, ban, removeSwitch.checked, reason, d, cb)
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height

        Column {
            id: col
            width: parent.width

            DialogHeader {
                title: dialog.ban ? qsTr("Ban %1").arg(dialog.person ? dialog.person.name : "")
                                  : qsTr("Unban %1").arg(dialog.person ? dialog.person.name : "")
                acceptText: dialog.ban ? qsTr("Ban") : qsTr("Unban")
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                font.pixelSize: Theme.fontSizeSmall
                text: dialog.scope === "site"
                      ? qsTr("From the whole instance (%1)").arg(api.instance)
                      : qsTr("From %1").arg(dialog.community ? dialog.community.qualifiedName || dialog.community.name : "")
            }
            Item { width: 1; height: Theme.paddingLarge }
            TextField {
                id: reasonField
                objectName: "banReason"
                width: parent.width
                label: dialog.reasonRequired ? qsTr("Reason (required, shown in the mod log)") : qsTr("Reason (mod log)")
                placeholderText: qsTr("Reason")
                maximumLength: dialog.reasonMax > 0 ? dialog.reasonMax : 32767
                EnterKey.onClicked: focus = false
            }
            ComboBox {
                id: expiry
                visible: dialog.showExpiry
                width: parent.width
                label: qsTr("Duration")
                menu: ContextMenu {
                    MenuItem { text: qsTr("Permanent") }
                    MenuItem { text: qsTr("1 day") }
                    MenuItem { text: qsTr("3 days") }
                    MenuItem { text: qsTr("1 week") }
                    MenuItem { text: qsTr("30 days") }
                    MenuItem { text: qsTr("90 days") }
                    MenuItem { text: qsTr("1 year") }
                }
            }
            TextSwitch {
                id: removeSwitch
                visible: dialog.showRemove
                text: dialog.ban ? qsTr("Remove their content") : qsTr("Restore their content")
                description: dialog.scope === "site" && api.software === "piefed"
                             ? qsTr("Deletes all their posts and comments") : ""
            }
        }
        VerticalScrollDecorator {}
    }
}
