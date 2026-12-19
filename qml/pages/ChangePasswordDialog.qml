import QtQuick 2.0
import Sailfish.Silica 1.0

Dialog {
    id: dialog
    property bool busy: false
    canAccept: !busy && oldField.text.length > 0 && newField.text.length >= 10 && newField.text === againField.text
    // A typed word can still be uncommitted pre-edit text: commit and retry.
    onAcceptBlocked: { Qt.inputMethod.commit(); if (canAccept) accept() }

    onAccepted: {
        api.changePassword(oldField.text, newField.text, function(err) {
            if (err) app.fail(err); else app.notify(qsTr("Password changed"))
        })
    }

    Column {
        width: parent.width
        DialogHeader { title: qsTr("Change password"); acceptText: qsTr("Change") }
        PasswordField {
            id: oldField
            width: parent.width
            label: qsTr("Current password")
            placeholderText: label
        }
        PasswordField {
            id: newField
            width: parent.width
            label: newField.text.length > 0 && newField.text.length < 10 ? qsTr("At least 10 characters") : qsTr("New password")
            placeholderText: qsTr("New password")
        }
        PasswordField {
            id: againField
            width: parent.width
            label: againField.text.length > 0 && againField.text !== newField.text ? qsTr("Passwords don't match") : qsTr("Repeat new password")
            placeholderText: qsTr("Repeat new password")
        }
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
            text: qsTr("Other apps and browsers logged in to this account may be logged out. Threadfish keeps the new login.")
        }
    }
}
