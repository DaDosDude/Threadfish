import QtQuick 2.0
import Sailfish.Silica 1.0

// Two-factor authentication (Lemmy). Enabling: generate a secret, add it
// to an authenticator app, confirm with a code. Disabling needs a code too.
Page {
    id: page
    readonly property bool enabled2fa: !!(api.site && api.site.settings && api.site.settings.totpEnabled)
    property string secretUrl: ""
    property bool busy: false
    readonly property string secret: {
        var m = /[?&]secret=([^&]+)/.exec(secretUrl)
        return m ? decodeURIComponent(m[1]) : ""
    }

    function generate() {
        busy = true
        api.totpGenerate(function(err, url) {
            busy = false
            if (err) { app.fail(err); return }
            secretUrl = url
        })
    }
    function confirm(enable) {
        busy = true
        api.totpUpdate(codeField.text.trim(), enable, function(err) {
            busy = false
            if (err) { app.fail(err); return }
            codeField.text = ""
            secretUrl = ""
            app.notify(enable ? qsTr("Two-factor authentication is on") : qsTr("Two-factor authentication is off"))
        })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: qsTr("Two-factor authentication")
                description: page.enabled2fa ? qsTr("On") : qsTr("Off")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                text: page.enabled2fa ? qsTr("Enter a code from your authenticator app to turn two-factor authentication off.")
                    : !page.secretUrl ? qsTr("Logging in will also need a 6-digit code from an authenticator app.")
                    : qsTr("Add this key to your authenticator app, then enter the code it shows.")
            }
            Button {
                visible: !page.enabled2fa && !page.secretUrl
                anchors.horizontalCenter: parent.horizontalCenter
                enabled: !page.busy
                text: qsTr("Set up")
                onClicked: page.generate()
            }

            // secret
            Column {
                visible: !!page.secretUrl
                width: parent.width
                spacing: Theme.paddingSmall
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.WrapAnywhere
                    horizontalAlignment: Text.AlignHCenter
                    font.family: "monospace"
                    font.pixelSize: Theme.fontSizeLarge
                    color: Theme.primaryColor
                    text: page.secret.replace(/(.{4})/g, "$1 ").trim()
                }
                ButtonLayout {
                    Button {
                        text: qsTr("Copy key")
                        onClicked: { Clipboard.text = page.secret; app.notify(qsTr("Copied")) }
                    }
                    Button {
                        text: qsTr("Open in authenticator")
                        onClicked: Qt.openUrlExternally(page.secretUrl)
                    }
                }
            }

            TextField {
                id: codeField
                visible: page.enabled2fa || !!page.secretUrl
                width: parent.width
                label: qsTr("6-digit code")
                placeholderText: label
                inputMethodHints: Qt.ImhDigitsOnly
                maximumLength: 6
                EnterKey.enabled: text.length === 6
                EnterKey.onClicked: page.confirm(!page.enabled2fa)
            }
            Button {
                visible: codeField.visible
                anchors.horizontalCenter: parent.horizontalCenter
                enabled: !page.busy && codeField.text.trim().length === 6
                text: page.enabled2fa ? qsTr("Turn off") : qsTr("Turn on")
                onClicked: page.confirm(!page.enabled2fa)
            }
        }
        VerticalScrollDecorator {}
    }
}
