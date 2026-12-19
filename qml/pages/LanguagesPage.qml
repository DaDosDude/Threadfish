import QtQuick 2.0
import Sailfish.Silica 1.0

// Pick the languages you read. None selected = everything.
Page {
    id: page
    property var selected: []
    property string filter: ""
    signal done(var ids)
    readonly property var all: (api.site && api.site.allLanguages) || []
    readonly property var shown: {
        var q = filter.toLowerCase(), out = []
        for (var i = 0; i < all.length; i++)
            if (!q || all[i].name.toLowerCase().indexOf(q) >= 0 || all[i].code.toLowerCase().indexOf(q) === 0) out.push(all[i])
        // selected first
        out.sort(function(a, b) {
            var sa = page.selected.indexOf(a.id) >= 0, sb = page.selected.indexOf(b.id) >= 0
            return sa === sb ? (a.name < b.name ? -1 : 1) : (sa ? -1 : 1)
        })
        return out
    }
    function toggle(id) {
        var s = selected.slice(), i = s.indexOf(id)
        if (i >= 0) s.splice(i, 1); else s.push(id)
        selected = s
        done(selected)
    }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: page.shown
        header: Column {
            width: list.width
            PageHeader {
                title: qsTr("Languages")
                description: page.selected.length ? qsTr("%n selected", "", page.selected.length) : qsTr("All languages")
            }
            SearchField {
                width: parent.width
                placeholderText: qsTr("Find a language")
                onTextChanged: page.filter = text
            }
        }
        PullDownMenu {
            MenuItem {
                text: qsTr("Clear (show all languages)")
                onClicked: { page.selected = []; page.done([]) }
            }
        }
        delegate: TextSwitch {
            text: modelData.name
            description: modelData.code
            checked: page.selected.indexOf(modelData.id) >= 0
            onClicked: page.toggle(modelData.id)
        }
        VerticalScrollDecorator {}
    }
}
