import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "MdEdit.js" as Md

// Text area for posts and comments: buttons for the formatting (all in view, long
// press names them), pictures uploaded to the spot of the cursor, a preview, and
// lists that go on after Enter. The text logic is in MdEdit.js.
Column {
    id: root
    property alias text: area.text
    property alias label: area.label
    property alias placeholderText: area.placeholderText
    property alias cursorPosition: area.cursorPosition
    property bool uploading: false
    property bool preview: false
    function focusText() { area.forceActiveFocus() }
    width: parent ? parent.width : 0

    // ---- changing the text
    function put(r) {
        if (!r) return
        _last = r.text                      // not an Enter of the user
        area.text = r.text
        area.forceActiveFocus()
        if (r.end > r.start) area.select(r.start, r.end)
        else area.cursorPosition = r.start
    }
    function edit(how) {
        Qt.inputMethod.commit()             // the last word may still be pre-edit text
        var s = area.selectionStart, e = area.selectionEnd, t = area.text
        if (s === e) s = e = area.cursorPosition
        put(how === "bold" ? Md.wrap(t, s, e, "**", qsTr("bold"))
          : how === "italic" ? Md.wrap(t, s, e, "*", qsTr("italic"))
          : how === "strike" ? Md.wrap(t, s, e, "~~", qsTr("strikethrough"))
          : how === "code" ? Md.wrap(t, s, e, "`", qsTr("code"))
          : how === "link" ? Md.link(t, s, e, Clipboard.text)
          : how === "codeblock" ? Md.block(t, s, e, "```", "```", qsTr("code"))
          : how === "spoiler" ? Md.block(t, s, e, "::: spoiler " + qsTr("Spoiler"), ":::", qsTr("hidden text"))
          : how === "table" ? Md.block(t, s, s, "| " + qsTr("Column") + " | " + qsTr("Column") + " |\n| --- | --- |", "", "|  |  |")
          : Md.lines(t, s, e, how))
    }

    // After Enter in a list: the next item. Looked at just after the change, when the
    // cursor is in its new place.
    property string _last: ""
    Component.onCompleted: _last = area.text
    Timer {
        id: entered
        interval: 1
        onTriggered: {
            var t = area.text, was = root._last
            root._last = t
            if (t.split("\n").length === was.split("\n").length + 1 && t.length - was.length < 40)
                root.put(Md.continued(t, area.cursorPosition))
        }
    }

    // ---- pictures
    readonly property string _marker: "![" + qsTr("Uploading…") + "]()"
    function pickImage() { Qt.inputMethod.commit(); pageStack.push(picker) }
    function insertImage(path) {
        if (uploading) return
        uploading = true
        // A marker holds the place, so you can go on typing meanwhile.
        var t = area.text, at = Math.min(area.cursorPosition, t.length), head = t.substring(0, at), tail = t.substring(at)
        var gap = head && !/\n\s*$/.test(head) ? "\n\n" : ""
        put({ text: head + gap + _marker + "\n" + tail, start: at + gap.length + _marker.length + 1, end: 0 })
        api.uploadImage(path, function(err, url) {
            uploading = false
            var now = area.text, i = now.indexOf(_marker), c = area.cursorPosition
            if (err) app.fail(err)
            var by = err ? "" : "![](" + url + ")"
            if (i < 0) { if (by) { _last = now + "\n" + by; area.text = _last } return }     // marker was deleted
            _last = now.substring(0, i) + by + now.substring(i + _marker.length)
            area.text = _last
            area.cursorPosition = c > i ? Math.max(i, c + by.length - _marker.length) : c
        })
    }
    Component {
        id: picker
        ImagePickerPage {
            onSelectedContentPropertiesChanged: if (selectedContentProperties) root.insertImage(selectedContentProperties.filePath)
        }
    }

    // ---- the buttons
    Flow {
        x: Theme.horizontalPageMargin
        width: parent.width - 2 * x
        Repeater {
            model: [
                { act: "picture", emoji: "🖼️", label: qsTr("Picture"), name: qsTr("Upload a picture") },
                { act: "preview", emoji: "👁️", label: qsTr("Preview"), name: qsTr("Preview") },
                { act: "bold", label: "B", name: qsTr("Bold") },
                { act: "italic", label: "I", name: qsTr("Italic") },
                { act: "strike", label: "S̶", name: qsTr("Strikethrough") },
                { act: "link", emoji: "🔗", name: qsTr("Link (uses the address you copied)") },
                { act: "list", label: "•", name: qsTr("List") },
                { act: "numbers", label: "1.", name: qsTr("Numbered list") },
                { act: "quote", label: "❝", name: qsTr("Quote") },
                { act: "heading", label: "H", name: qsTr("Heading (again for a smaller one)") },
                { act: "code", label: "<>", name: qsTr("Code") },
                { act: "codeblock", label: "{ }", name: qsTr("Code block") },
                { act: "spoiler", emoji: "⚠️", name: qsTr("Spoiler") },
                { act: "table", label: "▦", name: qsTr("Table") }
            ]
            delegate: BackgroundItem {
                id: button
                objectName: "md_" + modelData.act
                readonly property bool wide: !!modelData.emoji && !!modelData.label
                // while previewing only the way back; one upload at a time
                visible: !root.preview || modelData.act === "preview"
                enabled: modelData.act !== "picture" || !root.uploading
                width: wide ? content.width + 2 * Theme.paddingMedium : Theme.itemSizeExtraSmall
                height: Theme.itemSizeExtraSmall
                highlighted: down || (modelData.act === "preview" && root.preview)
                onClicked: {
                    if (modelData.act === "picture") root.pickImage()
                    else if (modelData.act === "preview") { Qt.inputMethod.commit(); root.preview = !root.preview }
                    else root.edit(modelData.act)
                }
                onPressAndHold: app.notify(modelData.name)
                Row {
                    id: content
                    anchors.centerIn: parent
                    spacing: Theme.paddingSmall
                    EmojiIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!modelData.emoji
                        size: Theme.iconSizeSmall
                        emoji: modelData.emoji || ""
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!modelData.label
                        text: modelData.act === "picture" && root.uploading ? qsTr("Uploading…")
                              : modelData.act === "preview" && root.preview ? qsTr("Edit") : modelData.label || ""
                        font.bold: modelData.act === "bold"
                        font.italic: modelData.act === "italic"
                        font.pixelSize: button.wide ? Theme.fontSizeSmall : Theme.fontSizeMedium
                        color: button.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }
                }
            }
        }
    }

    TextArea {
        id: area
        visible: !root.preview
        width: parent.width
        onTextChanged: entered.restart()
    }
    MarkdownView {
        visible: root.preview
        x: Theme.horizontalPageMargin
        width: parent.width - 2 * x
        text: root.preview ? area.text || qsTr("Nothing to preview yet") : ""
    }
}
