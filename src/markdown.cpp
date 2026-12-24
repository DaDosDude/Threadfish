#include "markdown.h"

#include <QRegExp>
#include <QStringList>
#include <QVariantMap>

extern "C" {
#include "md4c-html.h"
}

static void collect(const MD_CHAR *text, MD_SIZE size, void *userdata)
{
    static_cast<QByteArray *>(userdata)->append(text, int(size));
}

static const QRegExp &spoilerOpen()
{
    static const QRegExp re(QStringLiteral("^\\s*:::\\s*spoiler\\s*(.*)$"));
    return re;
}
static const QRegExp &spoilerClose()
{
    static const QRegExp re(QStringLiteral("^\\s*:::\\s*$"));
    return re;
}

// !community@host and @user@host outside code become links to the
// canonical URLs; the app's link router opens them in-app.
QString Markdown::linkifyFediverse(const QString &markdown)
{
    QStringList out;
    bool inFence = false;
    QRegExp community(QStringLiteral("(^|[\\s(])!([A-Za-z0-9_]+)@([A-Za-z0-9.-]+\\.[A-Za-z]{2,})"));
    QRegExp user(QStringLiteral("(^|[\\s(])@([A-Za-z0-9_]+)@([A-Za-z0-9.-]+\\.[A-Za-z]{2,})"));
    for (QString line : markdown.split(QLatin1Char('\n'))) {
        if (line.trimmed().startsWith(QLatin1String("```"))) {
            inFence = !inFence;
            out << line;
            continue;
        }
        if (!inFence && !line.startsWith(QLatin1String("    ")) && !line.contains(QLatin1Char('`'))) {
            line.replace(community, QStringLiteral("\\1[!\\2@\\3](https://\\3/c/\\2)"));
            line.replace(user, QStringLiteral("\\1[@\\2@\\3](https://\\3/u/\\2)"));
        }
        out << line;
    }
    return out.join(QLatin1Char('\n'));
}

// A backslash at the end of a line is a line break. People leave a space after it, or an
// empty line, and then it stayed in the text. Code is left alone: there it means something.
static QString lineBreaks(const QString &markdown)
{
    if (!markdown.contains(QLatin1Char('\\')))
        return markdown;
    QStringList lines = markdown.split(QLatin1Char('\n'));
    bool code = false;
    for (int i = 0; i < lines.size(); ++i) {
        const QString start = lines.at(i).trimmed();
        if (start.startsWith(QLatin1String("```")) || start.startsWith(QLatin1String("~~~"))) {
            code = !code;
            continue;
        }
        if (code || lines.at(i).startsWith(QLatin1String("    ")) || lines.at(i).startsWith(QLatin1Char('\t')))
            continue;
        QString line = lines.at(i);
        while (!line.isEmpty() && line.at(line.size() - 1).isSpace())
            line.chop(1);
        if (!line.endsWith(QLatin1Char('\\')) || line.endsWith(QLatin1String("\\\\")))
            continue;
        if (i + 1 >= lines.size() || lines.at(i + 1).trimmed().isEmpty())
            line.chop(1);           // nothing follows in this paragraph
        lines[i] = line;
    }
    return lines.join(QLatin1Char('\n'));
}

QString Markdown::render(const QString &markdown, const QString &linkColor)
{
    const QString body = renderBody(markdown);
    return body.isEmpty() ? body : styleHeader(linkColor) + body;
}

QString Markdown::styleHeader(const QString &linkColor)
{
    QString style = QStringLiteral("<style>p{margin-top:0px;margin-bottom:6px;} pre{white-space:pre-wrap;} blockquote{margin-left:12px;} "
                                   "code{font-family:monospace;background-color:rgba(128,128,128,70);} "
                                   "h1{font-size:x-large;} h2{font-size:large;} h3,h4,h5,h6{font-size:medium;} "
                                   "th{font-weight:bold;}");
    if (!linkColor.isEmpty())
        style += QStringLiteral(" a{color:%1;}").arg(linkColor);
    return style + QStringLiteral("</style>");
}

// Lemmy's own ^superscript^ and ~subscript~ (md4c doesn't know them; ~~strike~~ is
// already <del> by now). Only in text: never inside tags (URLs can hold ~) or code.
static QString lemmyMarks(const QString &html)
{
    if (!html.contains(QLatin1Char('^')) && !html.contains(QLatin1Char('~')))
        return html;
    static const QRegExp sup(QStringLiteral("\\^([^\\s^<>]+)\\^"));
    static const QRegExp sub(QStringLiteral("~([^\\s~<>]+)~"));
    QString out, text;
    out.reserve(html.size() + 32);
    int code = 0;
    auto flushText = [&]() {
        if (!code) {
            text.replace(sup, QStringLiteral("<sup>\\1</sup>"));
            text.replace(sub, QStringLiteral("<sub>\\1</sub>"));
        }
        out += text;
        text.clear();
    };
    for (int i = 0; i < html.size(); ++i) {
        if (html.at(i) != QLatin1Char('<')) { text += html.at(i); continue; }
        flushText();
        const int end = html.indexOf(QLatin1Char('>'), i);
        const QString tag = end < 0 ? html.mid(i) : html.mid(i, end - i + 1);
        if (tag.startsWith(QLatin1String("<code")) || tag.startsWith(QLatin1String("<pre"))) ++code;
        else if ((tag.startsWith(QLatin1String("</code")) || tag.startsWith(QLatin1String("</pre"))) && code > 0) --code;
        out += tag;
        if (end < 0) break;
        i = end;
    }
    flushText();
    return out;
}

QString Markdown::renderBody(const QString &markdown, bool keepImages)
{
    if (markdown.trimmed().isEmpty())
        return QString();
    const QByteArray src = linkifyFediverse(lineBreaks(markdown)).toUtf8();
    QByteArray html;
    md_html(src.constData(), MD_SIZE(src.size()), collect, &html,
            MD_DIALECT_GITHUB | MD_FLAG_NOHTML, 0);
    QString out = lemmyMarks(QString::fromUtf8(html));
    // Qt's rich text has <s> but not <del> (strikethrough showed as plain text)
    out.replace(QLatin1String("<del>"), QLatin1String("<s>"));
    out.replace(QLatin1String("</del>"), QLatin1String("</s>"));
    // tables: a grid and some room in the cells (they were squeezed together)
    out.replace(QLatin1String("<table>"), QLatin1String("<table border=\"1\" cellspacing=\"0\" cellpadding=\"6\">"));
    if (keepImages)
        return out.trimmed();

    // Inline images would be fetched synchronously by Text; make them links.
    QRegExp img(QStringLiteral("<img src=\"([^\"]*)\" alt=\"([^\"]*)\"[^>]*>"));
    img.setMinimal(true);
    int pos = 0;
    while ((pos = img.indexIn(out, pos)) != -1) {
        const QString alt = img.cap(2).isEmpty() ? QStringLiteral("image") : img.cap(2);
        const QString link = QStringLiteral("<a href=\"%1\">[%2]</a>").arg(img.cap(1), alt);
        out.replace(pos, img.matchedLength(), link);
        pos += link.size();
    }
    return out.trimmed();
}

QVariantList Markdown::blocks(const QString &markdown, const QString &linkColor, int emojiPx) const
{
    const QString key = linkColor + QString::number(emojiPx) + QLatin1Char('|') + markdown;
    if (const QVariantList *hit = m_blockCache.object(key))
        return *hit;
    const QVariantList result = buildBlocks(markdown, linkColor, emojiPx);
    m_blockCache.insert(key, new QVariantList(result), 1);
    return result;
}

// Tags QML's lighter StyledText handles; anything else needs RichText.
static bool styledOnly(const QString &html)
{
    static const QRegExp tag(QStringLiteral("<\\/?([a-zA-Z0-9]+)"));
    static const QStringList ok = QStringList() << "p" << "br" << "strong" << "b" << "em" << "i" << "a"
                                                << "ul" << "ol" << "li";
    QRegExp re(tag);
    int pos = 0;
    while ((pos = re.indexIn(html, pos)) != -1) {
        if (!ok.contains(re.cap(1).toLower()))
            return false;
        pos += re.matchedLength();
    }
    return true;
}

// md4c escapes attribute values; undo that for URLs handed to QML.
static QString unescapeAttr(QString s)
{
    s.replace(QLatin1String("&quot;"), QLatin1String("\""));
    s.replace(QLatin1String("&lt;"), QLatin1String("<"));
    s.replace(QLatin1String("&gt;"), QLatin1String(">"));
    s.replace(QLatin1String("&#39;"), QLatin1String("'"));
    s.replace(QLatin1String("&amp;"), QLatin1String("&"));
    return s;
}

// True when the fragment is only tags and whitespace (left over around an image).
static bool onlyTags(const QString &html)
{
    static const QRegExp tags(QStringLiteral("<[^>]*>"));
    QString t = html;
    t.remove(tags);
    return t.trimmed().isEmpty();
}

// Rendered HTML split at <img>: html fragments and image entries. An image
// that is the whole content of a link ([![alt](img)](url)) keeps that link.
static QList<QVariantMap> splitImages(const QString &html)
{
    QList<QVariantMap> parts;
    QRegExp img(QStringLiteral("<img src=\"([^\"]*)\" alt=\"([^\"]*)\"[^>]*>"));
    img.setMinimal(true);
    QRegExp linkOpen(QStringLiteral("<a href=\"([^\"]*)\"[^>]*>\\s*$"));
    int last = 0, pos = 0;
    while ((pos = img.indexIn(html, pos)) != -1) {
        QString before = html.mid(last, pos - last);
        int end = pos + img.matchedLength();
        QString link;
        const int lo = linkOpen.indexIn(before);
        const QString after = html.mid(end, 12).trimmed();
        if (lo >= 0 && after.startsWith(QLatin1String("</a>"))) {
            link = unescapeAttr(linkOpen.cap(1));
            before = before.left(lo);
            end = html.indexOf(QLatin1String("</a>"), end) + 4;
        }
        if (!onlyTags(before)) {
            QVariantMap h; h.insert(QStringLiteral("type"), QStringLiteral("html")); h.insert(QStringLiteral("html"), before);
            parts << h;
        }
        QVariantMap im;
        im.insert(QStringLiteral("type"), QStringLiteral("image"));
        im.insert(QStringLiteral("src"), unescapeAttr(img.cap(1)));
        im.insert(QStringLiteral("alt"), unescapeAttr(img.cap(2)));
        im.insert(QStringLiteral("link"), link);
        parts << im;
        last = pos = end;
    }
    const QString rest = html.mid(last);
    if (!onlyTags(rest) || parts.isEmpty()) {
        QVariantMap h; h.insert(QStringLiteral("type"), QStringLiteral("html")); h.insert(QStringLiteral("html"), rest);
        parts << h;
    }
    return parts;
}

QVariantList Markdown::buildBlocks(const QString &markdown, const QString &linkColor, int emojiPx) const
{
    QVariantList out;
    QStringList buf;
    QString spoilerTitle;
    bool inSpoiler = false;
    // Simple markup renders through StyledText, which lays out much faster
    // than RichText; links get their colour from the Label.
    auto finish = [&](QVariantMap b, QString body) {
        const bool styled = styledOnly(body);
        // StyledText doesn't know numeric entities: md4c writes ' as &#x27;, which
        // then vanished ("doesn't" showed as "doesnt").
        if (styled) {
            body.replace(QLatin1String("&#x27;"), QLatin1String("'"));
            body.replace(QLatin1String("&#39;"), QLatin1String("'"));
        }
        // A quote's paragraphs as line breaks: StyledText leaves a gap after a last </p>.
        if (styled && b.value(QStringLiteral("type")) == QLatin1String("quote")) {
            body = body.trimmed();
            body.replace(QRegExp(QStringLiteral("</p>\\s*<p>")), QStringLiteral("<br><br>"));
            if (body.startsWith(QLatin1String("<p>"))) body = body.mid(3);
            if (body.endsWith(QLatin1String("</p>"))) body.chop(4);
        }
        if (styled && !linkColor.isEmpty()) {
            // StyledText has no CSS; colour links inline (Text.linkColor needs Qt 5.10+).
            // any attributes after href too: [text](url "title") gives a title
            body.replace(QRegExp(QStringLiteral("(<a href=\"[^\"]*\"[^>]*>)")), QStringLiteral("\\1<font color=\"%1\">").arg(linkColor));
            body.replace(QStringLiteral("</a>"), QStringLiteral("</font></a>"));
        }
        body = Emoji::inHtml(body, emojiPx);
        b.insert(QStringLiteral("styled"), styled);
        b.insert(QStringLiteral("html"), styled ? body : styleHeader(linkColor) + body);
        out.append(b);
    };
    auto flush = [&](const QString &type) {
        const QString text = buf.join(QLatin1Char('\n'));
        buf.clear();
        if (text.trimmed().isEmpty() && type == QLatin1String("html"))
            return;
        if (type == QLatin1String("spoiler")) {
            QVariantMap b;
            b.insert(QStringLiteral("type"), type);
            b.insert(QStringLiteral("title"), spoilerTitle.isEmpty() ? QStringLiteral("Spoiler") : spoilerTitle);
            finish(b, renderBody(text));
            return;
        }
        if (type == QLatin1String("quote")) {
            if (text.trimmed().isEmpty())
                return;
            QVariantMap b;
            b.insert(QStringLiteral("type"), type);
            finish(b, renderBody(text).trimmed());
            return;
        }
        for (const QVariantMap &part : splitImages(renderBody(text, true))) {
            if (part.value(QStringLiteral("type")) == QLatin1String("image"))
                out.append(part);
            else
                finish(part, part.value(QStringLiteral("html")).toString().trimmed());
        }
    };
    // Top-level quotes ("> …", outside code fences and spoilers) become their own
    // block, so the view can draw a box around them; one quote level is removed,
    // deeper levels stay quotes inside the box.
    static const QRegExp quoteLine(QStringLiteral("^ {0,3}>\\s?(.*)$"));
    static const QRegExp fence(QStringLiteral("^ {0,3}(```|~~~)\\s*([^`\\s]*).*$"));
    static const QRegExp ruleLine(QStringLiteral("^ {0,3}([-*_])( *\\1){2,} *$"));
    bool inQuote = false, inCode = false;
    QString fenceMark, codeLang;
    QStringList codeLines;
    QRegExp open = spoilerOpen(), close = spoilerClose();
    QRegExp ql(quoteLine), fl(fence), rl(ruleLine);
    auto emitCode = [&]() {
        QVariantMap b;
        b.insert(QStringLiteral("type"), QStringLiteral("code"));
        b.insert(QStringLiteral("code"), codeLines.join(QLatin1Char('\n')));
        b.insert(QStringLiteral("lang"), codeLang);
        out.append(b);
        codeLines.clear();
    };
    for (const QString &line : markdown.split(QLatin1Char('\n'))) {
        // fenced code: its own block (boxed, with a copy button in the view)
        if (inCode) {
            const QString t = line.trimmed();
            if (t.startsWith(fenceMark) && t.mid(3).trimmed().isEmpty()) { emitCode(); inCode = false; }
            else codeLines << line;
            continue;
        }
        if (!inSpoiler && !inQuote && fl.exactMatch(line)) {
            flush(QStringLiteral("html"));
            inCode = true;
            fenceMark = fl.cap(1);
            codeLang = fl.cap(2);
            continue;
        }
        if (!inSpoiler && ql.exactMatch(line)) {
            if (!inQuote) { flush(QStringLiteral("html")); inQuote = true; }
            buf << ql.cap(1);
            continue;
        }
        if (inQuote) {
            // a blank line ends the quote; a non-blank one continues it (lazy continuation)
            if (line.trimmed().isEmpty()) { flush(QStringLiteral("quote")); inQuote = false; buf << line; continue; }
            buf << line;
            continue;
        }
        // a rule on its own (not "---" under text: that makes the text a heading)
        if (!inSpoiler && rl.exactMatch(line) && (buf.isEmpty() || buf.last().trimmed().isEmpty())) {
            flush(QStringLiteral("html"));
            QVariantMap b;
            b.insert(QStringLiteral("type"), QStringLiteral("rule"));
            out.append(b);
            continue;
        }
        if (!inSpoiler && open.exactMatch(line)) {
            flush(QStringLiteral("html"));
            spoilerTitle = open.cap(1).trimmed();
            inSpoiler = true;
        } else if (inSpoiler && close.exactMatch(line)) {
            flush(QStringLiteral("spoiler"));
            inSpoiler = false;
        } else {
            buf << line;
        }
    }
    if (inCode) emitCode();             // an unclosed fence still shows its code
    flush(inQuote ? QStringLiteral("quote") : inSpoiler ? QStringLiteral("spoiler") : QStringLiteral("html"));
    return out;
}

QString Markdown::toHtml(const QString &markdown, const QString &linkColor) const
{
    // Spoilers as quoted blocks with a label, for single-label contexts.
    QStringList lines;
    bool inSpoiler = false;
    QRegExp open = spoilerOpen(), close = spoilerClose();
    for (const QString &line : markdown.split(QLatin1Char('\n'))) {
        if (!inSpoiler && open.exactMatch(line)) {
            inSpoiler = true;
            lines << QStringLiteral("> **Spoiler: %1**").arg(open.cap(1).trimmed()) << QStringLiteral(">");
        } else if (inSpoiler && close.exactMatch(line)) {
            inSpoiler = false;
            lines << QString();
        } else {
            lines << (inSpoiler ? QStringLiteral("> ") + line : line);
        }
    }
    return render(lines.join(QLatin1Char('\n')), linkColor);
}

QString Markdown::firstImage(const QString &markdown) const
{
    QRegExp re(QStringLiteral("!\\[[^\\]]*\\]\\((\\S+)(?:\\s+\"[^\"]*\")?\\)"));
    return re.indexIn(markdown) >= 0 ? re.cap(1) : QString();
}

// Text for previews: render, then drop tags and decode entities by hand
// (QTextDocument is ~10x slower and this runs for every feed row).
static QString stripHtml(const QString &html)
{
    QString out;
    out.reserve(html.size());
    bool inTag = false, inStyle = false;
    for (int i = 0; i < html.size(); ++i) {
        const QChar c = html.at(i);
        if (inTag) {
            if (c == QLatin1Char('>'))
                inTag = false;
            continue;
        }
        if (c == QLatin1Char('<')) {
            const QStringRef rest = html.midRef(i, 8);
            if (rest.startsWith(QLatin1String("<style"), Qt::CaseInsensitive)) inStyle = true;
            if (rest.startsWith(QLatin1String("</style"), Qt::CaseInsensitive)) inStyle = false;
            // block boundaries become spaces
            if (rest.startsWith(QLatin1String("</p")) || rest.startsWith(QLatin1String("<br")) || rest.startsWith(QLatin1String("<li"))
                    || rest.startsWith(QLatin1String("</h")) || rest.startsWith(QLatin1String("</pre")) || rest.startsWith(QLatin1String("</blockquote")))
                out += QLatin1Char(' ');
            inTag = true;
            continue;
        }
        if (inStyle)
            continue;
        if (c == QLatin1Char('&')) {
            const int semi = html.indexOf(QLatin1Char(';'), i);
            if (semi > i && semi - i <= 8) {
                const QStringRef ent = html.midRef(i + 1, semi - i - 1);
                QChar r;
                if (ent == QLatin1String("amp")) r = QLatin1Char('&');
                else if (ent == QLatin1String("lt")) r = QLatin1Char('<');
                else if (ent == QLatin1String("gt")) r = QLatin1Char('>');
                else if (ent == QLatin1String("quot")) r = QLatin1Char('"');
                else if (ent == QLatin1String("apos") || ent == QLatin1String("#39")) r = QLatin1Char('\'');
                else if (ent == QLatin1String("nbsp")) r = QLatin1Char(' ');
                else if (ent.startsWith(QLatin1Char('#'))) {
                    bool ok = false;
                    const uint code = ent.startsWith(QLatin1String("#x")) || ent.startsWith(QLatin1String("#X"))
                            ? ent.mid(2).toString().toUInt(&ok, 16) : ent.mid(1).toString().toUInt(&ok, 10);
                    if (ok && code > 0) {
                        out += QString::fromUcs4(&code, 1);
                        i = semi;
                        continue;
                    }
                }
                if (!r.isNull()) {
                    out += r;
                    i = semi;
                    continue;
                }
            }
        }
        out += c;
    }
    return out.simplified();
}

QString Markdown::plain(const QString &markdown, int maxLength) const
{
    const QString key = QString::number(maxLength) + QLatin1Char('|') + markdown;
    if (const QString *hit = m_plainCache.object(key))
        return *hit;
    QString t = stripHtml(toHtml(markdown));
    if (maxLength > 0 && t.size() > maxLength)
        t = t.left(maxLength - 1) + QChar(0x2026);
    m_plainCache.insert(key, new QString(t), 1);
    return t;
}
