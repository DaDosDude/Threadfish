import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components/Utils.js" as U

// Generic picker: push with { title, options, current } and connect to selected(value).
// An empty-string option is shown as "Default".
Page {
    id: page
    property string title
    property var options: []
    property var labels: []            // optional display text per option
    property var sections: ({})        // optional: index of an option -> title above it
    property string current
    signal selected(string value)

    // Close first: handlers may open a page, and Silica refuses that ("cannot push
    // while transition is in progress") until an animated pop has finished.
    function choose(v) {
        pageStack.pop(pageStack.previousPage(page), PageStackAction.Immediate)
        page.selected(v)
    }

    SilicaListView {
        anchors.fill: parent
        header: PageHeader { title: page.title }
        model: page.options
        delegate: Column {
            width: page.width
            SectionHeader { visible: !!page.sections[index]; height: visible ? implicitHeight : 0; text: page.sections[index] || "" }
            BackgroundItem {
                id: option
            Label {
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                text: page.labels && page.labels[index] ? page.labels[index]
                      : modelData === "" ? qsTr("Default") : U.prettySort(modelData)
                color: modelData === page.current || option.highlighted ? Theme.highlightColor : Theme.primaryColor
            }
            onClicked: page.choose(modelData)
            }
        }
        VerticalScrollDecorator {}
    }
}
