import QtQuick 2.0
import Sailfish.Silica 1.0

// Formatting row for a TextArea: wraps the selection (or inserts a
// template at the cursor). imageRequested() lets the page upload.
Flickable {
    id: bar
    property Item target
    signal imageRequested()
    width: parent ? parent.width : 0
    height: Theme.itemSizeExtraSmall
    contentWidth: row.width
    clip: true
    flickableDirection: Flickable.HorizontalFlick

    function wrap(before, after, placeholder) {
        var t = target.text
        var s = target.selectionStart !== undefined ? target.selectionStart : target.cursorPosition
        var e = target.selectionEnd !== undefined ? target.selectionEnd : target.cursorPosition
        var sel = t.substring(s, e) || placeholder || ""
        target.text = t.substring(0, s) + before + sel + after + t.substring(e)
        target.cursorPosition = s + before.length + sel.length
        target.forceActiveFocus()
    }
    function linePrefix(prefix) {
        var t = target.text, c = target.cursorPosition
        var start = t.lastIndexOf("\n", c - 1) + 1
        target.text = t.substring(0, start) + prefix + t.substring(start)
        target.cursorPosition = c + prefix.length
        target.forceActiveFocus()
    }

    Row {
        id: row
        x: Theme.horizontalPageMargin
        spacing: Theme.paddingSmall
        Repeater {
            model: [
                { label: "B", act: function() { bar.wrap("**", "**", "bold") } },
                { label: "I", act: function() { bar.wrap("*", "*", "italic") } },
                { label: "S̶", act: function() { bar.wrap("~~", "~~", "strike") } },
                { label: "<>", act: function() { bar.wrap("`", "`", "code") } },
                { emoji: "🔗", act: function() { bar.wrap("[", "](https://)", "link") } },
                { label: "❝", act: function() { bar.linePrefix("> ") } },
                { label: "•", act: function() { bar.linePrefix("- ") } },
                { label: "H", act: function() { bar.linePrefix("# ") } },
                { emoji: "⚠️", act: function() { bar.wrap("\n::: spoiler spoiler\n", "\n:::\n", "hidden text") } },
                { label: "{ }", act: function() { bar.wrap("\n```\n", "\n```\n", "code") } },
                { emoji: "🖼️", act: function() { bar.imageRequested() } }
            ]
            delegate: BackgroundItem {
                id: tbButton
                width: Theme.itemSizeExtraSmall
                height: bar.height
                onClicked: modelData.act()
                EmojiIcon {
                    anchors.centerIn: parent
                    visible: !!modelData.emoji
                    size: Theme.iconSizeSmall
                    emoji: modelData.emoji || ""
                }
                Label {
                    anchors.centerIn: parent
                    text: modelData.label || ""
                    font.bold: index === 0
                    font.italic: index === 1
                    color: tbButton.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }
        }
    }
}
