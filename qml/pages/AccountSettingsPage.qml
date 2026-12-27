import QtQuick 2.0
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Utils.js" as U

// Settings stored on the server for the current account (synced with the
// website and other apps). Only what this server's API can change is shown.
// Accept saves the changed fields; profile pictures apply immediately.
Dialog {
    id: page
    readonly property var orig: (api.site && api.site.settings) || ({})
    property var draft: ({})
    property bool loaded: false
    property bool saving: false
    property string pickingImage: ""

    function has(key) { return api.settingsKeys.indexOf(key) >= 0 }
    function val(key) { return draft[key] !== undefined ? draft[key] : orig[key] }
    function set(key, v) { var d = draft; d[key] = v; draft = d }
    function changes() {
        var out = {}, n = 0
        for (var k in draft) {
            var a = draft[k], b = orig[k]
            if (JSON.stringify(a) !== JSON.stringify(b)) { out[k] = a; n++ }
        }
        return n ? out : null
    }
    function langSummary() {
        var ids = val("languages") || [], all = (api.site && api.site.allLanguages) || [], names = []
        if (!ids.length) return qsTr("All languages")
        for (var i = 0; i < all.length; i++) if (ids.indexOf(all[i].id) >= 0) names.push(all[i].name)
        return names.length > 3 ? qsTr("%1 and %n more", "", names.length - 3).arg(names.slice(0, 3).join(", ")) : names.join(", ")
    }

    canAccept: !saving
    onAccepted: {
        var ch = changes()
        if (!ch) return
        api.saveAccountSettings(ch, function(err) {
            if (err) app.fail(err); else app.notify(qsTr("Account settings saved"))
        })
    }

    Component.onCompleted: api.refreshSite()

    Component {
        id: imagePicker
        ImagePickerPage {
            onSelectedContentPropertiesChanged: {
                var kind = page.pickingImage
                page.saving = true
                api.setProfileImage(kind, selectedContentProperties.filePath, function(err) {
                    page.saving = false
                    if (err) app.fail(err); else app.notify(kind === "avatar" ? qsTr("Avatar updated") : qsTr("Banner updated"))
                })
            }
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width

            DialogHeader {
                title: qsTr("Account settings")
                acceptText: page.changes() ? qsTr("Save") : qsTr("Done")
            }
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Stored on %1 for %2, shared with the website and other apps.").arg(api.instance).arg(api.username)
            }

            // ---------------------------------------------------- profile
            SectionHeader { text: qsTr("Profile") }
            Item {
                width: parent.width
                height: Theme.itemSizeExtraLarge
                Rectangle {
                    anchors.fill: parent
                    color: Theme.rgba(Theme.highlightBackgroundColor, 0.1)
                    Image {
                        anchors.fill: parent
                        readonly property bool shown: !!page.val("banner")
                        visible: shown
                        source: shown ? app.imgUrl(page.val("banner"), "full") : ""
                    sourceSize.width: Math.max(width, 1) * 1.5
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        clip: true
                    }
                }
                Avatar {
                    always: true
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    size: Theme.iconSizeLarge
                    source: page.val("avatar") || ""
                    fallback: api.username
                }
            }
            ButtonLayout {
                Button {
                    text: qsTr("Change avatar")
                    enabled: !page.saving && page.has("avatar")
                    onClicked: { page.pickingImage = "avatar"; pageStack.push(imagePicker) }
                }
                Button {
                    text: qsTr("Change banner")
                    enabled: !page.saving && page.has("banner")
                    onClicked: { page.pickingImage = "banner"; pageStack.push(imagePicker) }
                }
                Button {
                    visible: !!page.val("avatar")
                    text: qsTr("Remove avatar")
                    onClicked: api.clearProfileImage("avatar", function(err) { if (err) app.fail(err) })
                }
                Button {
                    visible: !!page.val("banner")
                    text: qsTr("Remove banner")
                    onClicked: api.clearProfileImage("banner", function(err) { if (err) app.fail(err) })
                }
            }
            TextField {
                visible: page.has("displayName")
                width: parent.width
                label: qsTr("Display name")
                placeholderText: api.username
                text: page.orig.displayName || ""
                onTextChanged: if (activeFocus) page.set("displayName", text)
                EnterKey.onClicked: focus = false
            }
            TextArea {
                visible: page.has("bio")
                width: parent.width
                label: qsTr("Bio (Markdown)")
                placeholderText: qsTr("About you")
                text: page.orig.bio || ""
                onTextChanged: if (activeFocus) page.set("bio", text)
            }
            TextField {
                visible: page.has("email")
                width: parent.width
                label: qsTr("Email")
                placeholderText: qsTr("Email")
                inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
                text: page.orig.email || ""
                onTextChanged: if (activeFocus) page.set("email", text)
                EnterKey.onClicked: focus = false
            }
            TextSwitch {
                visible: page.has("botAccount")
                text: qsTr("This is a bot account")
                checked: !!page.val("botAccount")
                onClicked: page.set("botAccount", checked)
            }

            // ---------------------------------------------------- content
            SectionHeader { text: qsTr("Content") }
            TextSwitch {
                visible: page.has("showNsfw")
                text: qsTr("Show NSFW content")
                checked: !!page.val("showNsfw")
                onClicked: page.set("showNsfw", checked)
            }
            TextSwitch {
                visible: page.has("blurNsfw")
                text: qsTr("Blur NSFW images")
                checked: !!page.val("blurNsfw")
                onClicked: page.set("blurNsfw", checked)
            }
            TextSwitch {
                visible: page.has("showBots")
                text: qsTr("Show bot accounts")
                checked: !!page.val("showBots")
                onClicked: page.set("showBots", checked)
            }
            TextSwitch {
                visible: page.has("showReadPosts")
                text: qsTr("Show read posts")
                checked: !!page.val("showReadPosts")
                onClicked: page.set("showReadPosts", checked)
            }
            TextSwitch {
                visible: page.has("hideLowQuality")
                text: qsTr("Hide low-quality communities")
                description: qsTr("Communities the admins marked as low quality")
                checked: !!page.val("hideLowQuality")
                onClicked: page.set("hideLowQuality", checked)
            }
            Repeater {
                // PieFed visibility selects
                model: [["nsfwVisibility", qsTr("NSFW posts"), ["Show", "Blur", "Hide", "Transparent"]],
                        ["nsflVisibility", qsTr("NSFL posts"), ["Show", "Blur", "Hide", "Transparent"]],
                        ["botVisibility", qsTr("Bot accounts"), ["Show", "Blur", "Hide", "Transparent"]],
                        ["aiVisibility", qsTr("AI-generated content"), ["Show", "Label", "Hide", "Transparent"]]]
                delegate: ComboBox {
                    id: visBox
                    readonly property string key: modelData[0]
                    readonly property var options: modelData[2]
                    visible: page.has(key)
                    width: col.width
                    label: modelData[1]
                    currentIndex: Math.max(0, options.indexOf(page.val(key) || "Show"))
                    menu: ContextMenu {
                        Repeater {
                            model: visBox.options
                            MenuItem {
                                text: ({ Show: qsTr("Show"), Blur: qsTr("Blur"), Hide: qsTr("Hide"), Label: qsTr("Label"),
                                         Transparent: qsTr("Transparent") })[modelData] || modelData
                                onClicked: page.set(visBox.key, modelData)
                            }
                        }
                    }
                }
            }
            ValueButton {
                visible: page.has("languages")
                label: qsTr("Languages")
                value: page.langSummary()
                description: qsTr("Posts and comments in other languages are hidden")
                onClicked: {
                    var p = pageStack.push(Qt.resolvedUrl("LanguagesPage.qml"), { selected: page.val("languages") || [] })
                    p.done.connect(function(ids) { page.set("languages", ids) })
                }
            }

            // ---------------------------------------------------- defaults
            SectionHeader { text: qsTr("Defaults on the website") }
            Repeater {
                model: [["defaultListing", qsTr("Default feed"), api.listingTypes],
                        ["defaultSort", qsTr("Default post sort"), api.postSorts],
                        ["defaultCommentSort", qsTr("Default comment sort"), api.commentSorts]]
                delegate: ComboBox {
                    id: defBox
                    readonly property string key: modelData[0]
                    readonly property var options: modelData[2] || []
                    visible: page.has(key)
                    width: col.width
                    label: modelData[1]
                    currentIndex: Math.max(0, options.indexOf(page.val(key)))
                    menu: ContextMenu {
                        Repeater {
                            model: defBox.options
                            MenuItem { text: U.prettySort(modelData); onClicked: page.set(defBox.key, modelData) }
                        }
                    }
                }
            }

            // ---------------------------------------------------- notifications
            SectionHeader { text: qsTr("Messages and email") }
            TextSwitch {
                visible: page.has("emailNotifications")
                text: qsTr("Email notifications")
                description: qsTr("For replies, mentions and messages, if the instance sends email")
                checked: !!page.val("emailNotifications")
                onClicked: page.set("emailNotifications", checked)
            }
            TextSwitch {
                visible: page.has("privateMessages")
                text: qsTr("Allow private messages")
                checked: page.val("privateMessages") !== false
                onClicked: page.set("privateMessages", checked)
            }
            ComboBox {
                id: pmBox
                visible: page.has("acceptMessages")
                width: parent.width
                label: qsTr("Accept private messages from")
                readonly property var options: ["All", "Trusted", "Local", "None"]
                currentIndex: Math.max(0, options.indexOf(page.val("acceptMessages") || "All"))
                menu: ContextMenu {
                    MenuItem { text: qsTr("Anyone"); onClicked: page.set("acceptMessages", "All") }
                    MenuItem { text: qsTr("Trusted instances"); onClicked: page.set("acceptMessages", "Trusted") }
                    MenuItem { text: qsTr("This instance only"); onClicked: page.set("acceptMessages", "Local") }
                    MenuItem { text: qsTr("Nobody"); onClicked: page.set("acceptMessages", "None") }
                }
            }

            // ---------------------------------------------------- security, blocks
            SectionHeader { text: qsTr("Security and blocks") }
            ValueButton {
                label: qsTr("Blocked")
                value: {
                    var b = (api.site && api.site.blocks) || {}
                    return qsTr("%1 users, %2 communities, %3 instances")
                            .arg((b.persons || []).length).arg((b.communities || []).length).arg((b.instances || []).length)
                }
                onClicked: pageStack.push(Qt.resolvedUrl("BlocksPage.qml"))
            }
            ValueButton {
                visible: !!api.accountCaps.password
                label: qsTr("Change password")
                onClicked: pageStack.push(Qt.resolvedUrl("ChangePasswordDialog.qml"))
            }
            ValueButton {
                visible: !!api.accountCaps.totp
                label: qsTr("Two-factor authentication")
                value: page.orig.totpEnabled ? qsTr("On") : qsTr("Off")
                onClicked: pageStack.push(Qt.resolvedUrl("TotpPage.qml"))
            }
            Label {
                visible: !api.accountCaps.password
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("This server's app API has no password change or two-factor setup; use the website.")
            }
        }
        VerticalScrollDecorator {}
    }
}
