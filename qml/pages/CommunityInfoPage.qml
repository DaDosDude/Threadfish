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

    function reload() {
        if (community) api.getCommunity("" + community.id, function(err, c) {
            if (err) { app.fail(err); return }
            community = c
            moderators = c.moderators || []
        })
    }
    Component.onCompleted: reload()
    readonly property bool canMod: !!c.id && (api.canModerate(c.id) || api.isAdmin)

    // moderators: add by name, remove, make top moderator (Lemmy: transfer)
    function addModerator() {
        app.askReason(qsTr("Add moderator"), qsTr("Name, e.g. alice or alice@lemmy.world"), true, function(name) {
            name = name.trim().replace(/^@/, "")
            api.getPerson(name, function(err, person) {
                if (err || !person || !person.id) { app.fail(err || qsTr("Nobody found by that name")); return }
                setModerator(person, true)
            })
        })
    }
    function setModerator(person, added) {
        api.pf("community_mod", { community_id: c.id, person_id: person.id, added: added }, function(err) {
            if (err) { app.fail(err); return }
            app.notify(added ? qsTr("%1 is now a moderator").arg(person.name) : qsTr("%1 is no longer a moderator").arg(person.name))
            api.refreshSite()
            reload()
        })
    }
    function transferTo(person) {
        api.pf("community_transfer", { community_id: c.id, person_id: person.id }, function(err) {
            if (err) { app.fail(err); return }
            app.notify(qsTr("%1 is now the top moderator").arg(person.name))
            reload()
        })
    }
    // admins: remove or hide the whole community (a reason for the mod log)
    function setRemoved(removed) {
        app.askReason(removed ? qsTr("Remove community") : qsTr("Restore community"), qsTr("Reason"), false, function(reason) {
            api.pf("community_remove", { community_id: c.id, removed: removed, reason: reason }, function(err) {
                if (err) { app.fail(err); return }
                app.notify(removed ? qsTr("Community removed") : qsTr("Community restored"))
                reload()
            })
        })
    }
    function setHidden(hidden) {
        app.askReason(hidden ? qsTr("Hide community") : qsTr("Show community again"), qsTr("Reason"), false, function(reason) {
            api.pf("community_hide", { community_id: c.id, hidden: hidden, reason: reason }, function(err) {
                if (err) { app.fail(err); return }
                app.notify(hidden ? qsTr("Community hidden from All") : qsTr("Community shown in All again"))
                reload()
            })
        })
    }

    SilicaFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                visible: !!page.c.id && api.isAdmin && api.pfAvailable("community_hide")
                text: page.c.hidden ? qsTr("Show community in All again") : qsTr("Hide community from All")
                onClicked: page.setHidden(!page.c.hidden)
            }
            MenuItem {
                visible: !!page.c.id && api.isAdmin && api.pfAvailable("community_remove")
                text: page.c.removed ? qsTr("Restore community") : qsTr("Remove community")
                onClicked: page.setRemoved(!page.c.removed)
            }
            MenuItem {
                visible: !!page.c.id && api.isAdmin && !!api.modCaps.purge
                text: qsTr("Purge community")
                onClicked: app.purge("community", page.c.id, page.c.qualifiedName, function() { app.closePage(page) })
            }
            MenuItem {
                visible: page.canMod && api.pfAvailable("community_mod")
                text: qsTr("Add moderator")
                onClicked: page.addModerator()
            }
            MenuItem {
                visible: page.canMod && api.pfAvailable("community_bans")
                text: qsTr("Banned people")
                onClicked: pageStack.push(Qt.resolvedUrl("CommunityBansPage.qml"), { community: page.c })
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
                Tag { visible: !!page.c.removed; text: qsTr("removed"); warning: true }
                Tag { visible: !!page.c.hidden; text: qsTr("hidden from All"); warning: true }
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
                delegate: ListItem {
                    id: modRow
                    contentHeight: Theme.itemSizeSmall
                    onClicked: app.openPerson(modelData)
                    menu: page.canMod && api.pfAvailable("community_mod") ? modMenu : null
                    Component { id: modMenu; ContextMenu {
                        MenuItem {
                            visible: index > 0 && api.pfAvailable("community_transfer")
                            text: qsTr("Make top moderator")
                            onClicked: page.transferTo(modelData)
                        }
                        MenuItem {
                            text: qsTr("Remove as moderator")
                            onClicked: { var who = modelData; modRow.remorseDelete(function() { page.setModerator(who, false) }) }
                        }
                    } }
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
