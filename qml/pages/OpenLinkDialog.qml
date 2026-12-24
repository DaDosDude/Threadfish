import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components/Utils.js" as U

// "Open the link?" before a tap on a link's picture leaves the feed (Settings → Ask before
// opening a link). Open goes straight on to the in-app page (it takes the dialog's place), or
// to the browser; only a fediverse link opens from the page underneath (app.openLinkSoon).
// Silica makes the next page as soon as the dialog opens: it stays black and empty, and gets
// the link only once Open was chosen, so nothing loads before that.
Dialog {
    id: dialog
    property string url
    readonly property string target: app.webLinkTarget(url)
    acceptDestination: target === "inapp" ? Qt.resolvedUrl("BrowserPage.qml") : undefined
    acceptDestinationProperties: ({ url: "" })
    acceptDestinationAction: PageStackAction.Replace

    Column {
        width: parent.width
        DialogHeader { acceptText: qsTr("Open") }
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            text: qsTr("Open the link?")
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.highlightColor
            wrapMode: Text.Wrap
        }
        Item { width: 1; height: Theme.paddingLarge }
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            text: U.hostOf(dialog.url)
            color: Theme.highlightColor
        }
        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            text: dialog.url
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 4
            elide: Text.ElideRight
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.secondaryColor
        }
        Item { width: 1; height: Theme.paddingLarge }
        TextSwitch {
            id: dontAsk
            objectName: "dontAsk"
            text: qsTr("Don't ask again")
            description: qsTr("You can turn the question back on in Settings")
        }
    }
    onAccepted: {
        if (dontAsk.checked) app.settings.askOpenLink = false
        if (target === "inapp" && acceptDestinationInstance) acceptDestinationInstance.url = dialog.url
        else if (target === "browser") app.openExternal(dialog.url)
        else if (target === "") app.openLinkSoon(dialog.url)
    }
}
