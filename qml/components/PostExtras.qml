import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

// PieFed post extras under the post text: flair, poll (results and voting),
// event details and emoji reactions (galleries: GalleryView). Each part only shows
// when the post carries it, so older PieFed servers and Lemmy show nothing here.
Column {
    id: root
    property var post
    signal postUpdated(var post)            // after a poll vote: the server's new copy
    spacing: Theme.paddingMedium

    readonly property var poll: post && post.poll ? post.poll : null
    readonly property var ev: post && post.event ? post.event : null
    readonly property var flair: post && post.flair ? post.flair : []
    readonly property var reactions: post && post.reactions ? post.reactions : []

    // ---- flair
    Flow {
        visible: root.flair.length > 0
        width: parent.width
        spacing: Theme.paddingSmall
        Repeater {
            model: root.flair
            Rectangle {
                width: flairLabel.width + 2 * Theme.paddingSmall
                height: flairLabel.height + Theme.paddingSmall / 2
                radius: Theme.paddingSmall / 2
                color: modelData.backgroundColor || "transparent"
                border.width: modelData.backgroundColor ? 0 : 1
                border.color: Theme.secondaryColor
                EmojiLabel {
                    id: flairLabel
                    anchors.centerIn: parent
                    plain: modelData.title
                    font.pixelSize: Theme.fontSizeTiny
                    color: modelData.textColor || Theme.secondaryColor
                }
            }
        }
    }

    // ---- poll
    Rectangle {
        id: pollBox
        visible: !!root.poll
        width: parent.width
        height: pollCol.height + 2 * Theme.paddingSmall
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.08)
        border.width: 1
        border.color: Theme.rgba(Theme.secondaryColor, 0.35)

        readonly property bool ended: !!root.poll && root.poll.endMs > 0 && root.poll.endMs < Date.now()
        readonly property bool voted: !!root.poll && root.poll.myVotes.length > 0
        readonly property bool canVote: api.loggedIn && !ended && !voted
        readonly property bool showResults: !canVote
        property var picked: []             // multiple-choice selection before "Vote"
        property bool sending: false

        function isPicked(id) { return picked.indexOf(id) >= 0 }
        function toggle(id) {
            var p = picked.slice(0), i = p.indexOf(id)
            if (i >= 0) p.splice(i, 1); else p.push(id)
            picked = p
        }
        function vote(ids) {
            if (!ids.length || sending) return
            sending = true
            api.pf("poll_vote", { post_id: root.post.id, choice_id: ids }, function(err, r) {
                pollBox.sending = false
                if (err) { app.fail(err); return }
                if (r && r.post) root.postUpdated(r.post)
                pollBox.picked = []
            })
        }

        Column {
            id: pollCol
            x: Theme.paddingMedium
            y: Theme.paddingSmall
            width: parent.width - 2 * x
            spacing: Theme.paddingSmall

            Label {
                width: parent.width
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: !root.poll ? "" : qsTr("Poll") + (root.poll.multiple ? " · " + qsTr("pick any") : "")
                      + " · " + qsTr("%n vote(s)", "", root.poll.total)
                      + (root.poll.endMs > 0 ? " · " + (pollBox.ended ? qsTr("ended") : qsTr("ends %1").arg(U.date(root.poll.endMs))) : "")
            }
            Repeater {
                model: root.poll ? root.poll.choices : []
                BackgroundItem {
                    id: choice
                    readonly property bool mine: root.poll.myVotes.indexOf(modelData.id) >= 0
                    readonly property real share: root.poll.total > 0 ? modelData.votes / root.poll.total : 0
                    width: parent.width
                    height: Math.max(Theme.itemSizeExtraSmall * 0.8, choiceText.height + Theme.paddingMedium)
                    enabled: pollBox.canVote && !pollBox.sending
                    highlighted: down || pollBox.isPicked(modelData.id)
                    onClicked: root.poll.multiple ? pollBox.toggle(modelData.id) : pollBox.vote([modelData.id])
                    Rectangle {                              // result bar
                        visible: pollBox.showResults
                        height: parent.height
                        width: parent.width * choice.share
                        radius: Theme.paddingSmall / 2
                        color: Theme.rgba(choice.mine ? Theme.highlightColor : Theme.secondaryColor, 0.25)
                    }
                    EmojiLabel {
                        id: choiceText
                        x: Theme.paddingSmall
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - pct.width - Theme.paddingMedium
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontSizeSmall
                        color: choice.mine || choice.highlighted ? Theme.highlightColor : Theme.primaryColor
                        plain: (choice.mine ? "✓ " : (pollBox.isPicked(modelData.id) ? "✓ " : ""))
                              + modelData.text
                    }
                    Label {
                        id: pct
                        visible: pollBox.showResults
                        anchors { right: parent.right; rightMargin: Theme.paddingSmall; verticalCenter: parent.verticalCenter }
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        text: Math.round(choice.share * 100) + "%"
                    }
                }
            }
            Button {
                visible: !!root.poll && root.poll.multiple && pollBox.canVote
                anchors.horizontalCenter: parent.horizontalCenter
                enabled: pollBox.picked.length > 0 && !pollBox.sending
                text: qsTr("Vote")
                onClicked: pollBox.vote(pollBox.picked)
            }
            Label {
                visible: !api.loggedIn && !!root.poll
                width: parent.width
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: qsTr("Log in to vote")
            }
        }
    }

    // ---- event
    Rectangle {
        visible: !!root.ev
        width: parent.width
        height: evCol.height + 2 * Theme.paddingSmall
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.08)
        border.width: 1
        border.color: Theme.rgba(Theme.secondaryColor, 0.35)
        Column {
            id: evCol
            x: Theme.paddingMedium
            y: Theme.paddingSmall
            width: parent.width - 2 * x
            spacing: Theme.paddingSmall / 2
            EventLine {
                emoji: "📅"
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.highlightColor
                text: !root.ev ? "" : (root.ev.startMs ? new Date(root.ev.startMs).toLocaleString(Qt.locale(), Locale.ShortFormat) : "")
                      + (root.ev.endMs ? " – " + new Date(root.ev.endMs).toLocaleString(Qt.locale(), Locale.ShortFormat) : "")
                      + (root.ev.timezone ? " (" + root.ev.timezone + ")" : "")
            }
            EventLine {
                visible: !!root.ev && (!!root.ev.location || root.ev.online)
                emoji: root.ev && root.ev.online ? "🌐" : "📍"
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                text: !root.ev ? "" : root.ev.online ? qsTr("Online") : root.ev.location
            }
            EventLine {
                emoji: "👥"
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                text: !root.ev ? "" : qsTr("Attending: %1").arg(root.ev.participants) + (root.ev.maxAttendees > 0 ? " / " + root.ev.maxAttendees : "")
                      + (root.ev.full ? " · " + qsTr("full") : "") + (root.ev.fee ? " · " + root.ev.fee : "")
            }
            Row {
                spacing: Theme.paddingMedium
                Button {
                    visible: !!root.ev && !!root.ev.onlineLink
                    text: qsTr("Online link")
                    onClicked: app.openExternal(root.ev.onlineLink)
                }
                Button {
                    visible: !!root.ev && !!(root.ev.joinUrl || root.ev.ticketsUrl)
                    text: root.ev && root.ev.ticketsUrl ? qsTr("Tickets") : qsTr("Join")
                    onClicked: app.openExternal(root.ev.ticketsUrl || root.ev.joinUrl)
                }
            }
        }
    }

    // ---- emoji reactions (read only: PieFed's API has no way to add one)
    Flow {
        visible: root.reactions.length > 0
        width: parent.width
        spacing: Theme.paddingMedium
        Repeater {
            model: root.reactions
            Row {
                spacing: Theme.paddingSmall / 2
                Image {
                    visible: !!modelData.url
                    width: Theme.iconSizeSmall; height: width
                    source: modelData.url || ""
                    sourceSize.width: width
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    visible: !modelData.url
                    text: modelData.token
                    font.pixelSize: Theme.fontSizeSmall
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.count
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                }
            }
        }
    }
}
