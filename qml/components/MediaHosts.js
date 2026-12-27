.pragma library
// Video pages of other sites, played in the app (Settings: "Third-party videos",
// off by default). To add a site, add ONE entry to HOSTS; nothing else changes:
//
//   name     shown to the user
//   match    regular expression for the page address; its groups become $1, $2 …
//   direct   the video's address, when it follows from the page address alone
//   get      otherwise: address to ask (JSON, or a web page with "find")
//   token    optional first step: { get, path } -> $token
//   headers  optional request headers ($token allowed)
//   video    JSON: paths to the video address, first hit wins ("*" = any item)
//   list     JSON with several sizes: { path, url, height, mime?, ext?, max?, alt? }
//   find     web page: regular expression(s) whose group 1 is the video address
//   into     optional: template around the result ($v), e.g. for relative names
//   lower    optional: ids are lower case
//
// Only runs with that setting on: after a tap on play, or for the slide on screen. tests/mediahosts.js
// checks every entry against a real link: node tests/mediahosts.js [name]
var OG = [/<meta[^>]+(?:property|name)="og:video(?::secure_url|:url)?"[^>]+content="([^"]+\.mp4[^"]*)"/i,
          /<meta[^>]+content="([^"]+\.mp4[^"]*)"[^>]+(?:property|name)="og:video(?::secure_url|:url)?"/i,
          /<source[^>]+src="([^"]+\.mp4[^"]*)"/i, /<video[^>]+src="([^"]+\.mp4[^"]*)"/i]

var HOSTS = [
    { name: "Redgifs", match: /^https?:\/\/(?:\w+\.)?redgifs\.com\/(?:watch|ifr)\/(\w+)/i, lower: true,
      token: { get: "https://api.redgifs.com/v2/auth/temporary", path: "token" },
      get: "https://api.redgifs.com/v2/gifs/$1", headers: { Authorization: "Bearer $token" },
      video: ["gif.urls.hd", "gif.urls.sd"] },
    { name: "Streamable", match: /^https?:\/\/(?:www\.)?streamable\.com\/(?:e\/|o\/)?(\w+)/i,
      get: "https://api.streamable.com/videos/$1", video: ["files.mp4.url", "files.mp4-mobile.url"] },
    { name: "Giphy", match: /^https?:\/\/(?:www\.)?giphy\.com\/(?:gifs|clips|embed|stickers)\/(?:[\w-]*-)?(\w+)/i,
      direct: "https://i.giphy.com/media/$1/giphy.mp4" },
    { name: "Tenor", match: /^https?:\/\/(?:www\.)?tenor\.com\/(?:[\w-]+\/)?view\/([\w%-]+)/i,
      get: "https://tenor.com/view/$1", find: OG },
    { name: "Reddit", match: /^https?:\/\/v\.redd\.it\/(\w+)/i, direct: "https://v.redd.it/$1/HLSPlaylist.m3u8" },
    { name: "Vimeo", match: /^https?:\/\/(?:www\.|player\.)?vimeo\.com\/(?:video\/|channels\/\w+\/)?(\d+)/i,
      get: "https://player.vimeo.com/video/$1", find: [/"avc_url":\s*"([^"]+\.m3u8[^"]*)"/, /"url":\s*"([^"]+\.m3u8[^"]*)"/] },
    { name: "Coub", match: /^https?:\/\/(?:www\.)?coub\.com\/(?:view|embed)\/(\w+)/i,
      get: "https://coub.com/api/v2/coubs/$1.json",
      video: ["file_versions.share.default", "file_versions.html5.video.high.url", "file_versions.html5.video.med.url"] },
    { name: "Bluesky", match: /^https?:\/\/bsky\.app\/profile\/([^\/]+)\/post\/(\w+)/i,
      get: "https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread?depth=0&parentHeight=0&uri=at://$1/app.bsky.feed.post/$2",
      video: ["thread.post.embed.playlist", "thread.post.embed.media.playlist"] },
    { name: "Internet Archive", match: /^https?:\/\/(?:www\.)?archive\.org\/(?:details|embed)\/([^\/?#]+)/i,
      get: "https://archive.org/metadata/$1", list: { path: "files", url: "name", ext: /\.mp4$/i, height: "height" },
      into: "https://archive.org/download/$1/$v" },
    { name: "media.ccc.de", match: /^https?:\/\/media\.ccc\.de\/v\/([\w.-]+)/i,
      get: "https://api.media.ccc.de/public/events/$1",
      list: { path: "recordings", url: "recording_url", mime: "mime_type", height: "height" } },
    { name: "Wikimedia Commons", match: /^https?:\/\/commons\.(?:m\.)?wikimedia\.org\/wiki\/File:([^?#]+\.(?:webm|ogv|mp4))/i,
      direct: "https://commons.wikimedia.org/wiki/Special:FilePath/$1" },
    { name: "TED", match: /^https?:\/\/(?:www\.)?ted\.com\/talks\/(\w+)/i,
      get: "https://www.ted.com/talks/$1", find: [/(https:\/\/hls\.ted\.com\/[^"\\]+\.m3u8)/] },
    // sites that simply name the file in their page (shown by their address)
    { name: "", match: /^https?:\/\/(?:www\.)?((?:dubz\.(?:link|co)|medal\.tv|sendvid\.com)\/[^#?]+)/i,
      get: "https://$1", find: OG.concat([/"contentUrl":\s*"([^"]+\.mp4[^"]*)"/i]) },
    // any PeerTube server: the address format gives it away
    { name: "PeerTube", match: /^(https?:\/\/[^\/]+)\/(?:w|videos\/watch|videos\/embed)\/([A-Za-z0-9]{22}|[0-9a-f-]{36})(?:[\/?#;]|$)/,
      get: "$1/api/v1/videos/$2",
      list: { path: "files", url: "fileUrl", height: "resolution.id", alt: "streamingPlaylists.*.files" },
      video: ["streamingPlaylists.*.playlistUrl"] },
    // a Mastodon post with a video (any server). "maybe": most toots have none, so it isn't
    // shown as a video; opening one looks, and without a video it opens as a link.
    { name: "Mastodon", maybe: true, match: /^(https?:\/\/[^\/]+)\/@[\w.@-]+\/(\d{15,})/,
      get: "$1/api/v1/statuses/$2", list: { path: "media_attachments", url: "url", ext: /\.(mp4|webm|mov)(\?|$)/i } }
]

// Pictures for video pages whose post came without one (only with "Third-party videos in
// the app" on; the card asks for the posts on screen). direct: the picture follows from the
// address; get: the site's own lookup (JSON), the picture at "path" (with "base" in front).
var POSTERS = [
    { match: /^https?:\/\/(?:www\.|m\.)?(?:youtube\.com\/(?:watch\?(?:.*&)?v=|shorts\/|embed\/|live\/)|youtu\.be\/)([\w-]{11})/i,
      direct: "https://i.ytimg.com/vi/$1/hqdefault.jpg" },
    { match: /^https?:\/\/(?:www\.|player\.)?vimeo\.com\/(?:video\/|channels\/\w+\/)?(\d+)/i,
      get: "https://vimeo.com/api/oembed.json?url=https%3A%2F%2Fvimeo.com%2F$1", path: "thumbnail_url" },
    { match: /^https?:\/\/(?:www\.)?streamable\.com\/(?:e\/|o\/)?(\w+)/i,
      get: "https://api.streamable.com/oembed.json?url=https%3A%2F%2Fstreamable.com%2F$1", path: "thumbnail_url" },
    { match: /^(https?:\/\/[^\/]+)\/(?:w|videos\/watch|videos\/embed)\/([A-Za-z0-9]{22}|[0-9a-f-]{36})(?:[\/?#;]|$)/,
      get: "$1/api/v1/videos/$2", path: "thumbnailPath", base: "$1" },
    // Redgifs answers only with a temporary token (asked once, then reused)
    { match: /^https?:\/\/(?:\w+\.)?redgifs\.com\/(?:watch|ifr)\/(\w+)/i, lower: true,
      token: "https://api.redgifs.com/v2/auth/temporary",
      get: "https://api.redgifs.com/v2/gifs/$1", path: "gif.urls.poster" }
]
var _tokens = {}        // token address -> { token, at }
function hasPoster(url) {
    for (var i = 0; i < POSTERS.length; i++) if (POSTERS[i].match.test(url || "")) return true
    return false
}
// cb(pictureAddress or "")
function poster(url, cb) {
    for (var i = 0; i < POSTERS.length; i++) {
        var p = POSTERS[i], m = p.match.exec(url || "")
        if (!m) continue
        var fill = function(t) { return t.replace(/\$(\d)/g, function(_, k) { var v = m[k] || ""; return p.lower ? v.toLowerCase() : v }) }
        if (p.direct) { cb(fill(p.direct)); return }
        var ask = function(token) {
            _get(fill(p.get), token ? { Authorization: "Bearer " + token } : {}, function(err, body) {
                var o = err ? null : _json(body)
                var v = o ? _strings(o, p.path)[0] : ""
                if (v && p.base && v.charAt(0) === "/") v = fill(p.base) + v
                cb(/^https?:\/\//i.test(v || "") ? v : "")
            })
        }
        if (!p.token) { ask(""); return }
        var known = _tokens[p.token]
        if (known && Date.now() - known.at < 3600000) { ask(known.token); return }
        _get(p.token, {}, function(err, body) {
            var t = err ? "" : (_strings(_json(body), "token")[0] || "")
            if (!t) { cb(""); return }
            _tokens[p.token] = { token: t, at: Date.now() }
            ask(t)
        })
        return
    }
    cb("")
}

// The entry for a page address, or null.
function find(url) {
    for (var i = 0; i < HOSTS.length; i++) {
        var m = HOSTS[i].match.exec(url || "")
        if (m) return { host: HOSTS[i], groups: m }
    }
    return null
}
function supported(url) { return !!find(url) }
// a video page for sure (not one that only might hold a video)
function surely(url) { var f = find(url); return !!f && !f.host.maybe }
function hostName(url) {
    var f = find(url)
    if (!f) return ""
    return f.host.name || /^https?:\/\/(?:www\.)?([^\/]+)/i.exec(url)[1]
}

// cb(error, videoAddress). error: "" | "not_a_video" | "http_404" | "network" …
function resolve(url, cb) {
    var f = find(url)
    if (!f) { cb("not_a_video"); return }
    var h = f.host, vars = { token: "" }
    var fill = function(t) {
        return t.replace(/\$(token|\d)/g, function(_, k) {
            if (k === "token") return vars.token
            var v = f.groups[k] || ""
            return h.lower ? v.toLowerCase() : v
        })
    }
    if (h.direct) { cb("", fill(h.direct)); return }
    var ask = function() {
        var hd = {}
        for (var k in h.headers || {}) hd[k] = fill(h.headers[k])
        _get(fill(h.get), hd, function(err, body) {
            if (err) { cb(err); return }
            var v = h.find ? _fromPage(body, h.find) : _fromJson(body, h)
            if (!v) { cb("not_a_video"); return }
            if (h.into) v = fill(h.into).replace("$v", encodeURI(v))
            if (v.indexOf("//") === 0) v = "https:" + v
            cb(/^https?:\/\//i.test(v) ? "" : "not_a_video", v)
        })
    }
    if (!h.token) { ask(); return }
    _get(h.token.get, {}, function(err, body) {
        if (err) { cb(err); return }
        vars.token = _strings(_json(body), h.token.path)[0] || ""
        ask()
    })
}

function _get(url, headers, cb) {
    var x = new XMLHttpRequest(), done = false
    x.onreadystatechange = function() {
        if (x.readyState !== 4 || done) return
        done = true
        if (x.status >= 200 && x.status < 300) cb("", x.responseText)
        else cb(x.status ? "http_" + x.status : "network")
    }
    x.open("GET", url)
    for (var k in headers) x.setRequestHeader(k, headers[k])
    x.send()
}

function _json(body) { try { return JSON.parse(body) } catch (e) { return null } }

// Everything at a path like "a.b.*.c"
function _at(o, path) {
    var cur = [o], parts = path.split(".")
    for (var i = 0; i < parts.length; i++) {
        var next = []
        for (var j = 0; j < cur.length; j++) {
            var v = cur[j]
            if (v === null || typeof v !== "object") continue
            if (parts[i] === "*") for (var k in v) next.push(v[k])
            else if (v[parts[i]] !== undefined && v[parts[i]] !== null) next.push(v[parts[i]])
        }
        cur = next
    }
    return cur
}
function _strings(o, path) { return _at(o, path).filter(function(v) { return typeof v === "string" && v !== "" }) }

function _fromJson(body, h) {
    var o = _json(body)
    if (!o) return ""
    if (h.list) {
        var l = h.list, items = []
        ;[l.path, l.alt].forEach(function(p) {
            if (p && !items.length) _at(o, p).forEach(function(a) { if (a && a.length) items = items.concat(a) })
        })
        // largest up to the limit (a phone screen needs no 4K), else the smallest
        var max = l.max || 1080, best = null, bestH = -1, small = null, smallH = 1e12
        items.forEach(function(it) {
            var u = _strings(it, l.url)[0]
            if (!u || (l.ext && !l.ext.test(u)) || (l.mime && !/^video\/(mp4|webm)/i.test(_strings(it, l.mime)[0] || ""))) return
            var size = l.height ? Number(_at(it, l.height)[0]) || 0 : 0
            if (size <= max && size > bestH) { best = u; bestH = size }
            if (size < smallH) { small = u; smallH = size }
        })
        if (best || small) return best || small
    }
    for (var i = 0; i < (h.video || []).length; i++) {
        var s = _strings(o, h.video[i])
        if (s.length) return s[0]
    }
    return ""
}

function _fromPage(body, patterns) {
    for (var i = 0; i < patterns.length; i++) {
        var m = patterns[i].exec(body)
        if (m) return m[1].replace(/&amp;/g, "&").replace(/\\u0026/gi, "&").replace(/\\u002f/gi, "/").replace(/\\\//g, "/")
    }
    return ""
}
