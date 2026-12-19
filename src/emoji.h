#ifndef THREADFISH_EMOJI_H
#define THREADFISH_EMOJI_H

#include <QString>

// Colour emoji as small pictures (emoji/<code points>.png, Noto Emoji). Qt 5.6
// can't draw Sailfish's colour emoji font and falls back to the outline one.
class Emoji
{
public:
    static void setDir(const QString &dir);     // also (re)reads the list of pictures
    // Plain text -> StyledText with the emoji as <img>, rest escaped.
    // Empty when there is no emoji in it (show the plain text then).
    static QString toStyled(const QString &plain, int px);
    // The same inside finished HTML: only between tags, never in <style>.
    static QString inHtml(const QString &html, int px);
    // Picture of one emoji, empty if there is none.
    static QString url(const QString &emoji);
};

#endif
