import QtQuick 2.0
import Sailfish.Silica 1.0

// Label for text people wrote: set "plain" instead of "text" and emoji show in
// colour (as small pictures). Text without emoji stays plain text.
Label {
    property string plain
    readonly property string _styled: app.settings.colorEmoji ? markdown.emojify(plain, Math.round(font.pixelSize * 1.15)) : ""
    text: _styled || plain
    textFormat: _styled ? Text.StyledText : Text.PlainText
}
