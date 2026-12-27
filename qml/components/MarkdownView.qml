import QtQuick 2.0
import Sailfish.Silica 1.0

// Renders markdown with tap-to-reveal spoilers and inline images (loaded
// asynchronously, tap to view). Links go through app.openLink.
Column {
    id: root
    property string text
    property real fontSize: app.fs(Theme.fontSizeSmall)
    property color color: Theme.primaryColor
    // NSFW: images wait behind a tap
    property bool hideImages: false
    spacing: Theme.paddingSmall

    Repeater {
        model: root.text ? markdown.blocks(root.text, Theme.highlightColor, app.settings.colorEmoji ? Math.round(root.fontSize * 1.15) : 0) : []
        delegate: Loader {
            width: root.width
            sourceComponent: modelData.type === "spoiler" ? spoilerBlock
                           : modelData.type === "quote" ? quoteBlock
                           : modelData.type === "code" ? codeBlock
                           : modelData.type === "rule" ? ruleBlock
                           : modelData.type === "image" ? imageBlock : htmlBlock
            property var block: modelData
        }
    }

    Component {
        id: imageBlock
        Item {
            id: ib
            width: root.width
            property bool revealed: !root.hideImages
            readonly property real maxH: Math.round(width * 1.25)      // tall images: tap for the whole
            readonly property bool ready: pic.status === Image.Ready
            // placeholder height until the size is known, so rows don't jump twice
            height: !revealed ? Theme.itemSizeSmall
                  : ready ? Math.min(maxH, width * pic.implicitHeight / Math.max(1, pic.implicitWidth))
                  : pic.status === Image.Error ? Theme.itemSizeSmall : width * 0.5
            Rectangle {
                anchors.fill: parent
                visible: !ib.ready
                radius: Theme.paddingSmall
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.12)
            }
            Image {
                id: pic
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: ib.ready ? Math.min(parent.width, height * implicitWidth / Math.max(1, implicitHeight)) : parent.width
                source: ib.revealed ? app.imgUrl(block.src, "full") : ""
                sourceSize.width: Math.round(root.width * 1.5)
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
            }
            // Settings → Play GIFs in comments: the moving picture over the still one (same
            // place and size), playing while the app is in front. Off: the first frame, a tap plays it.
            AnimatedImage {
                id: gif
                objectName: "textGif"
                anchors.fill: pic
                readonly property bool wanted: app.settings.gifsInText && ib.revealed && /\.gif(\?|$)/i.test(block.src)
                visible: status === Image.Ready
                source: wanted ? app.imgUrl(block.src, "full") : ""
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
                playing: visible && Qt.application.active
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: ib.revealed && pic.status === Image.Loading
                size: BusyIndicatorSize.Small
            }
            EmojiIcon {
                id: picIcon
                x: Theme.paddingMedium
                anchors.verticalCenter: parent.verticalCenter
                visible: !ib.revealed || pic.status === Image.Error
                size: Theme.iconSizeSmall
                emoji: "🖼️"
            }
            Label {
                anchors { left: picIcon.right; leftMargin: Theme.paddingSmall; right: parent.right; verticalCenter: parent.verticalCenter }
                visible: picIcon.visible
                text: (block.alt || (ib.revealed ? qsTr("Image could not be loaded") : qsTr("Image — tap to show")))
                truncationMode: TruncationMode.Fade
                font.pixelSize: root.fontSize
                color: Theme.highlightColor
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    if (!ib.revealed) ib.revealed = true
                    else if (block.link) app.openLink(block.link)
                    else app.openImage(block.src, block.alt)
                }
            }
        }
    }

    Component {
        id: htmlBlock
        Label {
            width: root.width
            text: block.html
            // StyledText for simple markup: much cheaper to lay out than RichText
            textFormat: block.styled ? Text.StyledText : Text.RichText
            wrapMode: Text.Wrap
            font.pixelSize: root.fontSize
            color: root.color
            onLinkActivated: app.openLink(link)
        }
    }

    // A quote: a box with a faint background, an accent bar and a quote mark.
    Component {
        id: quoteBlock
        Rectangle {
            width: root.width
            height: quoteText.height + 2 * Theme.paddingSmall
            radius: Theme.paddingSmall
            color: Theme.rgba(Theme.highlightBackgroundColor, 0.08)
            border.width: 1
            border.color: Theme.rgba(Theme.secondaryColor, 0.35)
            Rectangle {
                x: 1; y: 1
                width: 3
                height: parent.height - 2
                color: Theme.highlightColor
                opacity: 0.7
            }
            Label {
                id: quoteMark
                x: Theme.paddingMedium
                y: Theme.paddingSmall
                text: "❝"
                font.pixelSize: root.fontSize * 1.2
                color: Theme.highlightColor
                opacity: 0.7
            }
            Label {
                id: quoteText
                anchors { left: quoteMark.right; leftMargin: Theme.paddingSmall; right: parent.right; rightMargin: Theme.paddingMedium }
                y: Theme.paddingSmall
                text: block.html
                textFormat: block.styled ? Text.StyledText : Text.RichText
                wrapMode: Text.Wrap
                font.pixelSize: root.fontSize
                color: root.color
                opacity: 0.9
                onLinkActivated: app.openLink(link)
            }
        }
    }

    // Fenced code: a box like the quote, the language (if given) and a copy button.
    // Lines don't wrap; the code scrolls sideways when it's wider than the box.
    Component {
        id: codeBlock
        Rectangle {
            width: root.width
            height: codeHeader.height + codeFlick.height + Theme.paddingSmall
            radius: Theme.paddingSmall
            color: Theme.rgba(Theme.highlightBackgroundColor, 0.08)
            border.width: 1
            border.color: Theme.rgba(Theme.secondaryColor, 0.35)
            Item {
                id: codeHeader
                width: parent.width
                height: copyButton.height
                Label {
                    x: Theme.paddingMedium
                    anchors.verticalCenter: parent.verticalCenter
                    text: block.lang || qsTr("Code")
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                }
                IconButton {
                    id: copyButton
                    objectName: "codeCopy"
                    anchors.right: parent.right
                    width: Theme.itemSizeExtraSmall
                    height: Theme.itemSizeExtraSmall * 0.8
                    icon.source: "image://theme/icon-m-clipboard"
                    icon.width: Theme.iconSizeSmallPlus || Theme.iconSizeSmall
                    icon.height: icon.width
                    onClicked: { Clipboard.text = block.code; app.notify(qsTr("Code copied")) }
                }
            }
            Flickable {
                id: codeFlick
                x: Theme.paddingMedium
                y: codeHeader.height
                width: parent.width - 2 * x
                height: codeText.height
                contentWidth: codeText.width
                contentHeight: codeText.height
                flickableDirection: Flickable.HorizontalFlick
                interactive: contentWidth > width
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Label {
                    id: codeText
                    text: block.code
                    textFormat: Text.PlainText
                    wrapMode: Text.NoWrap
                    font.family: "monospace"
                    font.pixelSize: root.fontSize * 0.85
                    color: root.color
                }
            }
        }
    }

    // A horizontal rule: a thin line.
    Component {
        id: ruleBlock
        Item {
            width: root.width
            height: Theme.paddingLarge
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 1
                color: Theme.rgba(Theme.secondaryColor, 0.5)
            }
        }
    }

    // A spoiler: a box like the quote; tap the title to show the text.
    Component {
        id: spoilerBlock
        Rectangle {
            id: spoiler
            width: root.width
            height: spoilerCol.height
            radius: Theme.paddingSmall
            color: Theme.rgba(Theme.highlightBackgroundColor, 0.08)
            border.width: 1
            border.color: Theme.rgba(Theme.secondaryColor, 0.35)
            property bool open: false
            Column {
                id: spoilerCol
                width: parent.width
                BackgroundItem {
                    width: parent.width
                    height: Theme.itemSizeExtraSmall * 0.8
                    onClicked: spoiler.open = !spoiler.open
                    Row {
                        x: Theme.paddingMedium
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.paddingSmall
                        Icon {
                            source: "image://theme/icon-s-arrow"
                            rotation: spoiler.open ? 0 : -90
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        EmojiLabel {
                            plain: block.title
                            font.pixelSize: root.fontSize
                            font.italic: true
                            color: Theme.highlightColor
                        }
                    }
                }
                Label {
                    visible: spoiler.open
                    x: Theme.paddingLarge
                    width: parent.width - x - Theme.paddingMedium
                    text: block.html
                    textFormat: block.styled ? Text.StyledText : Text.RichText
                    wrapMode: Text.Wrap
                    font.pixelSize: root.fontSize
                    color: root.color
                    onLinkActivated: app.openLink(link)
                }
                Item { width: 1; height: spoiler.open ? Theme.paddingSmall : 0 }
            }
        }
    }
}
