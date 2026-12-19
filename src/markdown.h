#ifndef THREADFISH_MARKDOWN_H
#define THREADFISH_MARKDOWN_H

#include <QCache>
#include <QObject>
#include <QString>
#include <QVariantList>

#include "emoji.h"

// Lemmy/PieFed markdown -> the HTML subset QML's Text (RichText) renders.
class Markdown : public QObject
{
    Q_OBJECT
public:
    explicit Markdown(QObject *parent = 0)
        : QObject(parent), m_blockCache(3000), m_plainCache(3000) {}

    // Whole text as one HTML string (spoilers rendered as quotes).
    Q_INVOKABLE QString toHtml(const QString &markdown, const QString &linkColor = QString()) const;
    // Split into [{type:"html", html}, {type:"spoiler", title, html},
    // {type:"image", src, alt, link}] so the UI can render spoilers as
    // tap-to-reveal blocks and images as asynchronously loaded items.
    // Images inside spoilers stay links.
    // emojiPx > 0: emoji become pictures of that size.
    Q_INVOKABLE QVariantList blocks(const QString &markdown, const QString &linkColor = QString(), int emojiPx = 0) const;
    // Plain text with emoji as pictures (StyledText), "" when it has none.
    Q_INVOKABLE QString emojify(const QString &plain, int px) const { return Emoji::toStyled(plain, px); }
    Q_INVOKABLE QString emojiUrl(const QString &emoji) const { return Emoji::url(emoji); }
    // First image URL in the text (for posts whose image lives in the body).
    Q_INVOKABLE QString firstImage(const QString &markdown) const;
    Q_INVOKABLE QString plain(const QString &markdown, int maxLength = 200) const;

    static QString render(const QString &markdown, const QString &linkColor);
    // md4c HTML, no <style>. Inline images become links unless keepImages
    // (Text would fetch them synchronously; blocks() shows them as items).
    static QString renderBody(const QString &markdown, bool keepImages = false);
    static QString styleHeader(const QString &linkColor);
    static QString linkifyFediverse(const QString &markdown);

private:
    QVariantList buildBlocks(const QString &markdown, const QString &linkColor, int emojiPx) const;
    // Rendering is cheap but repeats every time a row is re-created while
    // scrolling; keep recent results (counted in entries).
    mutable QCache<QString, QVariantList> m_blockCache;
    mutable QCache<QString, QString> m_plainCache;
};

#endif
