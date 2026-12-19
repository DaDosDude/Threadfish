import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components/Utils.js" as U

Page {
    id: page
    property bool anonymous: false
    property string presetInstance
    property string presetUser
    property string presetApi
    property bool popOnDone: false        // setup wizard: go back to it instead of the feed
    signal done()
    property var detected: null           // { instance, software, version, api, supported }
    property bool busy: false
    readonly property var apiChoices: ["", "v3", "v4"]

    function detect() {
        if (!instanceField.text.trim()) return
        busy = true
        detected = null
        var asked = instanceField.text
        api.detectInstance(asked, function(err, info) {
            if (asked !== instanceField.text) { busy = false; return }   // the address was edited meanwhile
            busy = false
            if (err) { app.notify(U.error(err)); return }
            detected = info
            if (!info.supported) app.notify(U.error("unsupported_software: " + info.software))
        })
    }

    function forcedApi() {
        return detected && detected.software === "lemmy" ? apiChoices[apiBox.currentIndex] : ""
    }

    // The keyboard may still hold the last word as uncommitted pre-edit text,
    // which isn't in `text` yet: commit it first, then say what's missing
    // instead of leaving a greyed-out button.
    function submit() {
        Qt.inputMethod.commit()
        if (!instanceField.text.trim()) { app.notify(qsTr("Enter the instance address")); instanceField.forceActiveFocus(); return }
        if (!anonymous && !userField.text.trim()) { app.notify(qsTr("Enter your username")); userField.forceActiveFocus(); return }
        if (!anonymous && !passField.text) { app.notify(qsTr("Enter your password")); passField.forceActiveFocus(); return }
        busy = true
        var done = function(err) {
            busy = false
            if (err) { app.notify(U.error(err)); return }
            page.done()
            if (popOnDone) app.closePage(page); else app.resetToFeed()
        }
        if (anonymous)
            api.browseAnonymously(instanceField.text, forcedApi(), done)
        else
            api.addAccount(instanceField.text, userField.text.trim(), passField.text,
                           totpField.text.trim(), forcedApi(), done)
    }

    Component.onCompleted: {
        if (presetInstance) { instanceField.text = presetInstance; detect() }
        if (presetUser) userField.text = presetUser
        if (presetApi) apiBox.currentIndex = apiChoices.indexOf(presetApi)
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width

            PageHeader { title: page.anonymous ? qsTr("Browse instance") : qsTr("Add account") }

            TextField {
                id: instanceField
                width: parent.width
                label: qsTr("Instance")
                placeholderText: "retrofed.com"
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: page.detect()
                onActiveFocusChanged: if (!activeFocus && text && !page.detected) page.detect()
                onTextChanged: page.detected = null
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                visible: !!page.detected
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: page.detected && page.detected.supported ? Theme.highlightColor : Theme.errorColor
                text: page.detected ? (page.detected.software + " " + page.detected.version
                                       + (page.detected.supported ? " · " + qsTr("auto: %1").arg(page.detected.api) : " · " + qsTr("not supported")))
                                    : ""
            }

            // Lemmy 1.x still serves /api/v3; allow forcing either.
            ComboBox {
                id: apiBox
                visible: !!page.detected && page.detected.software === "lemmy"
                width: parent.width
                label: qsTr("API version")
                menu: ContextMenu {
                    MenuItem { text: qsTr("Automatic") }
                    MenuItem { text: qsTr("v3 (Lemmy 0.19)") }
                    MenuItem { text: qsTr("v4 (Lemmy 1.x)") }
                }
            }

            TextField {
                id: userField
                visible: !page.anonymous
                width: parent.width
                label: qsTr("Username or email")
                placeholderText: label
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: passField.focus = true
            }
            PasswordField {
                id: passField
                visible: !page.anonymous
                width: parent.width
                EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                EnterKey.onClicked: if (!page.busy) page.submit()
            }
            TextField {
                id: totpField
                // PieFed's login has no 2FA field.
                visible: !page.anonymous && (!page.detected || page.detected.supportsTotp)
                width: parent.width
                label: qsTr("2FA code (if enabled)")
                placeholderText: label
                inputMethodHints: Qt.ImhDigitsOnly
            }

            Item { width: 1; height: Theme.paddingLarge }

            Button {
                id: submitButton
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.busy ? qsTr("Working…") : (page.anonymous ? qsTr("Browse") : qsTr("Log in"))
                enabled: !page.busy
                onClicked: page.submit()
            }
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: page.busy
                size: BusyIndicatorSize.Medium
            }
        }
        VerticalScrollDecorator {}
    }
}
