import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

Page {
    id: page
    property var community
    property var moderators: []
    // bindings read through c so a missing community never breaks the page
    readonly property var c: community || U.EMPTY_COMMUNITY

    Component.onCompleted: if (community) api.getCommunity("" + community.id, function(err, c) {
        if (err) { app.fail(err); return }
        community = c
        moderators = c.moderators || []
    })

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                visible: !!page.c.id && api.isAdmin && !!api.modCaps.purge
                text: qsTr("Purge community")
                onClicked: app.purge("community", page.c.id, page.c.qualifiedName, function() { app.closePage(page) })
            }
            MenuItem {
                visible: !!page.c.id && api.canModerate(page.c.id)
                text: qsTr("Reports")
                onClicked: pageStack.push(Qt.resolvedUrl("ReportsPage.qml"), { communityId: page.c.id, communityName: page.c.qualifiedName })
            }
            MenuItem {
                visible: !!page.c.id
                text: qsTr("Mod log")
                onClicked: pageStack.push(Qt.resolvedUrl("ModlogPage.qml"), { communityId: page.c.id, communityName: page.c.qualifiedName })
            }
            MenuItem {
                visible: api.loggedIn && page.c.instanceId > 0 && U.hostOf(page.c.actorId) !== U.hostOf(api.baseUrl)
                text: qsTr("Block instance %1").arg(U.hostOf(page.c.actorId))
                onClicked: app.blockInstance(page.c.instanceId, U.hostOf(page.c.actorId))
            }
            MenuItem {
                text: qsTr("Open in browser")
                onClicked: app.openExternal(page.c.actorId)
            }
            MenuItem {
                text: qsTr("Copy handle")
                onClicked: { Clipboard.text = "!" + page.c.qualifiedName; app.notify(qsTr("Copied")) }
            }
            MenuItem {
                visible: api.loggedIn
                text: page.c.blocked ? qsTr("Unblock community") : qsTr("Block community")
                onClicked: api.blockCommunity(community.id, !page.c.blocked, function(err) {
                    if (err) { app.fail(err); return }
                    var c = community; c.blocked = !c.blocked; community = null; community = c
                    app.notify(c.blocked ? qsTr("Blocked") : qsTr("Unblocked"))
                })
            }
            MenuItem {
                visible: !!page.c.id && app.canNotify("community")
                text: app.notifyLabel("community", page.c)
                onClicked: app.toggleNotify("community", page.c, function() { var c = community; community = null; community = c })
            }
            MenuItem {
                visible: api.loggedIn
                text: page.c.subscribed === "NotSubscribed" ? qsTr("Subscribe") : qsTr("Unsubscribe")
                onClicked: api.followCommunity(community.id, community.subscribed === "NotSubscribed", function(err, c) {
                    if (err) { app.fail(err); return }
                    var m = community; m.subscribed = c.subscribed; community = null; community = m
                })
            }
        }

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader { title: page.c.title; description: page.c.qualifiedName }

            Image {
                visible: !!page.c.banner
                width: parent.width
                height: !!page.c.banner ? width / 3 : 0
                source: app.imgUrl(page.c.banner || "", "full")
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: width
                clip: true
            }

            Row {
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingLarge
                Avatar { always: true; source: page.c.icon; fallback: page.c.name; size: Theme.iconSizeLarge }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Label { text: qsTr("%1 subscribers").arg(U.count(page.c.subscribers)); color: Theme.highlightColor }
                    Label { text: qsTr("%1 posts · %2 comments").arg(U.count(page.c.posts)).arg(U.count(page.c.comments)); font.pixelSize: Theme.fontSizeSmall }
                    Label {
                        visible: page.c.activeMonthly > 0
                        text: qsTr("%1 active this month").arg(U.count(page.c.activeMonthly))
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                    }
                }
            }

            Flow {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                spacing: Theme.paddingSmall
                Tag { visible: page.c.nsfw; text: "NSFW"; warning: true }
                Tag { visible: page.c.postingRestricted; text: qsTr("mods-only posting") }
                Tag { visible: page.c.blocked; text: qsTr("blocked"); warning: true }
                Tag { visible: page.c.subscribed === "Subscribed"; text: qsTr("subscribed"); highlight: true }
                Tag { visible: api.canModerate(page.c.id); text: qsTr("you moderate"); highlight: true }
            }

            SectionHeader { text: qsTr("About"); visible: !!page.c.description }
            MarkdownView {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                text: page.c.description || ""
            }

            SectionHeader { text: qsTr("Moderators"); visible: page.moderators.length > 0 }
            Repeater {
                model: page.moderators
                delegate: BackgroundItem {
                    height: Theme.itemSizeSmall
                    onClicked: app.openPerson(modelData)
                    Avatar {
                        id: mav
                        x: Theme.horizontalPageMargin
                        size: Theme.iconSizeSmallPlus
                        anchors.verticalCenter: parent.verticalCenter
                        source: modelData.avatar
                        fallback: modelData.name
                    }
                    Label {
                        anchors { left: mav.right; leftMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                        text: modelData.qualifiedName
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }
        }
        VerticalScrollDecorator {}
    }
}
