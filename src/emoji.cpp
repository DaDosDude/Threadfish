#include "emoji.h"

#include <QDir>
#include <QSet>
#include <QStringList>
#include <QUrl>

static QString s_dir;
static QSet<QString> s_names;       // "1f44d-1f3fd"
static QSet<uint> s_first;          // first code point of each

void Emoji::setDir(const QString &dir)
{
    s_dir = dir;
    s_names.clear();
    s_first.clear();
    for (const QString &f : QDir(dir).entryList(QStringList() << QStringLiteral("*.png"), QDir::Files)) {
        const QString n = f.left(f.size() - 4);
        s_names.insert(n);
        s_first.insert(n.section(QLatin1Char('-'), 0, 0).toUInt(0, 16));
    }
}

static uint codePoint(const QString &s, int i, int *len)
{
    if (s.at(i).isHighSurrogate() && i + 1 < s.size() && s.at(i + 1).isLowSurrogate()) {
        *len = 2;
        return QChar::surrogateToUcs4(s.at(i), s.at(i + 1));
    }
    *len = 1;
    return s.at(i).unicode();
}

// Below U+2600 most of these are ordinary characters (digits, ©, arrows) that
// only become emoji with a variation selector; these few are emoji on their own.
static bool emojiByDefault(uint c)
{
    return c >= 0x2600 || c == 0x231a || c == 0x231b || (c >= 0x23e9 && c <= 0x23ec)
            || c == 0x23f0 || c == 0x23f3 || c == 0x25fd || c == 0x25fe;
}

// Longest emoji starting at i: its length in QChars (0 = none) and its name.
static int matchAt(const QString &s, int i, QString *name)
{
    int len = 0;
    const uint first = codePoint(s, i, &len);
    if (!s_first.contains(first))
        return 0;
    QString key = QString::number(first, 16);
    int pos = i + len, best = 0;
    const ushort next = pos < s.size() ? s.at(pos).unicode() : 0;
    if (next == 0xfe0e)                 // "show as text"
        return 0;
    if (s_names.contains(key) && (emojiByDefault(first) || next == 0xfe0f)) {
        best = len;
        *name = key;
    }
    for (int n = 0; n < 10 && pos < s.size(); ++n) {
        const uint c = codePoint(s, pos, &len);
        pos += len;
        if (c == 0xfe0f) {              // not part of the file names
            if (best && pos - len == i + best)
                best += len;
            continue;
        }
        const bool joins = c == 0x200d || c == 0x20e3 || (c >= 0x1f3fb && c <= 0x1f3ff)
                || (c >= 0x1f1e6 && c <= 0x1f1ff) || (c >= 0xe0020 && c <= 0xe007f) || key.endsWith(QLatin1String("200d"));
        if (!joins)
            break;
        key += QLatin1Char('-') + QString::number(c, 16);
        if (s_names.contains(key)) {
            best = pos - i;
            *name = key;
        }
    }
    if (best && i + best < s.size() && s.at(i + best).unicode() == 0xfe0f)
        ++best;
    return best;
}

static bool mayHaveEmoji(const QString &s)
{
    for (const QChar &c : s)
        if (c.unicode() >= 0x203c)
            return true;
    return false;
}

// Sizes as attributes for both StyledText and RichText; "style" is RichText's.
static QString img(const QString &name, int px)
{
    return QStringLiteral("<img src=\"%1\" width=\"%2\" height=\"%2\" align=\"middle\" style=\"vertical-align:middle\">")
            .arg(QUrl::fromLocalFile(s_dir + QLatin1Char('/') + name + QStringLiteral(".png")).toString()).arg(px);
}

QString Emoji::toStyled(const QString &plain, int px)
{
    if (s_names.isEmpty() || !mayHaveEmoji(plain))
        return QString();
    QString out, run, name;
    bool found = false;
    for (int i = 0; i < plain.size(); ) {
        const int n = matchAt(plain, i, &name);
        if (!n) {
            run += plain.at(i++);
            continue;
        }
        found = true;
        out += run.toHtmlEscaped() + img(name, px);
        run.clear();
        i += n;
    }
    if (!found)
        return QString();
    out += run.toHtmlEscaped();
    return out.replace(QLatin1Char('\n'), QLatin1String("<br>"));
}

QString Emoji::inHtml(const QString &html, int px)
{
    if (px <= 0 || s_names.isEmpty() || !mayHaveEmoji(html))
        return html;
    QString out, name;
    out.reserve(html.size() + 128);
    bool inStyle = false;
    for (int i = 0; i < html.size(); ) {
        if (html.at(i) == QLatin1Char('<')) {
            int end = html.indexOf(QLatin1Char('>'), i);
            if (end < 0)
                end = html.size() - 1;
            const QString tag = html.mid(i, end - i + 1);
            if (tag.startsWith(QLatin1String("<style"), Qt::CaseInsensitive)) inStyle = true;
            else if (tag.startsWith(QLatin1String("</style"), Qt::CaseInsensitive)) inStyle = false;
            out += tag;
            i = end + 1;
            continue;
        }
        const int n = inStyle ? 0 : matchAt(html, i, &name);
        if (!n) {
            out += html.at(i++);
            continue;
        }
        out += img(name, px);
        i += n;
    }
    return out;
}

QString Emoji::url(const QString &emoji)
{
    QString name;
    if (emoji.isEmpty() || !matchAt(emoji, 0, &name))
        return QString();
    return QUrl::fromLocalFile(s_dir + QLatin1Char('/') + name + QStringLiteral(".png")).toString();
}
