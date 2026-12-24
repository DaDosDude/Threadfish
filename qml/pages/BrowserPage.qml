import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.WebView 1.0
import Sailfish.WebEngine 1.0

// In-app browser for ordinary web links (Settings → Open web links). Always private:
// no history, cookies or logins are kept once the page closes.
WebViewPage {
    id: page
    property string url
    allowedOrientations: Orientation.All

    // black until there is a link (behind "Open the link?", before Open)
    Rectangle { anchors.fill: parent; color: "black"; visible: !page.url }

    WebView {
        id: web
        visible: !!page.url
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        privateMode: true
        url: page.url
    }
    // The engine's own "Save this password?" question can crash an app with a web view
    // (it did in Soarr), and with nothing kept there is nothing to save anyway.
    Component.onCompleted: {
        WebEngineSettings.setPreference("signon.rememberSignons", false)
        WebEngineSettings.setPreference("signon.autofillForms", false)
    }
    function passwordSavingOff() { return WebEngineSettings.prefs === undefined || WebEngineSettings.prefs["signon.rememberSignons"] === false }   // tests

    Rectangle {
        id: bar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.itemSizeSmall
        color: Theme.rgba(Theme.highlightDimmerColor, 0.9)
        IconButton {
            id: backBtn
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            icon.source: "image://theme/icon-m-back"
            enabled: web.canGoBack
            onClicked: web.goBack()
        }
        Column {
            anchors { left: backBtn.right; right: actions.left; verticalCenter: parent.verticalCenter }
            Label {
                width: parent.width
                text: web.title || page.url
                truncationMode: TruncationMode.Fade
                font.pixelSize: Theme.fontSizeSmall
            }
            Label {
                width: parent.width
                text: ("" + web.url).replace(/^https?:\/\//, "")
                truncationMode: TruncationMode.Fade
                font.pixelSize: Theme.fontSizeTiny
                color: Theme.secondaryColor
            }
        }
        Row {
            id: actions
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            IconButton {
                icon.source: web.loading ? "image://theme/icon-m-reset" : "image://theme/icon-m-refresh"
                onClicked: web.loading ? web.stop() : web.reload()
            }
            IconButton {
                icon.source: "image://theme/icon-m-clipboard"
                onClicked: { Clipboard.text = "" + web.url; app.notify(qsTr("Link copied")) }
            }
            IconButton {
                icon.source: "image://theme/icon-m-website"
                onClicked: app.openExternal("" + web.url)
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            height: 2
            width: parent.width * (web.loading ? web.loadProgress / 100 : 0)
            color: Theme.highlightColor
        }
    }
}
