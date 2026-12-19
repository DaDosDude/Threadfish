import QtQuick 2.0
import Sailfish.Silica 1.0

// Generic single-field dialog (report reason, removal reason, …).
Dialog {
    id: dialog
    property string title
    property string label
    property string text
    property string acceptText: qsTr("OK")
    property bool required: true
    property alias value: field.text
    canAccept: !required || field.text.trim().length > 0
    // A typed word can still be uncommitted pre-edit text: commit and retry.
    onAcceptBlocked: { Qt.inputMethod.commit(); if (canAccept) accept() }

    Column {
        width: parent.width
        DialogHeader { title: dialog.title; acceptText: dialog.acceptText }
        TextArea {
            id: field
            width: parent.width
            label: dialog.label
            placeholderText: dialog.label
            text: dialog.text
            focus: true
        }
    }
}
