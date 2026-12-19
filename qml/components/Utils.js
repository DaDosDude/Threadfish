.pragma library

function ago(ms) {
    if (!ms) return ""
    var s = Math.max(0, Math.floor((Date.now() - ms) / 1000))
    if (s < 60) return s + "s"
    var m = Math.floor(s / 60)
    if (m < 60) return m + "m"
    var h = Math.floor(m / 60)
    if (h < 24) return h + "h"
    var d = Math.floor(h / 24)
    if (d < 30) return d + "d"
    var mo = Math.floor(d / 30)
    if (mo < 12) return mo + "mo"
    return Math.floor(d / 365) + "y"
}

function date(ms) {
    if (!ms) return ""
    return new Date(ms).toLocaleDateString()
}

function count(n) {
    n = n || 0
    if (Math.abs(n) >= 10000) return Math.round(n / 1000) + "k"
    if (Math.abs(n) >= 1000) return (n / 1000).toFixed(1) + "k"
    return "" + n
}

// API error codes -> readable text.
function error(code) {
    var map = {
        "incorrect_login": "Wrong username or password",
        "missing_totp_token": "2FA code required",
        "incorrect_totp_token": "Wrong 2FA code",
        "email_not_verified": "Email address not verified yet",
        "registration_pending": "Registration still awaiting approval",
        "not_logged_in": "Not logged in",
        "unknown_instance": "Could not detect Lemmy or PieFed on that host",
        "invalid_instance": "Invalid instance address",
        "no_instance": "No instance selected",
        "not_supported": "Not available on this server",
        "rate_limit_error": "Rate limited — try again shortly",
        "timeout": "The server took too long to answer",
        "couldnt_find_object": "Not found on this instance",
        "couldnt_find_post": "Post not found",
        "couldnt_find_community": "Community not found on this instance",
        "couldnt_find_person": "User not found on this instance",
        "not_a_moderator": "You are not a moderator here",
        "locked": "This thread is locked",
        "banned_from_community": "You are banned from this community",
        "cannot_read_file": "Could not read the image file",
        "cannot_write_file": "Could not save the image",
        "upload_failed": "Upload failed",
        "too_large": "File too large"
    }
    if (map[code]) return map[code]
    if (code && code.indexOf("unsupported_software") === 0)
        return "Unsupported server software (" + code.split(": ")[1] + ")"
    if (code && code.indexOf("http_") === 0)
        return "Server error (" + code.substr(5) + ")"
    return code
}

function rescore(score, oldVote, newVote) {
    return score - oldVote + newVote
}

function prettySort(s) {
    return (s || "").replace(/([a-z])([A-Z])/g, "$1 $2")
}

function isImage(url) {
    return /\.(jpe?g|png|gif|webp|avif|heic|heif|jxl|bmp|tiff?|svg|ico)(\?.*)?$/i.test(url || "")
        || /\/pictrs\/image\/[^/?#]+(\?.*)?$/i.test(url || "")
        || /\/api\/v\d\/image(_|\/)proxy\?/i.test(url || "")      // Lemmy's proxy: the real address is in the query
}

// The server knows better than the address: many pictures have no ".jpg" in it.
function isImagePost(p) {
    return !!p && (p.kind === "image" || (!p.kind && isImage(p.url)))
}

function isVideo(url) {
    return /\.(mp4|webm|mov|m4v|gifv)(\?.*)?$/i.test(url || "")
}

// imgur's .gifv is an HTML page around an .mp4
function videoSrc(url) {
    return (url || "").replace(/\.gifv(\?.*)?$/i, ".mp4")
}

// Server-side downscaling where the image host supports it:
// pict-rs (Lemmy 0.19) ?thumbnail=, Lemmy 1.x ?max_size=. Animated GIFs and
// other hosts are left alone.
// Formats the device has no decoder for (WebP and TIFF are built into the
// app, see src/webpplugin.cpp). Lemmy's pict-rs converts these to JPEG.
var NO_DECODER = /\.(avif|heic|heif|jxl)$/i

// Image URL scaled to px wide by the server where it can (Lemmy's pict-rs),
// and converted to JPEG when the device can't decode the original.
// px 0 = full size. Other hosts get the URL unchanged.
function thumb(url, px) {
    if (!url) return ""
    // Lemmy's image proxy doesn't convert (it redirects to the original), so for a
    // format the device can't decode ask the Lemmy server that has the picture.
    var proxied = /\/api\/v\d\/image[_\/]proxy\?(?:.*&)?url=([^&]+)/i.exec(url)
    if (proxied) {
        var real = ""
        try { real = decodeURIComponent(proxied[1]) } catch (e) { }
        // Some servers (lemmy.zip) answer with AVIF, whatever the original is. Asked for a
        // format they give that, scaled too. GIFs are left alone; WebP keeps transparency.
        if (!NO_DECODER.test(real) && !/\.gif$/i.test(real) && !/[?&](format|file_type)=/.test(url)) {
            var v4 = /\/api\/v4\//.test(url)
            return url + (px > 0 ? (v4 ? "&max_size=" : "&thumbnail=") + Math.round(px) : "") + (v4 ? "&file_type=webp" : "&format=webp")
        }
        if (!NO_DECODER.test(real) || !/^https?:\/\/[^\/]+\/(pictrs\/image|api\/v4\/image)\/[^\/?#]+$/i.test(real)) return url
        url = real
    }
    if (url.indexOf("?") >= 0) return url
    var size = px > 0 && !/\.gif$/i.test(url) ? Math.round(px) : 0
    var jpg = NO_DECODER.test(url)
    var q = []
    if (/\/pictrs\/image\/[^\/]+$/i.test(url)) {           // Lemmy 0.19
        if (size) q.push("thumbnail=" + size)
        if (jpg) q.push("format=jpg")
    } else if (/\/api\/v4\/image\/[^\/]+$/i.test(url)) {   // Lemmy 1.x
        if (size) q.push("max_size=" + size)
        if (jpg) q.push("file_type=jpg")
    }
    return q.length ? url + "?" + q.join("&") : url
}

// 83000 -> "1:23"
function clock(ms) {
    var s = Math.max(0, Math.floor((ms || 0) / 1000)), m = Math.floor(s / 60), h = Math.floor(m / 60)
    s = s % 60
    var ss = (s < 10 ? "0" : "") + s
    if (h > 0) { m = m % 60; return h + ":" + (m < 10 ? "0" : "") + m + ":" + ss }
    return m + ":" + ss
}

function hostOf(url) {
    var m = /^[a-z]+:\/\/([^\/:?#]+)/i.exec(url || "")
    return m ? m[1].toLowerCase() : ""
}

// Classify a link for in-app routing. Covers Lemmy and PieFed URL shapes:
//   /post/123  /comment/456  /post/123/comment/456  /post/123#comment_456
//   /c/name  /c/name@host  /u/name  /u/name@host  !name@host  @name@host
function parseLink(url) {
    var r = { type: "external", url: url, host: hostOf(url) }
    if (!url) return r
    var m
    if ((m = /^!([A-Za-z0-9_]+)@([A-Za-z0-9.-]+)$/.exec(url)))
        return { type: "community", name: m[1] + "@" + m[2], host: m[2], url: url }
    if ((m = /^@([A-Za-z0-9_]+)@([A-Za-z0-9.-]+)$/.exec(url)))
        return { type: "user", name: m[1] + "@" + m[2], host: m[2], url: url }
    if (!/^https?:\/\//i.test(url)) return r
    if (isImage(url)) { r.type = "image"; return r }
    var path = url.replace(/^[a-z]+:\/\/[^\/]+/i, "")
    // PieFed's current post address: /c/<community>@<host>/p/<id>/<title>
    var post = "^\\/(?:post|c\\/[^\\/]+\\/p)\\/"
    if ((m = /^\/post\/\d+\/comment\/(\d+)/.exec(path)) || (m = /^\/comment\/(\d+)/.exec(path))
            || (m = new RegExp(post + "\\d+[^#]*#comment_(\\d+)").exec(path)))
        return { type: "comment", id: parseInt(m[1]), host: r.host, url: url }
    if ((m = new RegExp(post + "(\\d+)").exec(path)))
        return { type: "post", id: parseInt(m[1]), host: r.host, url: url }
    if ((m = /^\/c\/([A-Za-z0-9_]+)(@([A-Za-z0-9.-]+))?\/?$/.exec(path)))
        return { type: "community", name: m[1] + "@" + (m[3] || r.host), host: r.host, url: url }
    if ((m = /^\/u\/([A-Za-z0-9_]+)(@([A-Za-z0-9.-]+))?\/?$/.exec(path)))
        return { type: "user", name: m[1] + "@" + (m[3] || r.host), host: r.host, url: url }
    return r
}

// Strip "@host" when it is the current instance, so lookups use local names.
function localName(qualified, instance) {
    var i = (qualified || "").indexOf("@")
    if (i < 0) return qualified
    return qualified.substr(i + 1).toLowerCase() === (instance || "").toLowerCase() ? qualified.substr(0, i) : qualified
}

function inboxWho(n) { return n.kind === "message" ? n.message.creator : n.kind === "activity" ? n.creator : n.comment.creator }
function inboxBody(n) { return n.kind === "message" ? n.message.body : n.kind === "activity" ? n.body : n.comment.body }
// "post title · community" a notification is about
function inboxContext(n) {
    var c = n.comment, title = c && c.post.title ? c.post.title : n.post ? n.post.title : ""
    var com = c && c.community.name ? c.community : n.community
    return [title, com && com.name ? com.qualifiedName : ""].filter(function(s) { return s }).join(" · ")
}
function inboxTitle(item) {
    if (item.kind === "message") return item.message.creator.qualifiedName
    if (item.kind === "activity") {             // PieFed's notification types
        var who = item.creator.qualifiedName
        return item.type === 3 ? who + " commented on a post" : item.type === 4 ? who + " replied"
             : item.type === 6 ? who + " mentioned you" : item.type === 1 ? "New post in " + item.community.qualifiedName
             : item.type === 2 ? "New post in a topic" : item.type === 5 ? "New post in a feed" : who + " posted"
    }
    var c = item.comment
    return c.creator.qualifiedName + (item.kind === "mention" ? " mentioned you" : " replied")
}

// Placeholders so delegate bindings stay valid while a view tears down.
var EMPTY_PERSON = { id: 0, name: "", displayName: "", qualifiedName: "", avatar: "", actorId: "" }
var EMPTY_COMMUNITY = { id: 0, name: "", title: "", qualifiedName: "", icon: "", subscribed: "NotSubscribed" }
var EMPTY_POST = { id: 0, title: "", body: "", url: "", thumbnail: "", score: 0, myVote: 0, comments: 0,
                   nsfw: false, featured: false, locked: false, saved: false, deleted: false, removed: false, read: false,
                   unreadComments: 0,
                   publishedMs: 0, updatedMs: 0, creatorId: 0, creator: EMPTY_PERSON, community: EMPTY_COMMUNITY }
var EMPTY_COMMENT = { id: 0, body: "", path: "0", depth: 0, score: 0, myVote: 0, childCount: 0, publishedMs: 0,
                      updatedMs: 0, creatorId: 0, creator: EMPTY_PERSON, community: EMPTY_COMMUNITY,
                      post: { id: 0, title: "" } }

// ---- swipe / quick actions ----
var POST_ACTIONS = ["none", "upvote", "downvote", "save", "hide", "read", "reply", "send", "share", "crosspost", "open", "community", "user"]
var COMMENT_ACTIONS = ["none", "upvote", "downvote", "save", "reply", "collapse", "send", "share", "user"]

function actionLabel(a) {
    return ({ none: "None", upvote: "Upvote", downvote: "Downvote", save: "Save", hide: "Hide",
              read: "Read / unread", reply: "Reply", share: "Copy link", send: "Share", crosspost: "Crosspost", open: "Open link",
              community: "Go to community", user: "View user", collapse: "Collapse" })[a] || a
}

function actionIcon(a) {
    return ({ upvote: "image://theme/icon-m-up", downvote: "image://theme/icon-m-down",
              save: "image://theme/icon-m-favorite", hide: "image://theme/icon-m-dismiss",
              read: "image://theme/icon-m-acknowledge", reply: "image://theme/icon-m-message",
              share: "image://theme/icon-m-clipboard", send: "image://theme/icon-m-share",
              crosspost: "image://theme/icon-m-repeat", open: "image://theme/icon-m-website",
              community: "image://theme/icon-m-region", user: "image://theme/icon-m-person",
              collapse: "image://theme/icon-m-up" })[a] || ""
}

// Sync-like colours: orange up, blue down, yellow save, green reply.
function actionColor(a, Theme) {
    return ({ upvote: "#e8743b", downvote: "#4a7fd6", save: "#d9b310", hide: "#7a7a7a",
              read: "#4f9d69", reply: "#3fa37a", share: "#8a63c9", send: "#8a63c9", crosspost: "#3b8ea5", open: "#3b8ea5",
              community: "#3b8ea5", user: "#3b8ea5", collapse: "#7a7a7a" })[a] || Theme.highlightDimmerColor
}

function upvotePercent(post) {
    var up = Math.max(0, post.upvotes || 0), down = Math.max(0, post.downvotes || 0)
    return up + down > 0 ? Math.round(100 * up / (up + down)) + "%" : ""
}

// "6m* (last edited 4m)" like Sync
function timeLine(item) {
    var s = ago(item.publishedMs)
    if (item.updatedMs && item.updatedMs - item.publishedMs > 60000) s += "* (" + "edited " + ago(item.updatedMs) + ")"
    return s
}

function splitName(qualified) {
    var i = (qualified || "").indexOf("@")
    return i < 0 ? { name: qualified || "", host: "" } : { name: qualified.substr(0, i), host: qualified.substr(i) }
}

function kindIcon(kind) {
    return ({ image: "image://theme/icon-m-image", gallery: "image://theme/icon-m-image", video: "image://theme/icon-m-video",
              link: "image://theme/icon-m-link", poll: "image://theme/icon-m-levels",
              text: "image://theme/icon-m-text-input" })[kind] || "image://theme/icon-m-text-input"
}

// Client-side filters: keywords (title) and community names, comma-separated.
function filtered(post, keywords, communities) {
    var t = (post.title || "").toLowerCase()
    var ks = (keywords || "").toLowerCase().split(",")
    for (var i = 0; i < ks.length; i++) {
        var k = ks[i].trim()
        if (k && t.indexOf(k) >= 0) return true
    }
    var cs = (communities || "").toLowerCase().split(",")
    var qn = (post.community.qualifiedName || "").toLowerCase(), n = (post.community.name || "").toLowerCase()
    for (var j = 0; j < cs.length; j++) {
        var c = cs[j].trim().replace(/^!/, "")
        if (c && (c === qn || c === n)) return true
    }
    return false
}

// CommentItem menus emit the wanted vote (-1/0/1); actions toggle.
function voteActionFor(current, wanted) {
    if (wanted === 1) return "upvote"
    if (wanted === -1) return "downvote"
    return current === 1 ? "upvote" : "downvote"
}

// ---- moderation ----
// One modlog entry as a sentence, e.g. "dos removed post “Title”".
function modlogText(e) {
    var who = e.moderator ? e.moderator.name : qsTr("A moderator")
    var target = e.person ? e.person.name : ""
    var comm = e.community ? (e.community.qualifiedName || e.community.name) : ""
    var post = e.post ? "“" + e.post.title + "”" : ""
    var r = e.revert
    switch (e.kind) {
    case "mod_remove_post": return r ? qsTr("%1 restored post %2").arg(who).arg(post) : qsTr("%1 removed post %2").arg(who).arg(post)
    case "mod_lock_post": return r ? qsTr("%1 unlocked post %2").arg(who).arg(post) : qsTr("%1 locked post %2").arg(who).arg(post)
    case "mod_feature_post_community": case "admin_feature_post_site":
        return r ? qsTr("%1 unpinned post %2").arg(who).arg(post) : qsTr("%1 pinned post %2").arg(who).arg(post)
    case "mod_remove_comment": return r ? qsTr("%1 restored a comment by %2").arg(who).arg(target || "?")
                                        : qsTr("%1 removed a comment by %2").arg(who).arg(target || "?")
    case "mod_lock_comment": return r ? qsTr("%1 unlocked a comment").arg(who) : qsTr("%1 locked a comment").arg(who)
    case "admin_remove_community": return r ? qsTr("%1 restored %2").arg(who).arg(comm) : qsTr("%1 removed %2").arg(who).arg(comm)
    case "mod_ban_from_community": return r ? qsTr("%1 unbanned %2 from %3").arg(who).arg(target).arg(comm)
                                            : qsTr("%1 banned %2 from %3").arg(who).arg(target).arg(comm)
    case "admin_ban": return r ? qsTr("%1 unbanned %2 from the instance").arg(who).arg(target)
                               : qsTr("%1 banned %2 from the instance").arg(who).arg(target)
    case "mod_add_to_community": return r ? qsTr("%1 removed %2 as moderator of %3").arg(who).arg(target).arg(comm)
                                          : qsTr("%1 made %2 a moderator of %3").arg(who).arg(target).arg(comm)
    case "mod_transfer_community": return qsTr("%1 transferred %2 to %3").arg(who).arg(comm).arg(target)
    case "admin_add": return r ? qsTr("%1 removed %2 as admin").arg(who).arg(target) : qsTr("%1 made %2 an admin").arg(who).arg(target)
    case "admin_purge_person": return qsTr("%1 purged a user").arg(who)
    case "admin_purge_community": return qsTr("%1 purged a community").arg(who)
    case "admin_purge_post": return qsTr("%1 purged a post in %2").arg(who).arg(comm)
    case "admin_purge_comment": return qsTr("%1 purged a comment").arg(who)
    case "mod_change_community_visibility": return qsTr("%1 changed the visibility of %2").arg(who).arg(comm)
    case "admin_block_instance": return qsTr("%1 blocked an instance").arg(who)
    case "admin_allow_instance": return qsTr("%1 allowed an instance").arg(who)
    case "mod_warn_post": return qsTr("%1 warned about post %2").arg(who).arg(post)
    case "mod_warn_comment": return qsTr("%1 warned about a comment").arg(who)
    }
    return who + " · " + (e.kind || "").replace(/_/g, " ")
}

function modlogIcon(kind) {
    if (/ban/.test(kind)) return "image://theme/icon-m-vpn"
    if (/lock/.test(kind)) return "image://theme/icon-m-device-lock"
    if (/feature/.test(kind)) return "image://theme/icon-m-favorite"
    if (/purge/.test(kind)) return "image://theme/icon-m-delete"
    if (/remove/.test(kind)) return "image://theme/icon-m-clear"
    if (/add|transfer/.test(kind)) return "image://theme/icon-m-person"
    return "image://theme/icon-m-about"
}

// Escape text for StyledText labels.
function esc(s) {
    return ("" + (s || "")).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

// Communities whose title or name contains q anywhere ("dos" finds "msdos"),
// case-insensitive; also the full name with the instance. Missing fields are fine.
function filterCommunities(list, q) {
    q = String(q || "").trim().toLowerCase()
    if (!q) return (list || []).slice(0)
    return (list || []).filter(function(c) {
        return [c.title, c.name, c.qualifiedName].some(function(f) {
            return !!f && String(f).toLowerCase().indexOf(q) >= 0
        })
    })
}
