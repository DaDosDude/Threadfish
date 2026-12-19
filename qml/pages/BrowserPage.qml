import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.WebView 1.0

// In-app browser for ordinary web links (Settings → Open web links).
WebViewPage {
    id: page
    property string url
    allowedOrientations: Orientation.All

    WebView {
        id: web
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        url: page.url
    }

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
