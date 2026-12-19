// What the buttons of MarkdownEditor do to the text. Pure functions: text and
// selection in, { text, start, end } out (start..end is selected afterwards).
// Tested by tests/mdedit.js.

function result(text, start, end) { return { text: text, start: start, end: end === undefined ? start : end } }

// Bold, italic, ... around the selection; again takes it off. Without a selection
// the placeholder is put in and selected, so typing replaces it.
function wrap(t, s, e, mark, placeholder) {
    var sel = t.substring(s, e), n = mark.length
    function edge(i) {                      // is there this mark (and not a longer one) next to position i?
        return t.substr(i, n) === mark && (mark !== "*" || (t.charAt(i - 1) !== "*" && t.charAt(i + 1) !== "*"))
    }
    if (s >= n && edge(s - n) && edge(e))
        return result(t.substring(0, s - n) + sel + t.substring(e + n), s - n, e - n)
    if (sel.length > 2 * n && edge(s) && edge(e - n)) {
        var inner = sel.substring(n, sel.length - n)
        return result(t.substring(0, s) + inner + t.substring(e), s, s + inner.length)
    }
    // marks don't work with a space just inside them
    while (sel.length && /\s/.test(sel.charAt(0))) { sel = sel.substring(1); s++ }
    while (sel.length && /\s/.test(sel.charAt(sel.length - 1))) { sel = sel.substring(0, sel.length - 1); e-- }
    if (!sel) { sel = placeholder; e = s }
    return result(t.substring(0, s) + mark + sel + mark + t.substring(e), s + n, s + n + sel.length)
}

// Quote, list, numbered list and heading: for every selected line; again takes it
// off (a heading goes from # to ## to ### first).
var LINE = { quote: /^> ?/, list: /^[-*+] /, numbers: /^\d+\. /, heading: /^#{1,6} / }
function lines(t, s, e, kind) {
    var from = t.lastIndexOf("\n", s - 1) + 1, to = t.indexOf("\n", e > s ? e - 1 : e)
    if (s === 0) from = 0
    if (to < 0) to = t.length
    var all = t.substring(from, to).split("\n"), some = all.filter(function(l) { return l.trim() })
    var on = some.length > 0 && some.every(function(l) { return LINE[kind].test(l) })
    var level = on && kind === "heading" ? /^#+/.exec(some[0])[0].length : 0
    var n = 0
    var out = all.map(function(l) {
        if (!l.trim() && all.length > 1) return l
        var bare = l.replace(LINE[kind], "")
        if (kind === "list" || kind === "numbers") bare = bare.replace(LINE.list, "").replace(LINE.numbers, "")
        if (kind === "heading") return on && level >= 3 ? bare : "######".substring(0, level + 1) + " " + bare
        if (on) return bare
        n++
        return (kind === "quote" ? "> " : kind === "list" ? "- " : n + ". ") + bare
    }).join("\n")
    var end = from + out.length
    return s === e ? result(t.substring(0, from) + out + t.substring(to), Math.max(from, Math.min(end, s + out.length - (to - from))))
                   : result(t.substring(0, from) + out + t.substring(to), from, end)
}

// Code block, spoiler, table: on lines of their own, with an empty line around them.
function block(t, s, e, before, after, placeholder) {
    var sel = t.substring(s, e).replace(/^\n+|\n+$/g, "") || placeholder
    var head = t.substring(0, s).replace(/\s+$/, ""), tail = t.substring(e).replace(/^\s+/, "")
    var start = (head ? head + "\n\n" : "") + before + "\n"
    return result(start + sel + "\n" + (after ? after + "\n" : "") + (tail ? "\n" + tail : ""), start.length, start.length + sel.length)
}

// Uses what is already there: a selected or copied address, selected text.
function isUrl(x) { return /^https?:\/\/\S+$/i.test((x || "").trim()) }
function link(t, s, e, clipboard) {
    var sel = t.substring(s, e), copied = isUrl(clipboard) ? clipboard.trim() : ""
    var text = isUrl(sel) ? "" : sel, url = isUrl(sel) ? sel.trim() : copied
    var label = text || "text", addr = url || "https://"
    var out = t.substring(0, s) + "[" + label + "](" + addr + ")" + t.substring(e)
    if (!text) return result(out, s + 1, s + 1 + label.length)                      // the text is still to be typed
    var at = s + label.length + 3
    return url ? result(out, at + addr.length + 1) : result(out, at, at + addr.length)
}

// After Enter: the next item of a list or quote; on an empty item the list ends.
// cursor is just after the new line break. null = nothing to do.
function continued(t, cursor) {
    if (t.charAt(cursor - 1) !== "\n") return null
    var from = t.lastIndexOf("\n", cursor - 2) + 1
    if (cursor < 2) return null
    var m = /^(\s*)([-*+]|\d+\.|>)( +)(.*)$/.exec(t.substring(from, cursor - 1))
    if (!m) return null
    if (!m[4].trim()) return result(t.substring(0, from) + t.substring(cursor), from)
    var next = m[1] + (/\d/.test(m[2]) ? (parseInt(m[2], 10) + 1) + "." : m[2]) + m[3]
    return result(t.substring(0, cursor) + next + t.substring(cursor), cursor + next.length)
}
