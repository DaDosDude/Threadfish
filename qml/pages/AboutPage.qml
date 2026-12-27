import QtQuick 2.0
import Sailfish.Silica 1.0

// About: version, author, project page, the recent log for bug reports, privacy, licence, credits.
Page {
    id: page
    allowedOrientations: Orientation.All

    readonly property string projectUrl: "https://github.com/DaDosDude/Threadfish"

    // The log with a first line saying which version and which kind of server (no addresses or names)
    function logText() {
        var server = api.ready ? " · " + api.software + " " + api.softwareVersion + " (" + api.apiLabel + ")" : ""
        return Log.text("Threadfish " + appVersion + server)
    }
    function scrub(t) { return Log.scrub(t) }       // tests
    function copyLog() {
        Clipboard.text = logText()
        app.notify(qsTr("Log copied: paste it into your bug report"))
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader { title: qsTr("About") }

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "/usr/share/icons/hicolor/172x172/apps/harbour-threadfish.png"
                width: Theme.itemSizeExtraLarge
                height: width
                sourceSize.width: width
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Threadfish"
                font.pixelSize: Theme.fontSizeExtraLarge
                color: Theme.highlightColor
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Version %1").arg(appVersion)
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("PieFed and Lemmy on your Sailfish OS phone.")
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("By DosDude")
                color: Theme.highlightColor
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: api.ready
                text: qsTr("Connected to %1 (%2 %3, %4)").arg(api.instance).arg(api.software).arg(api.softwareVersion).arg(api.apiLabel)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Project page")
                onClicked: app.openExternal(page.projectUrl)
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "github.com/DaDosDude/Threadfish"
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }

            // For bug reports: Threadfish's recent log (kept in memory only), logins and passwords left out
            Button {
                objectName: "copyLog"
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Copy log")
                onClicked: page.copyLog()
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("For a bug report: copies what Threadfish logged recently. Logins and passwords are left out; "
                           + "server names stay, so check it before posting it publicly.")
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
            }

            SectionHeader { text: qsTr("Privacy") }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Threadfish talks to the servers you log in to or browse, and to wherever the pictures and videos in posts are hosted. "
                           + "No analytics, no tracking. Logins are stored encrypted on your phone. "
                           + "Only with \"Third-party videos in the app\" switched on (off by default) does it ask video sites "
                           + "for their videos, and for the pictures of video posts that came without one.")
            }

            SectionHeader { text: qsTr("License") }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Free software under the GNU General Public License, version 3 or later. "
                           + "You may use, share and change it; changed versions you share stay under the same license.")
            }

            SectionHeader { text: qsTr("Credits") }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("Markdown rendering by md4c (MIT). Colour emoji from Noto Emoji by Google (SIL Open Font License 1.1). "
                           + "Lemmy and PieFed are projects of their own; Threadfish is not affiliated with them.")
            }
        }
        VerticalScrollDecorator {}
    }
}
