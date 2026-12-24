.pragma library

// PieFed's Local feed without the microblogs. Newer PieFed leaves them out of Local itself;
// older servers don't, and on a small one they can fill the first hundreds of posts
// (retrofed.com: the first other post was number 625). Kept for those, and to be safe.
// On a small server the few local communities are asked one by one and their posts
// put together in the order of the sort. Tested by tests/localfeed.js.

var MAX = 12            // more local communities than this: page through the feed instead
var PAGE = 20
var _known = {}         // base url -> { at, list }

// cb(list): the local communities other than microblogs, or null when there are too many
function communities(api, cb) {
    var base = api.baseUrl, hit = _known[base]
    if (hit && Date.now() - hit.at < 600000) { cb(hit.list); return }
    api.getCommunities({ type: "Local", sort: "Active" }, function(err, r) {
        if (err || !r) { cb(null); return }             // not remembered: asked again next time
        var list = r.items.filter(function(c) { return c.name !== "microblogs" && c.posts > 0 })
        if (r.nextPage || list.length > MAX) list = null
        _known[base] = { at: Date.now(), list: list }
        cb(list)
    })
}

// What a post is ordered by, highest first; the server's own order within a community.
function weight(p, sort) {
    if (sort === "New") return p.publishedMs
    if (sort === "Old") return -p.publishedMs
    if (sort === "Active") return p.lastActivityMs || p.publishedMs
    if (sort.indexOf("Top") === 0) return p.score
    var s = p.score || 0                                // Hot, Scaled: score fades with age
    return (s < 0 ? -1 : 1) * Math.log(Math.max(Math.abs(s), 1)) / Math.LN10 + p.publishedMs / 45000000
}

function start(list, sort) {
    return { sort: sort, page: 0, error: "",
             sources: list.map(function(c) { return { id: c.id, page: "", done: false, waiting: [] } }) }
}

// The next page of the combined feed: cb(err, { items, nextPage })
function next(state, api, cb) {
    var out = []
    function merge() {
        while (out.length < PAGE) {
            var best = null
            for (var i = 0; i < state.sources.length; i++) {
                var s = state.sources[i]
                if (!s.waiting.length) {
                    if (!s.done) { refill(); return }   // can't compare without its next post
                    continue
                }
                if (!best || weight(s.waiting[0], state.sort) > weight(best.waiting[0], state.sort)) best = s
            }
            if (!best) break
            out.push(best.waiting.shift())
        }
        var more = state.sources.some(function(x) { return !x.done || x.waiting.length })
        if (!out.length && state.error) { cb(state.error); return }
        cb("", { items: out, nextPage: more ? "local" + (++state.page) : "" })
    }
    function refill() {
        var empty = state.sources.filter(function(x) { return !x.done && !x.waiting.length }), left = empty.length
        empty.forEach(function(x) {
            api.getPosts({ communityId: x.id, sort: state.sort, page: x.page, limit: PAGE, ignoreSticky: true }, function(err, r) {
                if (err || !r) { state.error = err || "error"; x.done = true }
                else {
                    x.waiting = r.items
                    x.done = !r.items.length || !r.nextPage || r.nextPage === x.page
                    x.page = r.nextPage || ""
                }
                if (--left === 0) merge()
            })
        })
    }
    merge()
}

// A large server: pages that hold little but microblogs, several at once (as quick as one).
// cb(err, { items, nextPage, pages }), the items in the feed's own order.
function ahead(api, opts, count, cb) {
    var from = parseInt(opts.page, 10), got = [], left = count
    if (!(from > 0)) { api.getPosts(opts, cb); return }
    function finish() {
        var items = [], i = 0
        for (; i < count; i++) {
            if (got[i].err) break                       // go on from here next time
            items = items.concat(got[i].r.items)
            if (!got[i].r.nextPage) { cb("", { items: items, nextPage: "", pages: i + 1 }); return }
        }
        if (i === 0) { cb(got[0].err); return }
        cb("", { items: items, nextPage: "" + (from + i), pages: i })
    }
    function ask(i) {
        var o = {}
        for (var k in opts) o[k] = opts[k]
        o.page = "" + (from + i)
        api.getPosts(o, function(err, r) { got[i] = { err: err || (r ? "" : "error"), r: r }; if (--left === 0) finish() })
    }
    for (var n = 0; n < count; n++) ask(n)
}
