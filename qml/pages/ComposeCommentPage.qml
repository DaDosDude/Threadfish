import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Utils.js" as U

// New comment / reply / edit. A Page (not Dialog) so a failed send keeps the draft.
Page {
    id: page
    property int postId
    property var parentComment: null
    property var editing: null
    property bool sending: false
    property bool uploading: false
    signal done(var comment)
    property alias text: field.text
    property string initialText: ""
    Component.onCompleted: initialText = field.text

    readonly property bool canSend: field.text.trim().length > 0 && !sending && !uploading

    function send() {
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

    function insertImage(path) {
        uploading = true
        api.uploadImage(path, function(err, url) {
            uploading = false
            if (err) { app.fail(err); return }
            var pos = field.cursorPosition
            var snippet = "![](" + url + ")"
            field.text = field.text.substr(0, pos) + snippet + field.text.substr(pos)
            field.cursorPosition = pos + snippet.length
        })
    }

    Component {
        id: imagePicker
        ImagePickerPage {
            onSelectedContentPropertiesChanged: page.insertImage(selectedContentProperties.filePath)
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            busy: page.sending || page.uploading
            MenuItem {
                text: page.uploading ? qsTr("Uploading…") : qsTr("Insert image")
                enabled: !page.uploading
                onClicked: pageStack.push(imagePicker)
            }
            MenuItem {
                text: preview.shown ? qsTr("Edit") : qsTr("Preview")
                onClicked: preview.shown = !preview.shown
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
            MarkdownToolbar {
                target: field
                visible: !preview.shown
                onImageRequested: pageStack.push(imagePicker)
            }
            TextArea {
                id: field
                visible: !preview.shown
                width: parent.width
                placeholderText: qsTr("Markdown supported")
                label: page.editing ? qsTr("Edit") : qsTr("Comment")
                text: page.editing ? page.editing.body : ""
                focus: true
            }
            MarkdownView {
                id: preview
                property bool shown: false
                visible: shown
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                text: shown ? field.text : ""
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
