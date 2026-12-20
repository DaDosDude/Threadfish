import QtQuick 2.0
import Sailfish.Silica 1.0
import "Utils.js" as U

IconButton {
    property bool up: true
    property bool active: false
    property color idleColor: Theme.primaryColor
    width: Theme.iconSizeMedium
    height: Theme.iconSizeMedium
    icon.source: up ? "image://theme/icon-m-up" : "image://theme/icon-m-down"
    icon.width: Theme.iconSizeSmallPlus
    icon.height: Theme.iconSizeSmallPlus
    icon.color: active ? U.actionColor(up ? "upvote" : "downvote", Theme) : idleColor
    enabled: api.loggedIn
}
