import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import Sailfish.Pickers 1.0
import "../components/Utils.js" as U

// Settings: a short list of categories (plus About and the account's own settings); each category
// opens this page again with "section" set, showing only its own part.
Page {
    id: page
    readonly property var s: app.settings
    property string section: ""                 // "" = the list of categories
    readonly property var sections: [
        { key: "look", title: qsTr("Looks"), text: qsTr("Post view, background, emoji, text size") },
        { key: "feed", title: qsTr("Feeds and sorting"), text: qsTr("Default feed, sorts, marking as read") },
        { key: "media", title: qsTr("Pictures and video"), text: qsTr("Quality, GIFs, videos, cache") },
        { key: "content", title: qsTr("Content and filters"), text: qsTr("NSFW, bots, replies, names, filters") },
        { key: "behaviour", title: qsTr("Links and behaviour"), text: qsTr("Opening links, questions, vibration, saving") },
        { key: "notify", title: qsTr("Notifications"), text: qsTr("On the phone, also while closed, how often") },
        { key: "security", title: qsTr("Security and backup"), text: qsTr("Logins, export and import, setup") }
    ]
    function titleOf(key) { for (var i = 0; i < sections.length; i++) if (sections[i].key === key) return sections[i].title; return qsTr("Settings") }

    function pick(title, options, current, cb, labels) {
        var p = pageStack.push(Qt.resolvedUrl("SelectionPage.qml"), { title: title, options: options, current: current, labels: labels || [] })
        p.selected.connect(cb)
    }

    Component {
        id: importPicker
        FilePickerPage {
            nameFilters: ["*.json"]
            onSelectedContentPropertiesChanged: {
                var ok = app.importSettings(api.importSettings(selectedContentProperties.filePath))
                app.notify(ok ? qsTr("Settings imported") : qsTr("Not a Threadfish settings file"))
            }
        }
    }

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width

            PageHeader { title: page.section ? page.titleOf(page.section) : qsTr("Settings") }

            // ---- the list of categories
            BackgroundItem {
                objectName: "aboutRow"
                visible: !page.section
                height: Theme.itemSizeMedium
                onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
                Icon {
                    id: aboutIcon
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    source: "image://theme/icon-m-about"
                }
                Label {
                    anchors { left: aboutIcon.right; leftMargin: Theme.paddingLarge; verticalCenter: parent.verticalCenter }
                    text: qsTr("About Threadfish")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }
            Repeater {
                model: page.section ? [] : page.sections
                BackgroundItem {
                    objectName: "section_" + modelData.key
                    height: Theme.itemSizeMedium
                    onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"), { section: modelData.key })
                    Column {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        anchors.verticalCenter: parent.verticalCenter
                        Label { text: modelData.title; color: parent.parent.highlighted ? Theme.highlightColor : Theme.primaryColor }
                        Label {
                            width: parent.width
                            text: modelData.text
                            truncationMode: TruncationMode.Fade
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: Theme.secondaryColor
                        }
                    }
                }
            }

            ValueButton {
                visible: api.loggedIn && !page.section
                label: qsTr("Account settings")
                value: api.username + "@" + api.instance
                description: qsTr("Profile, content, languages, blocks, password. Stored on the server.")
                onClicked: pageStack.push(Qt.resolvedUrl("AccountSettingsPage.qml"))
            }

            Column {
                width: parent.width
                visible: page.section === "look"
                SectionHeader { text: qsTr("Layout") }
                ValueButton {
                    label: qsTr("Post view")
                    value: app.postViewName(app.pref("postView"))
                    description: qsTr("For this account. Slides: one post per screen, swipe up for the next")
                    onClicked: page.pick(qsTr("Post view"), app.postViews, app.pref("postView"),
                                         function(v) { app.setPref("postView", v) }, app.postViews.map(app.postViewName))
                }
                TextSwitch {
                    text: qsTr("Solid background")
                    description: qsTr("Black with a dark ambience, white with a light one, instead of the ambience picture")
                    checked: s.solidBackground
                    onClicked: s.solidBackground = checked
                }
                TextSwitch {
                    text: qsTr("Colour emoji")
                    description: qsTr("Off: emoji in Sailfish's own outline style")
                    checked: s.colorEmoji
                    onClicked: s.colorEmoji = checked
                }
                TextSwitch {
                    text: qsTr("Show upvote percentage")
                    checked: s.showUpvotePercent
                    onClicked: s.showUpvotePercent = checked
                }
                TextSwitch {
                    text: qsTr("Comment navigation button")
                    description: qsTr("Tap: next top-level comment. Long-press: previous")
                    checked: s.commentNavButton
                    onClicked: s.commentNavButton = checked
                }
                Slider {
                    width: parent.width
                    minimumValue: 0.8
                    maximumValue: 1.4
                    stepSize: 0.05
                    value: s.fontScale
                    label: qsTr("Text size")
                    valueText: Math.round(value * 100) + "%"
                    onReleased: s.fontScale = value
                }


            }
            Column {
                width: parent.width
                visible: page.section === "feed"
                SectionHeader { text: qsTr("Feed") }
                ValueButton {
                    label: qsTr("Default feed")
                    value: app.pref("defaultListing") ? U.prettySort(app.pref("defaultListing")) : qsTr("Automatic")
                    description: qsTr("For this account. Automatic: Subscribed when logged in, otherwise All")
                    onClicked: page.pick(qsTr("Default feed"), [""].concat(api.listingTypes), app.pref("defaultListing"),
                                         function(v) { app.setPref("defaultListing", v) })
                }
                ValueButton {
                    label: qsTr("Default post sort")
                    value: app.pref("defaultSort") ? U.prettySort(app.pref("defaultSort")) : qsTr("Server default")
                    description: qsTr("For this account, when its server supports it; for the feeds below that have no sort of their own")
                    onClicked: page.pick(qsTr("Default post sort"), [""].concat(api.postSorts), app.pref("defaultSort"),
                                         function(v) { app.setPref("defaultSort", v) })
                }
                // each main feed its own sort; sorting the feed itself sets it too
                Repeater {
                    model: api.listingTypes
                    ValueButton {
                        objectName: "feedSort" + modelData
                        label: qsTr("Sort for %1").arg(U.prettySort(modelData))
                        value: app.pref("sort" + modelData) ? U.prettySort(app.pref("sort" + modelData)) : qsTr("Default")
                        onClicked: page.pick(label, [""].concat(api.postSorts), app.pref("sort" + modelData) || "",
                                             function(v) { app.setPref("sort" + modelData, v) },
                                             [qsTr("Default")].concat(api.postSorts.map(U.prettySort)))
                    }
                }
                ValueButton {
                    objectName: "communitySort"
                    label: qsTr("Default sort for communities")
                    value: app.pref("communitySort") ? U.prettySort(app.pref("communitySort")) : qsTr("Default post sort")
                    description: qsTr("When you open a community. A sort you chose in a community itself comes first (Remember sort per community).")
                    onClicked: page.pick(qsTr("Default sort for communities"), [""].concat(api.postSorts), app.pref("communitySort"),
                                         function(v) { app.setPref("communitySort", v) },
                                         [qsTr("Default post sort")].concat(api.postSorts.map(U.prettySort)))
                }
                ValueButton {
                    label: qsTr("Default comment sort")
                    value: app.pref("defaultCommentSort") ? U.prettySort(app.pref("defaultCommentSort")) : qsTr("Hot")
                    description: qsTr("For this account")
                    onClicked: page.pick(qsTr("Default comment sort"), [""].concat(api.commentSorts), app.pref("defaultCommentSort"),
                                         function(v) { app.setPref("defaultCommentSort", v) })
                }
                TextSwitch {
                    text: qsTr("Show thumbnails")
                    checked: s.showThumbnails
                    onClicked: s.showThumbnails = checked
                }
                TextSwitch {
                    text: qsTr("Show scores")
                    checked: s.showScores
                    onClicked: s.showScores = checked
                }
                TextSwitch {
                    text: qsTr("Mark posts read when opened")
                    description: qsTr("Also when you open only the picture or video")
                    checked: s.markReadOnOpen
                    onClicked: s.markReadOnOpen = checked
                }
                TextSwitch {
                    text: qsTr("Mark read while scrolling")
                    description: qsTr("Posts you scroll past are marked read")
                    checked: s.markReadOnScroll
                    onClicked: s.markReadOnScroll = checked
                }
                TextSwitch {
                    text: qsTr("Hide read posts")
                    description: qsTr("In the front page feeds")
                    checked: s.hideRead
                    onClicked: s.hideRead = checked
                }

            }
            Column {
                width: parent.width
                visible: page.section === "media"
                SectionHeader { text: qsTr("Images and video") }
                ValueButton {
                    label: qsTr("Image quality")
                    value: ({ auto: qsTr("Fit to screen"), saver: qsTr("Data saver"), full: qsTr("Original") })[s.imageQuality] || s.imageQuality
                    description: qsTr("Lemmy servers can send images scaled down to the screen size")
                    onClicked: page.pick(qsTr("Image quality"), ["auto", "saver", "full"], s.imageQuality,
                                         function(v) { s.imageQuality = v }, [qsTr("Fit to screen"), qsTr("Data saver (half size)"), qsTr("Original")])
                }
                TextSwitch {
                    text: qsTr("Play videos in Slides")
                    description: qsTr("The current slide's video starts by itself")
                    checked: s.autoplaySlides
                    onClicked: s.autoplaySlides = checked
                }
                TextSwitch {
                    text: qsTr("Play GIFs in comments")
                    description: qsTr("Also in post text. Off: the first picture, a tap plays it")
                    checked: s.gifsInText
                    onClicked: s.gifsInText = checked
                }
                TextSwitch {
                    text: qsTr("Third-party videos in the app")
                    description: qsTr("Redgifs, Streamable, PeerTube and other video sites. Off: they open in the browser. On: the site is contacted when you tap play, or when such a slide is on screen in Slides, and sees your IP address.")
                    checked: s.thirdPartyVideos
                    onClicked: s.thirdPartyVideos = checked
                }
                TextSwitch {
                    text: qsTr("Videos without sound")
                    description: qsTr("The speaker button on a video changes this too")
                    checked: s.muteVideos
                    onClicked: s.muteVideos = checked
                }
                TextSwitch {
                    text: qsTr("Loop videos")
                    checked: s.loopVideos
                    onClicked: s.loopVideos = checked
                }
                Slider {
                    id: cacheSlider
                    width: parent.width
                    minimumValue: 0
                    maximumValue: 1000
                    stepSize: 50
                    value: imageCache.maxMB
                    label: qsTr("Image cache size")
                    valueText: value > 0 ? qsTr("%1 MB").arg(value) : qsTr("Off")
                    onReleased: imageCache.maxMB = value
                }
                ButtonLayout {
                    Button {
                        id: clearButton
                        property real used: imageCache.sizeMB()
                        text: qsTr("Clear image cache (%1 MB)").arg(Math.round(used))
                        onClicked: { imageCache.clear(); used = imageCache.sizeMB(); app.notify(qsTr("Image cache cleared")) }
                    }
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: qsTr("Cache size changes apply after restarting the app.")
                }

            }
            Column {
                width: parent.width
                visible: page.section === "content"
                SectionHeader { text: qsTr("Content") }
                TextSwitch {
                    text: qsTr("Show NSFW posts")
                    checked: s.showNsfw
                    onClicked: s.showNsfw = checked
                }
                TextSwitch {
                    text: qsTr("Hide NSFW images")
                    description: qsTr("Images in NSFW posts stay hidden until opened")
                    checked: s.blurNsfw
                    onClicked: s.blurNsfw = checked
                }
                TextSwitch {
                    text: qsTr("Open fediverse links in the app")
                    description: qsTr("Posts, comments, communities and users on any Lemmy or PieFed instance")
                    checked: s.openLinksInApp
                    onClicked: s.openLinksInApp = checked
                }

            }
            Column {
                width: parent.width
                visible: page.section === "content"
                SectionHeader { text: qsTr("Reading") }
                TextSwitch {
                    text: qsTr("Hide bot accounts")
                    description: qsTr("Bot posts are dropped from feeds; bot comments fold to one line")
                    checked: s.hideBots
                    onClicked: s.hideBots = checked
                }
                TextSwitch {
                    text: qsTr("Collapse replies by default")
                    description: qsTr("Only top-level comments are open; tap one to show its replies")
                    checked: s.collapseReplies
                    onClicked: s.collapseReplies = checked
                }
                TextSwitch {
                    text: qsTr("Show avatars")
                    description: qsTr("Off: letters instead of pictures in lists")
                    checked: s.showAvatars
                    onClicked: s.showAvatars = checked
                }
                TextSwitch {
                    text: qsTr("Show instance names")
                    description: qsTr("name@instance for users and communities")
                    checked: s.showInstanceNames
                    onClicked: s.showInstanceNames = checked
                }
                TextSwitch {
                    visible: api.software === "piefed"
                    text: qsTr("Hide microblogs in Local")
                    description: qsTr("PieFed: leave out Mastodon-style posts (the local \"microblogs\" community) from the Local feed, like the website does")
                    checked: s.hideMicroblogs
                    onClicked: s.hideMicroblogs = checked
                }
                TextSwitch {
                    text: qsTr("Remember sort per community")
                    checked: s.rememberCommunitySort
                    onClicked: s.rememberCommunitySort = checked
                }
                ValueButton {
                    label: qsTr("Open web links")
                    value: s.openLinksWith === "inapp" ? qsTr("In the app") : qsTr("In the browser")
                    description: qsTr("In the app: a private page that keeps nothing. Fediverse links follow the setting under Content")
                    onClicked: page.pick(qsTr("Open web links"), ["external", "inapp"], s.openLinksWith,
                                         function(v) { s.openLinksWith = v }, [qsTr("In the browser"), qsTr("In the app")])
                }

            }
            Column {
                width: parent.width
                visible: page.section === "behaviour"
                SectionHeader { text: qsTr("Behaviour") }
                TextSwitch {
                    text: qsTr("Ask before discarding drafts")
                    description: qsTr("Unsent posts, comments and messages need the close button instead of the back swipe")
                    checked: s.confirmDiscard
                    onClicked: s.confirmDiscard = checked
                }
                TextSwitch {
                    text: qsTr("Haptic feedback")
                    description: qsTr("A tick when you vote or save")
                    checked: s.haptics
                    onClicked: s.haptics = checked
                }
                TextSwitch {
                    text: qsTr("Upvote when saving")
                    checked: s.upvoteOnSave
                    onClicked: s.upvoteOnSave = checked
                }
                TextSwitch {
                    text: qsTr("Time to undo when removing from saved")
                    description: qsTr("A bar at the top, tap it to keep the post or comment saved")
                    checked: s.askUnsave
                    onClicked: s.askUnsave = checked
                }
                TextSwitch {
                    text: qsTr("Ask before opening a link")
                    description: qsTr("List view: a tap on the picture of a link post opens the link; first ask")
                    checked: s.askOpenLink
                    onClicked: s.askOpenLink = checked
                }
                TextSwitch {
                    text: qsTr("Show read items in the inbox")
                    description: qsTr("Off: only unread replies, mentions and messages")
                    checked: s.inboxShowRead
                    onClicked: s.inboxShowRead = checked
                }

            }
            Column {
                width: parent.width
                visible: page.section === "content"
                SectionHeader { text: qsTr("Filters") }
                TextField {
                    width: parent.width
                    label: qsTr("Hide titles containing (comma-separated)")
                    placeholderText: label
                    text: s.filterKeywords
                    onActiveFocusChanged: if (!activeFocus) s.filterKeywords = text
                    EnterKey.onClicked: { s.filterKeywords = text; focus = false }
                }
                TextField {
                    width: parent.width
                    label: qsTr("Fold comments containing (comma-separated)")
                    placeholderText: label
                    text: s.filterCommentKeywords
                    onActiveFocusChanged: if (!activeFocus) s.filterCommentKeywords = text
                    EnterKey.onClicked: { s.filterCommentKeywords = text; focus = false }
                }
                TextField {
                    width: parent.width
                    label: qsTr("Hide communities in front feeds (name or name@host)")
                    placeholderText: label
                    text: s.filterCommunities
                    inputMethodHints: Qt.ImhNoAutoUppercase
                    onActiveFocusChanged: if (!activeFocus) s.filterCommunities = text
                    EnterKey.onClicked: { s.filterCommunities = text; focus = false }
                }

            }
            Column {
                width: parent.width
                visible: page.section === "notify"
                SectionHeader { text: qsTr("Notifications") }
                TextSwitch {
                    text: qsTr("Notifications on the phone")
                    description: qsTr("For all your accounts: everything new in the inbox, and reports and registrations if you moderate. Checked while the app is running.")
                    checked: s.notifications
                    onClicked: s.notifications = checked
                }
                TextSwitch {
                    text: qsTr("Also when Threadfish is closed")
                    description: qsTr("A short check in the background, every 15 minutes or at the interval below if that is longer. Uses a little battery.")
                    enabled: s.notifications
                    checked: s.notifyClosed
                    onClicked: s.notifyClosed = checked
                }
                Slider {
                    width: parent.width
                    minimumValue: 5
                    maximumValue: 60
                    stepSize: 5
                    value: s.pollMinutes
                    label: qsTr("Check interval")
                    valueText: qsTr("%1 min").arg(value)
                    onReleased: s.pollMinutes = value
                }

                ButtonLayout {
                    Button {
                        text: qsTr("Run setup again")
                        onClicked: pageStack.push(Qt.resolvedUrl("SetupPage.qml"), { firstRun: false })
                    }
                }

            }
            Column {
                width: parent.width
                visible: page.section === "security"
                SectionHeader { text: qsTr("Security") }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                    text: api.tokenStorage === "locked" ? qsTr("Logins saved by an older version are still locked by Sailfish OS. Unlock them once, from then on Threadfish keeps them itself.")
                        : qsTr("Logins are stored encrypted, in Threadfish's own space on this phone.")
                }
                ButtonLayout {
                    Button {
                        visible: api.tokenStorage === "locked"
                        text: qsTr("Unlock now")
                        onClicked: api.unlockTokens(true)
                    }
                }

            }
            Column {
                width: parent.width
                visible: page.section === "security"
                SectionHeader { text: qsTr("Backup") }
                ButtonLayout {
                    Button {
                        text: qsTr("Export settings")
                        onClicked: {
                            var path = api.exportSettings(app.exportableSettings())
                            app.notify(path ? qsTr("Saved to %1").arg(path) : qsTr("Could not write the file"))
                        }
                    }
                    Button {
                        text: qsTr("Import settings")
                        onClicked: pageStack.push(importPicker)
                    }
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    text: qsTr("App settings, favourites, filters and per-community sorts, as a file in Documents/Threadfish. Accounts and logins are not included.")
                }

            }
        }
        VerticalScrollDecorator {}
    }
}
