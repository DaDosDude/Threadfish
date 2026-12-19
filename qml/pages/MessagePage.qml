import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    property var recipient
    property var replyTo: null      // message being answered (shown for context)
    property bool sending: false

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge
        Column {
            id: col
            width: parent.width
            PageHeader { title: qsTr("Message"); description: recipient.qualifiedName }
            EmojiLabel {
                visible: !!page.replyTo
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                plain: page.replyTo ? markdown.plain(page.replyTo.body, 400) : ""
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
            TextArea {
                id: field
                width: parent.width
                label: qsTr("Message (markdown)")
                placeholderText: label
                focus: true
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Private messages are not end-to-end encrypted; instance admins can read them.")
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.sending ? qsTr("Sending…") : qsTr("Send")
                enabled: !page.sending
                onClicked: {
                    Qt.inputMethod.commit()          // the last word may still be pre-edit text
                    if (!field.text.trim()) { field.forceActiveFocus(); return }
                    page.sending = true
                    api.sendMessage(recipient.id, field.text, function(err) {
                        page.sending = false
                        if (err) { app.fail(err); return }
                        app.notify(qsTr("Message sent"))
                        app.closePage(page)
                    })
                }
            }
        }
        VerticalScrollDecorator {}
    }

    DiscardGuard { page: page; dirty: field.text.trim().length > 0 }
}
