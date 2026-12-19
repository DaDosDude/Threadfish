import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// New comment / reply / edit. A Page (not Dialog) so a failed send keeps the draft.
Page {
    id: page
    property int postId
    property var parentComment: null
    property var editing: null
    property bool sending: false
    readonly property bool uploading: field.uploading
    signal done(var comment)
    property alias text: field.text
    property string initialText: ""
    Component.onCompleted: { initialText = field.text; field.focusText() }

    readonly property bool canSend: field.text.trim().length > 0 && !sending && !uploading

    function send() {
        Qt.inputMethod.commit()
        sending = true
        var cb = function(err, c) {
            sending = false
            if (err) { app.fail(err); return }
            page.done(c)
            app.closePage(page)
        }
        if (editing) api.editComment(editing.id, field.text, cb)
        else api.createComment(postId, parentComment ? parentComment.id : 0, field.text, cb)
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            busy: page.sending || page.uploading
            MenuItem {
                text: page.uploading ? qsTr("Uploading…") : qsTr("Insert image")
                enabled: !page.uploading
                onClicked: field.pickImage()
            }
            MenuItem {
                text: field.preview ? qsTr("Edit") : qsTr("Preview")
                onClicked: field.preview = !field.preview
            }
            MenuItem {
                text: page.sending ? qsTr("Sending…") : (page.editing ? qsTr("Save") : qsTr("Send"))
                enabled: page.canSend
                onClicked: page.send()
            }
        }

        Column {
            id: col
            width: parent.width

            PageHeader {
                title: page.editing ? qsTr("Edit comment")
                     : page.parentComment ? qsTr("Reply to %1").arg(page.parentComment.creator.name) : qsTr("Comment")
            }
            EmojiLabel {
                visible: !!page.parentComment && !page.editing
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                plain: page.parentComment ? markdown.plain(page.parentComment.body, 400) : ""
                maximumLineCount: 5
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }
            MarkdownEditor {
                id: field
                placeholderText: qsTr("Markdown supported")
                label: page.editing ? qsTr("Edit") : qsTr("Comment")
                text: page.editing ? page.editing.body : ""
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.sending ? qsTr("Sending…") : (page.editing ? qsTr("Save") : qsTr("Send"))
                enabled: page.canSend
                onClicked: page.send()
            }
        }
        VerticalScrollDecorator {}
    }

    DiscardGuard { page: page; dirty: field.text.trim().length > 0 && field.text !== page.initialText && !page.sending }
}
