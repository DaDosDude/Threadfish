import QtQuick 2.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Utils.js" as U

// Admins: sign-up applications waiting for approval.
Page {
    id: page
    property bool pendingOnly: true
    property var items: []
    property string nextPage: ""
    property bool loading: false
    property bool exhausted: false
    property string failure: ""       // why the list could not be read

    function reload() { model.clear(); items = []; nextPage = ""; exhausted = false; failure = ""; loading = false; loadGen++; loadMore() }
    property int loadGen: 0      // replies for an earlier reload are dropped
    function loadMore() {
        if (loading || exhausted) return
        loading = true
        var gen = loadGen
        api.getRegistrations(nextPage, pendingOnly, function(err, r) {
            if (gen !== loadGen) return
            loading = false
            if (err) { failure = U.error(err); exhausted = true; console.warn("Threadfish: list of applications: " + err); return }
            for (var i = 0; i < r.items.length; i++) {
                items.push(r.items[i])
                model.append({ i: items.length - 1, rev: 0 })
            }
            nextPage = r.nextPage
            exhausted = r.items.length === 0 || !r.nextPage
        })
    }
    function rowOf(a) {
        for (var r = 0; r < model.count; r++) if (items[model.get(r).i] === a) return r
        return -1
    }
    function decide(a, approve, reason) {
        api.approveRegistration(a.id, a.personId, approve, reason || "", function(err) {
            if (err) { app.fail(err); console.warn("Threadfish: application " + (approve ? "approve: " : "deny: ") + err); return }
            a.status = approve ? "approved" : "denied"
            a.denyReason = reason || ""
            app.notify(approve ? qsTr("%1 approved").arg(a.name) : qsTr("%1 denied").arg(a.name))
            var r = rowOf(a)
            if (r < 0) return
            if (page.pendingOnly) model.remove(r)
            else model.setProperty(r, "rev", model.get(r).rev + 1)
        })
    }
    function deny(a) {
        if (!api.modCaps.denyReason) { decide(a, false, ""); return }
        app.askReason(qsTr("Deny %1").arg(a.name), qsTr("Reason (sent to the applicant)"), false, function(reason) {
            decide(a, false, reason)
        })
    }

    Component.onCompleted: reload()
    ListModel { id: model }

    SilicaListView {
        id: list
        anchors.fill: parent
        model: model

        header: PageHeader { title: qsTr("Applications"); description: page.pendingOnly ? qsTr("Waiting for review") : qsTr("All") }

        PullDownMenu {
            busy: page.loading
            MenuItem {
                text: qsTr("Open on the website")
                onClicked: app.openExternal(api.baseUrl + (api.software === "piefed" ? "/admin/approve_registrations" : "/registration_applications"))
            }
            MenuItem {
                text: page.pendingOnly ? qsTr("Show all") : qsTr("Show waiting only")
                onClicked: { page.pendingOnly = !page.pendingOnly; page.reload() }
            }
            MenuItem { text: qsTr("Refresh"); onClicked: { page.reload(); api.refreshUnread() } }
        }

        delegate: ListItem {
            id: row
            readonly property var a: (model.rev, page.items[model.i]) || null
            readonly property bool ok: !!a
            contentHeight: col.height + 2 * Theme.paddingMedium

            Column {
                id: col
                x: Theme.horizontalPageMargin
                y: Theme.paddingMedium
                width: parent.width - 2 * x
                spacing: Theme.paddingSmall / 2
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    color: Theme.highlightColor
                    text: row.ok ? row.a.name : ""
                }
                Label {
                    width: parent.width
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryHighlightColor
                    text: row.ok ? [U.ago(row.a.publishedMs), row.a.email].filter(function(x) { return !!x }).join(" · ") : ""
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    text: row.ok ? (row.a.answer || qsTr("(no answer)")) : ""
                }
                Flow {
                    width: parent.width
                    spacing: Theme.paddingSmall
                    visible: row.ok && row.a.status !== "pending"
                    Tag {
                        text: row.ok && row.a.status === "approved" ? qsTr("approved") : qsTr("denied")
                        warning: row.ok && row.a.status === "denied"
                    }
                    Label {
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        text: row.ok ? (row.a.admin ? qsTr("by %1").arg(row.a.admin.name) : "")
                                       + (row.a.denyReason ? " · " + row.a.denyReason : "") : ""
                    }
                }
                Row {
                    visible: row.ok && row.a.status === "pending"
                    spacing: Theme.paddingMedium
                    Button {
                        text: qsTr("Approve")
                        preferredWidth: Theme.buttonWidthSmall
                        onClicked: page.decide(row.a, true, "")
                    }
                    Button {
                        text: qsTr("Deny")
                        preferredWidth: Theme.buttonWidthSmall
                        onClicked: page.deny(row.a)
                    }
                }
            }
            onClicked: if (ok && a.personId) app.openPerson(a.person)
            menu: Component { ContextMenu {
                MenuItem { visible: row.ok && row.a.status !== "approved"; text: qsTr("Approve"); onClicked: page.decide(row.a, true, "") }
                MenuItem { visible: row.ok && row.a.status === "pending"; text: qsTr("Deny"); onClicked: page.deny(row.a) }
                MenuItem { text: qsTr("View profile"); onClicked: app.openPerson(row.a.person) }
            } }
        }

        onAtYEndChanged: if (atYEnd && count > 0) page.loadMore()
        // Fetch the next page while 1.5 screens are still left to read.
        onContentYChanged: if (count > 0 && contentHeight - contentY - height < height * 1.5) page.loadMore()
        ViewPlaceholder {
            enabled: list.count === 0 && !page.loading
            text: page.failure ? qsTr("Could not read the applications") : page.pendingOnly ? qsTr("No applications waiting") : qsTr("No applications")
            hintText: page.failure ? page.failure + "\n" + qsTr("Pull down to open them on the website") : ""
        }
        BusyIndicator { anchors.centerIn: parent; running: page.loading && list.count === 0; size: BusyIndicatorSize.Large }
        VerticalScrollDecorator {}
    }
}
