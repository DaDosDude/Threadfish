import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components/Utils.js" as U

// First-run wizard: account (or anonymous), feed, layout, content,
// notifications. Every choice is an ordinary setting, changeable later.
Page {
    id: page
    readonly property var s: app.settings
    readonly property var steps: ["welcome", "account", "feed", "look", "content", "notify", "done"]
    readonly property var titles: [qsTr("Welcome"), qsTr("Account"), qsTr("Your feed"), qsTr("Layout"),
                                   qsTr("Content"), qsTr("Notifications"), qsTr("All set")]
    property int step: 0
    property bool firstRun: true          // false when opened again from Settings
    readonly property string current: steps[step]
    // Instances offered for anonymous browsing.
    readonly property var instances: ["lemmy.world", "piefed.social", "retrolemmy.com", "retrofed.com"]
    backNavigation: !firstRun

    function next() {
        if (step < steps.length - 1) step++
        else finish()
    }
    function back() { if (step > 0) step-- }
    function finish() {
        s.setupDone = true
        if (!firstRun) pageStack.pop()
        else if (api.ready) app.resetToFeed()
        else { pageStack.clear(); pageStack.push(Qt.resolvedUrl("AccountsPage.qml"), {}, PageStackAction.Immediate) }
    }
    function login(anonymous, instance) {
        var p = pageStack.push(Qt.resolvedUrl("LoginPage.qml"),
                               { anonymous: anonymous, presetInstance: instance || "", popOnDone: true })
        p.done.connect(function() { step = steps.indexOf("feed") })
    }
    // ---- reusable option row ----
    Component {
        id: optionRow
        BackgroundItem {
            id: opt
            property string title
            property string description
            property bool selected
            width: parent ? parent.width : 0
            height: Math.max(Theme.itemSizeSmall, optCol.height + 2 * Theme.paddingMedium)
            highlighted: down || selected
            Rectangle {
                visible: opt.selected
                width: Theme.paddingSmall
                height: parent.height
                color: Theme.highlightColor
            }
            Column {
                id: optCol
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    width: parent.width
                    text: title
                    wrapMode: Text.Wrap
                    color: opt.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    visible: !!description
                    text: description
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                }
            }
        }
    }

    SilicaFlickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: nav.top }
        contentHeight: col.height + Theme.paddingLarge
        clip: true

        Column {
            id: col
            width: parent.width

            PageHeader {
                title: page.titles[page.step]
                description: page.step > 0 && page.step < page.steps.length - 1
                             ? qsTr("Step %1 of %2").arg(page.step).arg(page.steps.length - 2) : ""
            }

            // ------------------------------------------------------- welcome
            Column {
                visible: page.current === "welcome"
                width: parent.width
                spacing: Theme.paddingLarge
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    source: "/usr/share/icons/hicolor/172x172/apps/harbour-threadfish.png"
                    width: Theme.itemSizeHuge; height: width
                    sourceSize.width: width
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Theme.fontSizeLarge
                    color: Theme.highlightColor
                    text: qsTr("Threadfish")
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.secondaryHighlightColor
                    text: qsTr("A client for Lemmy and PieFed. A few quick choices and you're reading. Everything can be changed later in Settings.")
                }
            }

            // ------------------------------------------------------- account
            Column {
                visible: page.current === "account"
                width: parent.width
                spacing: Theme.paddingSmall
                Label {
                    visible: api.ready
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    color: Theme.highlightColor
                    text: api.loggedIn ? qsTr("Logged in as %1@%2").arg(api.username).arg(api.instance)
                                       : qsTr("Browsing %1 without an account").arg(api.instance)
                }
                Loader {
                    width: parent.width
                    sourceComponent: optionRow
                    onLoaded: {
                        item.title = Qt.binding(function() { return api.loggedIn ? qsTr("Add another account") : qsTr("Log in") })
                        item.description = qsTr("Lemmy or PieFed, any instance. Two-factor works on Lemmy.")
                        item.clicked.connect(function() { page.login(false) })
                    }
                }
                SectionHeader { text: qsTr("Or browse without an account") }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: qsTr("Read anything on an instance anonymously. You can log in later from Accounts.")
                }
                Repeater {
                    model: page.instances
                    delegate: Loader {
                        width: parent.width
                        sourceComponent: optionRow
                        onLoaded: {
                            item.title = modelData
                            item.selected = Qt.binding(function() { return api.ready && !api.loggedIn && api.instance === modelData })
                            item.clicked.connect(function() { page.login(true, modelData) })
                        }
                    }
                }
                Loader {
                    width: parent.width
                    sourceComponent: optionRow
                    onLoaded: {
                        item.title = qsTr("Another instance…")
                        item.clicked.connect(function() { page.login(true, "") })
                    }
                }
            }

            // ------------------------------------------------------- feed
            Column {
                visible: page.current === "feed"
                width: parent.width
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryHighlightColor
                    text: qsTr("What the app opens with.")
                }
                Repeater {
                    model: [""].concat(api.ready ? api.listingTypes : ["Subscribed", "Local", "All"])
                    delegate: Loader {
                        width: parent.width
                        sourceComponent: optionRow
                        onLoaded: {
                            var d = ({ "": qsTr("Subscribed when logged in, otherwise All"),
                                       Subscribed: qsTr("Communities you follow"),
                                       Local: qsTr("Everything posted on your instance"),
                                       All: qsTr("Everything your instance knows about"),
                                       Popular: qsTr("PieFed's popular posts"),
                                       Moderating: qsTr("Communities you moderate"),
                                       ModeratorView: qsTr("Communities you moderate"),
                                       Suggested: qsTr("Lemmy's suggestions") })[modelData] || ""
                            item.title = modelData ? U.prettySort(modelData) : qsTr("Automatic")
                            item.description = d
                            item.selected = Qt.binding(function() { return app.pref("defaultListing") === modelData })
                            item.clicked.connect(function() { { app.setPref("defaultListing", modelData); page.s.defaultListing = modelData } })
                        }
                    }
                }
                ComboBox {
                    id: sortBox
                    width: parent.width
                    label: qsTr("Sort posts by")
                    readonly property var options: [""].concat(api.ready ? api.postSorts : [])
                    currentIndex: Math.max(0, options.indexOf(app.pref("defaultSort")))
                    menu: ContextMenu {
                        Repeater {
                            model: sortBox.options
                            MenuItem {
                                text: modelData ? U.prettySort(modelData) : qsTr("Server default")
                                onClicked: { app.setPref("defaultSort", modelData); page.s.defaultSort = modelData }
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------- look
            Column {
                visible: page.current === "look"
                width: parent.width
                Grid {
                    id: viewGrid
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    columns: 2
                    spacing: Theme.paddingMedium
                    readonly property real cell: (width - spacing) / 2
                    Repeater {
                        model: app.postViews.map(function(v) { return [v, app.postViewName(v)] })
                        delegate: BackgroundItem {
                            id: vb
                            width: viewGrid.cell
                            height: width * 1.25
                            readonly property string v: modelData[0]
                            highlighted: down || app.pref("postView") === v
                            onClicked: { app.setPref("postView", v); page.s.postView = v }
                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                radius: Theme.paddingSmall
                                border.width: app.pref("postView") === vb.v ? 3 : 1
                                border.color: app.pref("postView") === vb.v ? Theme.highlightColor : Theme.rgba(Theme.secondaryColor, 0.5)
                            }
                            // schematic preview
                            Item {
                                id: sketch
                                anchors { fill: parent; margins: Theme.paddingMedium; bottomMargin: Theme.itemSizeExtraSmall }
                                clip: true
                                readonly property color ink: Theme.rgba(Theme.highlightColor, 0.55)
                                readonly property color dim: Theme.rgba(Theme.secondaryColor, 0.45)
                                Column {
                                    visible: vb.v === "card" || vb.v === "cardfull" || vb.v === "smallcard"
                                    width: parent.width
                                    spacing: Theme.paddingSmall
                                    Repeater {
                                        model: vb.v === "smallcard" ? 2 : 1
                                        Column {
                                            width: sketch.width
                                            spacing: Theme.paddingSmall / 2
                                            Rectangle { width: parent.width * 0.7; height: Theme.paddingMedium; color: sketch.ink }
                                            Rectangle {
                                                width: parent.width
                                                height: sketch.height * (vb.v === "card" ? 0.55 : vb.v === "cardfull" ? 0.8 : 0.22)
                                                color: sketch.dim; radius: Theme.paddingSmall
                                            }
                                            Rectangle { width: parent.width * 0.4; height: Theme.paddingSmall; color: sketch.dim }
                                            Repeater {
                                                model: vb.v === "card" ? 3 : 0
                                                Rectangle { width: sketch.width * (0.9 - index * 0.2); height: Theme.paddingSmall; color: sketch.dim }
                                            }
                                        }
                                    }
                                }
                                Column {
                                    visible: vb.v === "list"
                                    width: parent.width
                                    spacing: Theme.paddingMedium
                                    Repeater {
                                        model: 4
                                        Row {
                                            spacing: Theme.paddingSmall
                                            Rectangle { width: sketch.width * 0.25; height: width; color: sketch.dim }
                                            Column {
                                                spacing: Theme.paddingSmall / 2
                                                Rectangle { width: sketch.width * 0.65; height: Theme.paddingMedium; color: sketch.ink }
                                                Rectangle { width: sketch.width * 0.4; height: Theme.paddingSmall; color: sketch.dim }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    visible: vb.v === "slides"
                                    anchors.fill: parent
                                    color: sketch.dim
                                    radius: Theme.paddingSmall
                                    Rectangle {
                                        anchors { left: parent.left; bottom: parent.bottom; margins: Theme.paddingSmall }
                                        width: parent.width * 0.6; height: Theme.paddingMedium; color: sketch.ink
                                    }
                                    Column {
                                        anchors { right: parent.right; bottom: parent.bottom; margins: Theme.paddingSmall }
                                        spacing: Theme.paddingSmall
                                        Repeater { model: 3; Rectangle { width: Theme.paddingMedium; height: width; radius: width / 2; color: sketch.ink } }
                                    }
                                }
                            }
                            Label {
                                anchors { bottom: parent.bottom; bottomMargin: Theme.paddingMedium; horizontalCenter: parent.horizontalCenter }
                                text: modelData[1]
                                color: vb.highlighted ? Theme.highlightColor : Theme.primaryColor
                                font.pixelSize: Theme.fontSizeSmall
                            }
                        }
                    }
                }
                Item { width: 1; height: Theme.paddingMedium }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: ({ card: qsTr("Cards with a text preview and the picture fitted in a box."),
                             cardfull: qsTr("Cards with pictures over the full width, at their own height."),
                             smallcard: qsTr("Cards with cropped images, more posts per screen."),
                             list: qsTr("Compact rows with a thumbnail."),
                             slides: qsTr("One post per screen. Swipe up for the next; double-tap to upvote.") })[app.pref("postView")] || ""
                }
                TextSwitch {
                    text: qsTr("Show scores")
                    checked: page.s.showScores
                    onClicked: page.s.showScores = checked
                }
                Slider {
                    width: parent.width
                    minimumValue: 0.8
                    maximumValue: 1.4
                    stepSize: 0.05
                    value: page.s.fontScale
                    label: qsTr("Text size")
                    valueText: Math.round(value * 100) + "%"
                    onReleased: page.s.fontScale = value
                }
            }

            // ------------------------------------------------------- content
            Column {
                visible: page.current === "content"
                width: parent.width
                TextSwitch {
                    text: qsTr("Show NSFW posts")
                    checked: page.s.showNsfw
                    onClicked: page.s.showNsfw = checked
                }
                TextSwitch {
                    text: qsTr("Hide NSFW images")
                    description: qsTr("Images in NSFW posts stay hidden until opened")
                    enabled: page.s.showNsfw
                    checked: page.s.blurNsfw
                    onClicked: page.s.blurNsfw = checked
                }
                TextSwitch {
                    text: qsTr("Third-party videos in the app")
                    description: qsTr("Redgifs, Streamable, PeerTube and other video sites. Off: they open in the browser. On: the site is contacted when you tap play, or when such a slide is on screen in Slides, and sees your IP address.")
                    checked: page.s.thirdPartyVideos
                    onClicked: page.s.thirdPartyVideos = checked
                }
                TextSwitch {
                    text: qsTr("Open web links in the app")
                    description: qsTr("A private page that keeps nothing, with a button to open the browser. Off: links open in the browser.")
                    checked: page.s.openLinksWith === "inapp"
                    onClicked: page.s.openLinksWith = checked ? "inapp" : "external"
                }
                TextSwitch {
                    text: qsTr("Mark posts read when opened")
                    checked: page.s.markReadOnOpen
                    onClicked: page.s.markReadOnOpen = checked
                }
                TextSwitch {
                    text: qsTr("Hide read posts")
                    checked: page.s.hideRead
                    onClicked: page.s.hideRead = checked
                }
                ComboBox {
                    width: parent.width
                    label: qsTr("Image quality")
                    readonly property var options: ["auto", "saver", "full"]
                    currentIndex: Math.max(0, options.indexOf(page.s.imageQuality))
                    description: qsTr("Lemmy servers can send images scaled to the screen")
                    menu: ContextMenu {
                        MenuItem { text: qsTr("Fit to screen"); onClicked: page.s.imageQuality = "auto" }
                        MenuItem { text: qsTr("Data saver"); onClicked: page.s.imageQuality = "saver" }
                        MenuItem { text: qsTr("Original"); onClicked: page.s.imageQuality = "full" }
                    }
                }
                TextSwitch {
                    text: qsTr("Play videos in Slides")
                    checked: page.s.autoplaySlides
                    onClicked: page.s.autoplaySlides = checked
                }
                TextSwitch {
                    text: qsTr("Open fediverse links in the app")
                    checked: page.s.openLinksInApp
                    onClicked: page.s.openLinksInApp = checked
                }
            }

            // ------------------------------------------------------- notify
            Column {
                visible: page.current === "notify"
                width: parent.width
                TextSwitch {
                    text: qsTr("Notifications on the phone")
                    description: api.loggedIn ? qsTr("Everything new in the inbox, and reports if you moderate. Checked while the app is running.")
                                              : qsTr("Takes effect once you log in")
                    checked: page.s.notifications
                    onClicked: page.s.notifications = checked
                }
                TextSwitch {
                    text: qsTr("Also when Threadfish is closed")
                    description: qsTr("A short check in the background, every 15 minutes or at the interval below if that is longer. Uses a little battery.")
                    enabled: page.s.notifications
                    checked: page.s.notifyClosed
                    onClicked: page.s.notifyClosed = checked
                }
                Slider {
                    width: parent.width
                    enabled: page.s.notifications
                    minimumValue: 5
                    maximumValue: 60
                    stepSize: 5
                    value: page.s.pollMinutes
                    label: qsTr("Check interval")
                    valueText: qsTr("%1 min").arg(value)
                    onReleased: page.s.pollMinutes = value
                }
            }

            // ------------------------------------------------------- done
            Column {
                visible: page.current === "done"
                width: parent.width
                spacing: Theme.paddingLarge
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    color: Theme.highlightColor
                    text: api.ready ? qsTr("You're ready. Swipe left from the feed for feeds, favourites and your communities. Long-press a community to make it a favourite.")
                                    : qsTr("No account or instance picked yet. You'll land on Accounts to add one.")
                }
            }
        }
        VerticalScrollDecorator {}
    }

    // ---- navigation ----
    Item {
        id: nav
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.itemSizeLarge
        Row {
            anchors.centerIn: parent
            spacing: Theme.paddingSmall
            Repeater {
                model: page.steps.length
                Rectangle {
                    width: Theme.paddingSmall * 1.5; height: width; radius: width / 2
                    color: index === page.step ? Theme.highlightColor : Theme.rgba(Theme.secondaryColor, 0.5)
                }
            }
        }
        Button {
            anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
            visible: page.step > 0
            preferredWidth: Theme.buttonWidthSmall * 0.7
            text: qsTr("Back")
            onClicked: page.back()
        }
        Button {
            anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
            preferredWidth: Theme.buttonWidthSmall * 0.7
            text: page.current === "welcome" ? qsTr("Start")
                : page.current === "done" ? qsTr("Done")
                : page.current === "account" && !api.ready ? qsTr("Skip") : qsTr("Next")
            onClicked: page.next()
        }
    }
}
