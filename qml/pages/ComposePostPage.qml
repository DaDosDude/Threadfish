import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    property var community: null
    property var editing: null
    property bool sending: false
    property bool uploading: false
    signal done(var post)
    property alias titleText: title.text
    property alias urlText: url.text
    property alias bodyText: body.text
    property bool initialNsfw: false
    property string initialAltText: ""
    property var crosspostOf: null      // the post being crossposted, if any
    property string initialText: ""
    Component.onCompleted: initialText = title.text + "\n" + url.text + "\n" + body.text

    readonly property bool canSend: !!community && title.text.trim().length > 0 && !sending && !uploading && !body.uploading

    function submit() {
        Qt.inputMethod.commit()
        sending = true
        var data = { communityId: community.id, title: title.text.trim(), body: body.text,
                     url: url.text.trim(), nsfw: nsfw.checked, altText: alt.text.trim() }
        var cb = function(err, post) {
            sending = false
            if (err) { app.fail(err); return }
            page.done(post)
            if (editing) app.closePage(page)
            else if (pageStack.currentPage === page) pageStack.replace(Qt.resolvedUrl("PostPage.qml"), { post: post, postId: post.id })
            else app.notify(qsTr("Posted"))
        }
        if (editing) api.editPost(editing.id, data, cb)
        else api.createPost(data, cb)
    }

    // the picture the post is about (its link); pictures in the text: MarkdownEditor
    function upload(path) {
        uploading = true
        api.uploadImage(path, function(err, u) {
            uploading = false
            if (err) app.fail(err); else url.text = u
        })
    }

    Component {
        id: imagePicker
        ImagePickerPage {
            onSelectedContentPropertiesChanged: if (selectedContentProperties) page.upload(selectedContentProperties.filePath)
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            busy: page.sending || page.uploading
            MenuItem {
                text: page.uploading ? qsTr("Uploading…") : qsTr("Upload picture for the post")
                enabled: !page.uploading
                onClicked: pageStack.push(imagePicker)
            }
            MenuItem {
                text: qsTr("Insert picture in the text")
                enabled: !body.uploading
                onClicked: body.pickImage()
            }
            MenuItem {
                text: page.editing ? qsTr("Save") : qsTr("Post")
                enabled: page.canSend
                onClicked: page.submit()
            }
        }

        Column {
            id: col
            width: parent.width

            PageHeader {
                title: page.editing ? qsTr("Edit post") : qsTr("New post")
                description: page.community ? page.community.qualifiedName : ""
            }

            ValueButton {
                visible: !page.editing
                label: qsTr("Community")
                value: page.community ? page.community.qualifiedName : qsTr("Choose…")
                onClicked: {
                    var p = pageStack.push(Qt.resolvedUrl("CommunityPickerPage.qml"))
                    p.picked.connect(function(c) { page.community = c })
                }
            }

            TextField {
                id: title
                width: parent.width
                label: qsTr("Title")
                placeholderText: label
                text: page.editing ? page.editing.title : ""
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: url.focus = true
            }
            TextField {
                id: url
                width: parent.width
                label: page.uploading ? qsTr("Uploading…") : qsTr("Link or image URL (optional)")
                placeholderText: qsTr("Link or image URL (optional)")
                text: page.editing ? page.editing.url : ""
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: body.focus = true
            }
            TextField {
                id: alt
                visible: U.isImage(url.text)
                width: parent.width
                label: qsTr("Image description (alt text)")
                placeholderText: label
                text: page.editing ? (page.editing.altText || "") : page.initialAltText
            }
            // the picture a post is about: easier to find here than in the pull-down
            ValueButton {
                visible: !url.text
                label: qsTr("Picture for the post")
                value: page.uploading ? qsTr("Uploading…") : qsTr("Choose…")
                enabled: !page.uploading
                onClicked: pageStack.push(imagePicker)
            }
            MarkdownEditor {
                id: body
                label: qsTr("Text (optional)")
                placeholderText: label
                text: page.editing ? page.editing.body : ""
            }
            TextSwitch {
                id: nsfw
                text: qsTr("NSFW")
                checked: page.editing ? page.editing.nsfw : page.initialNsfw
            }
            Label {
                visible: !!page.community && page.community.postingRestricted
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Only moderators can post in this community.")
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.sending ? qsTr("Posting…") : (page.editing ? qsTr("Save") : qsTr("Post"))
                enabled: page.canSend
                onClicked: page.submit()
            }
        }
        VerticalScrollDecorator {}
    }

    DiscardGuard { page: page; dirty: (title.text + url.text + body.text).trim().length > 0 && (title.text + "\n" + url.text + "\n" + body.text) !== page.initialText }
}
