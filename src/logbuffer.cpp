#include "logbuffer.h"

#include <QDateTime>
#include <QMutex>
#include <QMutexLocker>
#include <QRegularExpression>

namespace {
const int kMaxLines = 400;
QStringList g_lines;
QMutex g_mutex;
QtMessageHandler g_previous = nullptr;

void handler(QtMsgType type, const QMessageLogContext &context, const QString &msg)
{
    const char *level = type == QtDebugMsg ? "D" : type == QtInfoMsg ? "I" : type == QtWarningMsg ? "W"
                      : type == QtCriticalMsg ? "C" : "F";
    {
        QMutexLocker lock(&g_mutex);
        g_lines << QDateTime::currentDateTime().toString(QStringLiteral("HH:mm:ss")) + QLatin1Char(' ')
                   + QLatin1String(level) + QLatin1Char(' ') + msg;
        while (g_lines.size() > kMaxLines)
            g_lines.removeFirst();
    }
    if (g_previous)
        g_previous(type, context, msg);
}
}

LogBuffer::LogBuffer(QObject *parent)
    : QObject(parent)
{
}

void LogBuffer::install()
{
    static bool done = false;
    if (done)
        return;
    done = true;
    g_previous = qInstallMessageHandler(handler);
}

QString LogBuffer::scrub(const QString &line)
{
    QString s = line;
    // user:password@ in addresses
    static const QRegularExpression userInfo(QStringLiteral("(\\w+://)[^/\\s@]+@"));
    s.replace(userInfo, QStringLiteral("\\1***@"));
    // key=value pairs and JSON fields that carry secrets
    static const QRegularExpression pairs(
        QStringLiteral("((?:api_?key|apikey|password|passwd|pass|token|jwt|secret|session_?id|sid|totp\\w*|auth\\w*)\"?\\s*[:=]\\s*\"?)"
                       "[^\"&\\s,;}]+"),
        QRegularExpression::CaseInsensitiveOption);
    s.replace(pairs, QStringLiteral("\\1***"));
    // Header style: Authorization: Bearer …, Cookie: jwt=…
    static const QRegularExpression headers(QStringLiteral("((?:X-Api-Key|Authorization|Cookie)\\s*:\\s*)\\S.*"),
                                            QRegularExpression::CaseInsensitiveOption);
    s.replace(headers, QStringLiteral("\\1***"));
    // Query strings: dropped altogether (they may hold anything)
    static const QRegularExpression query(QStringLiteral("(\\w+://[^\\s?]+)\\?\\S*"));
    s.replace(query, QStringLiteral("\\1?…"));
    return s;
}

QString LogBuffer::text(const QString &header) const
{
    QStringList out;
    if (!header.isEmpty())
        out << header;
    QMutexLocker lock(&g_mutex);
    for (const QString &l : g_lines)
        out << scrub(l);
    return out.join(QLatin1Char('\n'));
}
