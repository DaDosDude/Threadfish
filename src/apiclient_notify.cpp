#include "apiclient.h"
#include "markdown.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSettings>
#include <QStandardPaths>

// Notifications on the phone, for every account with a login. The running app
// and the background check (THREADFISH_CHECK=1, started by a systemd
// timer) use this same code and the same list of what was already reported.

static const int kMaxSeen = 300;

struct ApiClient::NotifyRound
{
    Ctx ctx;
    QString key;            // settings prefix of the account
    QString name;           // user@instance
    bool silent;            // only remember (this account is on screen)
    QVariantList found;     // {uid, group: inbox|mod, summary, body, target}
    int other;              // unread on PieFed that it won't show to apps; -1 = unknown
    int unread;             // replies, mentions, messages; -1 = the server didn't answer
    int activity;           // PieFed: the rest of what its list shows
    int pending;
    std::function<void()> done;
};

QString ApiClient::backgroundMarker()
{
    // systemd looks at this file (harbour-threadfish-check.service): without it
    // the timer starts nothing.
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
           + QStringLiteral("/org.threadfish/harbour-threadfish/background-check");
}

void ApiClient::setNotifyOptions(bool enabled, bool whenClosed, int minutes)
{
    QSettings s;
    s.setValue(QStringLiteral("notify/enabled"), enabled);
    s.setValue(QStringLiteral("notify/minutes"), minutes);
    QFile marker(backgroundMarker());
    if (enabled && whenClosed) {
        QDir().mkpath(QFileInfo(marker).absolutePath());
        if (!marker.exists() && marker.open(QIODevice::WriteOnly))
            marker.close();
    } else if (marker.exists()) {
        marker.remove();
    }
}

// The app checks on its own timer while it runs, so the background check only
// acts when the last one is long enough ago.
bool ApiClient::notifyCheckDue()
{
    QSettings s;
    if (!s.value(QStringLiteral("notify/enabled"), false).toBool())
        return false;
    const qint64 last = s.value(QStringLiteral("notify/lastCheck"), 0).toLongLong();
    const qint64 now = QDateTime::currentMSecsSinceEpoch() / 1000;
    return last > now || now - last >= qMax(1, s.value(QStringLiteral("notify/minutes"), 15).toInt()) * 60 - 90;
}

void ApiClient::checkNotifications(bool appActive)
{
    runNotifyCheck(appActive, std::function<void()>());
}

void ApiClient::runNotifyCheck(bool appActive, const std::function<void()> &done)
{
    QSettings().setValue(QStringLiteral("notify/lastCheck"), QDateTime::currentMSecsSinceEpoch() / 1000);
    QSharedPointer<int> left(new int(1));
    auto one = [left, done]() { if (--*left == 0 && done) done(); };
    for (int i = 0; i < m_accounts.size(); ++i) {
        const QVariantMap a = m_accounts.at(i).toMap();
        const QString token = a.value(QStringLiteral("token")).toString();
        if (token.isEmpty())
            continue;
        QSharedPointer<NotifyRound> r(new NotifyRound);
        r->ctx.be = BackendPtr(backendFor(a));
        r->ctx.base = baseUrl(a.value(QStringLiteral("instance")).toString());
        r->ctx.token = token;
        r->ctx.generation = m_generation;
        r->ctx.quiet = true;            // an expired login elsewhere is no reason to interrupt
        r->key = accountKeyOf(a);
        r->name = a.value(QStringLiteral("username")).toString() + QLatin1Char('@') + a.value(QStringLiteral("instance")).toString();
        r->silent = appActive && i == m_current;
        r->other = -1;
        r->unread = -1;
        r->activity = 0;
        r->pending = 1;
        r->done = one;
        ++*left;
        notifyAccount(r);
    }
    one();
}

static QString excerpt(const QString &text)
{
    static Markdown md;
    return md.plain(text, 200);
}

static QVariantMap entry(const QString &uid, const char *group, const QString &summary, const QString &body, const QString &target)
{
    QVariantMap m;
    m.insert(QStringLiteral("uid"), uid);
    m.insert(QStringLiteral("group"), QString::fromLatin1(group));
    m.insert(QStringLiteral("summary"), summary);
    m.insert(QStringLiteral("body"), body);
    m.insert(QStringLiteral("target"), target);
    return m;
}

void ApiClient::notifyAccount(const QSharedPointer<NotifyRound> &r)
{
    auto finish = [this, r]() { if (--r->pending == 0) { notifyFinish(r); r->done(); } };
    auto fetch = [this, r, finish](const ApiCall &call, const std::function<void(const QString &, const QJsonObject &)> &use) {
        if (call.isNull())
            return;
        ++r->pending;
        sendWith(r->ctx, call, [use, finish](const QString &e, const QJsonObject &o) { use(e, o); finish(); });
    };
    // one kind of unread inbox items
    auto inbox = [r, fetch](const QString &kind) {
        fetch(r->ctx.be->listInbox(kind, QString(), true), [r, kind](const QString &e, const QJsonObject &o) {
            if (!e.isEmpty())
                return;
            const QVariantList items = r->ctx.be->normInbox(o, kind);
            for (const QVariant &v : items) {
                const QVariantMap n = v.toMap();
                if (n.value(QStringLiteral("read")).toBool())
                    continue;
                const QVariantMap what = n.value(kind == QLatin1String("message") ? QStringLiteral("message") : QStringLiteral("comment")).toMap();
                const QString who = (kind == QLatin1String("activity") ? n : what).value(QStringLiteral("creator")).toMap().value(QStringLiteral("name")).toString();
                const QString post = n.value(QStringLiteral("post")).toMap().value(QStringLiteral("title")).toString();
                QString summary, body = excerpt(what.value(QStringLiteral("body")).toString());
                if (kind == QLatin1String("message"))
                    summary = tr("Message from %1").arg(who);
                else if (kind == QLatin1String("reply"))
                    summary = tr("%1 replied").arg(who);
                else if (kind == QLatin1String("mention"))
                    summary = tr("%1 mentioned you").arg(who);
                else switch (n.value(QStringLiteral("type")).toInt()) {     // PieFed's NOTIF_* numbers
                    case 3: summary = tr("%1 commented on a post").arg(who); break;
                    case 4: summary = tr("%1 replied").arg(who); break;
                    case 6: summary = tr("%1 mentioned you").arg(who); if (body.isEmpty()) body = post; break;
                    case 1: summary = tr("New post in %1").arg(n.value(QStringLiteral("community")).toMap().value(QStringLiteral("name")).toString()); body = post; break;
                    case 0: summary = tr("%1 posted").arg(who); body = post; break;
                    default: summary = tr("New post"); body = post; break;
                }
                r->found.append(entry(kind + QLatin1Char(':') + n.value(QStringLiteral("id")).toString(), "inbox", summary, body,
                                      QStringLiteral("inbox:") + kind));
            }
            if (kind == QLatin1String("activity"))
                r->activity = activityOnly(items);
            if (kind == QLatin1String("activity"))      // fits on one page: the rest is what apps don't get to see
                r->other = items.size() < 20 ? qMax(0, o.value(QLatin1String("counts")).toObject().value(QLatin1String("unread")).toInt() - items.size()) : -1;
        });
    };

    // Counts first: most of the time there is nothing and one small request is enough.
    fetch(r->ctx.be->unreadCount(), [r, inbox](const QString &e, const QJsonObject &o) {
        if (!e.isEmpty())
            return;
        const QVariantMap u = r->ctx.be->normUnread(o);
        const bool split = u.contains(QStringLiteral("replies"));       // Lemmy 1.x only has a total
        const bool any = u.value(QStringLiteral("total")).toInt() > 0;
        r->unread = qMax(r->unread, u.value(QStringLiteral("total")).toInt());
        if (split ? u.value(QStringLiteral("messages")).toInt() > 0 : any)
            inbox(QStringLiteral("message"));
        if (!r->ctx.be->notificationCount().isNull())
            return;                                                      // PieFed: the activity list below has these
        if (split ? u.value(QStringLiteral("replies")).toInt() > 0 : any)
            inbox(QStringLiteral("reply"));
        if (split ? u.value(QStringLiteral("mentions")).toInt() > 0 : any)
            inbox(QStringLiteral("mention"));
    });
    if (!r->ctx.be->notificationCount().isNull()) {
        fetch(r->ctx.be->notificationCount(), [inbox](const QString &e, const QJsonObject &o) {
            if (e.isEmpty() && o.value(QLatin1String("count")).toInt() > 0)
                inbox(QStringLiteral("activity"));
            else if (e == QLatin1String("http_404") || e == QLatin1String("http_405")) {     // an older PieFed
                inbox(QStringLiteral("reply"));
                inbox(QStringLiteral("mention"));
            }
        });
    }

    // Moderators and admins; the role is remembered from the last time the account was used.
    const QString role = QSettings().value(QStringLiteral("account/%1/role").arg(r->key)).toString();
    if (role == QLatin1String("mod") || role == QLatin1String("admin")) {
        const QStringList kinds = QStringList() << QStringLiteral("post") << QStringLiteral("comment");
        for (const QString &kind : kinds) {
            fetch(r->ctx.be->listReports(kind, QString(), true, 0), [r, kind](const QString &e, const QJsonObject &o) {
                if (!e.isEmpty())
                    return;
                for (const QVariant &v : r->ctx.be->normReports(o, kind)) {
                    const QVariantMap m = v.toMap();
                    if (m.value(QStringLiteral("resolved")).toBool())
                        continue;
                    const QString reason = m.value(QStringLiteral("reason")).toString();
                    const QString about = kind == QLatin1String("post") ? m.value(QStringLiteral("post")).toMap().value(QStringLiteral("title")).toString()
                                                                        : excerpt(m.value(QStringLiteral("comment")).toMap().value(QStringLiteral("body")).toString());
                    r->found.append(entry(QStringLiteral("report:%1:%2").arg(m.value(QStringLiteral("kind")).toString(), m.value(QStringLiteral("id")).toString()), "mod",
                                          kind == QLatin1String("post") ? tr("Post reported") : tr("Comment reported"),
                                          reason.isEmpty() ? about : reason + QStringLiteral(" · ") + about, QStringLiteral("modtools")));
                }
            });
        }
    }
    if (role == QLatin1String("admin")) {
        fetch(r->ctx.be->listRegistrations(QString(), true), [r](const QString &e, const QJsonObject &o) {
            if (!e.isEmpty())
                return;
            for (const QVariant &v : r->ctx.be->normRegistrations(o)) {
                const QVariantMap m = v.toMap();
                if (m.value(QStringLiteral("status")).toString() == QLatin1String("pending"))
                    r->found.append(entry(QStringLiteral("registration:") + m.value(QStringLiteral("id")).toString(), "mod",
                                          tr("New registration: %1").arg(m.value(QStringLiteral("name")).toString()),
                                          excerpt(m.value(QStringLiteral("answer")).toString()), QStringLiteral("modtools")));
            }
        });
    }
    finish();
}

void ApiClient::notifyFinish(const QSharedPointer<NotifyRound> &r)
{
    QSettings s;
    const QString seenKey = QStringLiteral("account/%1/notifySeen").arg(r->key);
    const QString otherKey = QStringLiteral("account/%1/notifyOther").arg(r->key);
    const bool first = !s.contains(seenKey);        // nothing to compare with yet: don't report the whole backlog
    const QStringList before = s.value(seenKey).toStringList();

    QStringList seen;
    QList<QVariantMap> fresh;
    for (const QVariant &v : r->found) {
        const QVariantMap m = v.toMap();
        const QString uid = m.value(QStringLiteral("uid")).toString();
        if (seen.contains(uid))                     // Lemmy 1.x: both report kinds can come in one list
            continue;
        seen.append(uid);
        if (!before.contains(uid))
            fresh.append(m);
    }
    for (const QString &uid : before)               // a failed request must not make old ones new again
        if (seen.size() < kMaxSeen && !seen.contains(uid))
            seen.append(uid);
    const int otherBefore = s.value(otherKey, 0).toInt();
    s.setValue(seenKey, seen);
    if (r->unread >= 0) {
        s.setValue(QStringLiteral("account/%1/unread").arg(r->key), r->unread + r->activity);
        emit unreadAllChanged();
    }
    if (r->other >= 0)
        s.setValue(otherKey, r->other);
    if (first || r->silent || !s.value(QStringLiteral("notify/enabled"), true).toBool())
        return;

    const bool severalAccounts = m_accounts.size() > 1;
    auto publish = [this, r, severalAccounts](const QString &summary, const QString &body, const QString &target) {
        emit notification(r->key, summary, severalAccounts && !body.isEmpty() ? body + QLatin1Char('\n') + r->name : body.isEmpty() ? r->name : body, target);
    };
    const QStringList groups = QStringList() << QStringLiteral("inbox") << QStringLiteral("mod");
    for (const QString &group : groups) {
        QList<QVariantMap> mine;
        for (const QVariantMap &m : fresh)
            if (m.value(QStringLiteral("group")).toString() == group)
                mine.append(m);
        if (mine.size() > 3) {                      // many at once: one line for all
            const bool mod = group == QLatin1String("mod");
            publish(mod ? tr("%1 new items for moderators").arg(mine.size()) : tr("%1 new notifications").arg(mine.size()), QString(),
                    mod ? QStringLiteral("modtools") : r->ctx.be->notificationCount().isNull() ? QStringLiteral("inbox:reply") : QStringLiteral("inbox:activity"));
            continue;
        }
        for (const QVariantMap &m : mine)
            publish(m.value(QStringLiteral("summary")).toString(), m.value(QStringLiteral("body")).toString(), m.value(QStringLiteral("target")).toString());
    }
    // PieFed counts these but doesn't hand them to apps (a ban, a new follower, becoming a moderator).
    if (fresh.isEmpty() && r->other > otherBefore)
        publish(tr("New notification on %1").arg(r->name), tr("PieFed only shows this kind on its website"), QStringLiteral("inbox:activity"));
}

QVariantMap ApiClient::unreadAll() const
{
    QSettings s;
    int total = 0, with = 0, all = 0;
    QVariantList each;          // in the order of accounts
    for (const QVariant &v : m_accounts) {
        const QVariantMap a = v.toMap();
        if (a.value(QStringLiteral("token")).toString().isEmpty()) {
            each.append(0);
            continue;
        }
        const int n = s.value(QStringLiteral("account/%1/unread").arg(accountKeyOf(a)), 0).toInt();
        ++all;
        each.append(n);
        total += n;
        with += n > 0 ? 1 : 0;
    }
    QVariantMap m;
    m.insert(QStringLiteral("total"), total);
    m.insert(QStringLiteral("accounts"), with);
    m.insert(QStringLiteral("checked"), all);
    m.insert(QStringLiteral("each"), each);
    return m;
}

// A tap on a notification: make that account the current one.
bool ApiClient::switchToAccountKey(const QString &key)
{
    for (int i = 0; i < m_accounts.size(); ++i) {
        if (accountKeyOf(m_accounts.at(i).toMap()) != key)
            continue;
        if (i == m_current)
            return false;
        switchAccount(i);
        return true;
    }
    return false;
}
