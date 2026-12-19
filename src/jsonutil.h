#ifndef THREADFISH_JSONUTIL_H
#define THREADFISH_JSONUTIL_H

#include <QJsonObject>
#include <QString>

// ---------------------------------------------------------------------------
// Small JSON helpers (Qt 5.6 has no QJsonValue::toString(default) overloads
// that treat null gracefully in every case, so keep it explicit).
// ---------------------------------------------------------------------------
static inline QString str(const QJsonObject &o, const char *k)
{
    const QJsonValue v = o.value(QLatin1String(k));
    return v.isString() ? v.toString() : QString();
}
static inline int num(const QJsonObject &o, const char *k)
{
    return o.value(QLatin1String(k)).toInt(0);
}
static inline bool flag(const QJsonObject &o, const char *k)
{
    return o.value(QLatin1String(k)).toBool(false);
}
static inline QJsonObject obj(const QJsonObject &o, const char *k)
{
    return o.value(QLatin1String(k)).toObject();
}
static inline QString nonEmpty(const QString &a, const QString &b)
{
    return a.isEmpty() ? b : a;
}

#endif
