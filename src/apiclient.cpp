#include "apiclient.h"
#include "tokenstore.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHttpMultiPart>
#include <QImage>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMimeDatabase>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QBuffer>
#include <QCryptographicHash>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

static const int kTimeoutMs = 30000;
static const int kUploadTimeoutMs = 120000;
static QString avatarPath(const QString &accountKey);
static const char kUserAgent[] = "Threadfish/" APP_VERSION " (Sailfish OS; Lemmy/PieFed client)";

ApiClient::ApiClient(QObject *parent, bool background)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this))
    , m_background(background)
    , m_engine(0)
    , m_current(-1)
    , m_generation(0)
    , m_store(TokenStore::create())
    , m_tokensLoaded(false)
    , m_tokensSaved(false)
    , m_tokenRetry(new QTimer(this))
{
    m_tokenRetry->setInterval(20000);
    connect(m_tokenRetry, &QTimer::timeout, this, [this]() { unlockTokens(false); });
    loadAccounts();
}

ApiClient::~ApiClient()
{
}

// "https://Retrofed.com/c/foo" -> "retrofed.com", "@dos@retrofed.com" ->
// "retrofed.com". An explicit http:// is kept (LAN testing).
QString ApiClient::normaliseInstance(const QString &input)
{
    QString s = input.trimmed();
    if (s.startsWith(QLatin1Char('@')) || s.startsWith(QLatin1Char('!')))
        s = s.mid(s.indexOf(QLatin1Char('@'), 1) + 1);
    const bool plainHttp = s.startsWith(QLatin1String("http://"), Qt::CaseInsensitive);
    if (!s.contains(QLatin1String("://")))
        s.prepend(QStringLiteral("https://"));
    const QUrl u(s);
    QString host = u.host().toLower();
    if (host.isEmpty())
        return QString();
    if (u.port() > 0)
        host += QLatin1Char(':') + QString::number(u.port());
    return plainHttp ? QStringLiteral("http://") + host : host;
}

QString ApiClient::baseUrl(const QString &instance)
{
    if (instance.startsWith(QLatin1String("http://")))
        return instance;
    return QStringLiteral("https://") + instance;
}

QString ApiClient::accountKeyOf(const QVariantMap &a)
{
    QString k = a.value(QStringLiteral("instance")).toString() + QLatin1Char('|')
                + a.value(QStringLiteral("username")).toString().toLower();
    return k.replace(QLatin1Char('/'), QLatin1Char('_'));
}

QVariant ApiClient::accountValue(const QString &key, const QVariant &fallback) const
{
    return QSettings().value(QStringLiteral("account/%1/%2").arg(accountKeyOf(m_account), key), fallback);
}

// Values from QML arrive as QJSValue-wrapped variants, which QSettings and
// QJsonDocument cannot serialise; unwrap to plain QVariant lists/maps.
static QVariant plain(const QVariant &v)
{
    if (v.userType() == qMetaTypeId<QJSValue>())
        return v.value<QJSValue>().toVariant();
    return v;
}

void ApiClient::setAccountValue(const QString &key, const QVariant &value)
{
    QSettings().setValue(QStringLiteral("account/%1/%2").arg(accountKeyOf(m_account), key), plain(value));
}

static QString cachePath(const QString &accountKey, const QString &key)
{
    const QByteArray h = QCryptographicHash::hash((accountKey + QLatin1Char('#') + key).toUtf8(),
                                                  QCryptographicHash::Sha1).toHex();
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/feeds");
    QDir().mkpath(dir);
    return dir + QLatin1Char('/') + QString::fromLatin1(h) + QStringLiteral(".json");
}

void ApiClient::cachePut(const QString &key, const QVariant &value)
{
    QFile f(cachePath(accountKeyOf(m_account), key));
    if (f.open(QIODevice::WriteOnly))
        f.write(QJsonDocument::fromVariant(plain(value)).toJson(QJsonDocument::Compact));
}

QVariant ApiClient::cacheGet(const QString &key) const
{
    QFile f(cachePath(accountKeyOf(m_account), key));
    if (!f.open(QIODevice::ReadOnly))
        return QVariant();
    return QJsonDocument::fromJson(f.readAll()).toVariant();
}

// ---------------------------------------------------------------------------
// Networking
// ---------------------------------------------------------------------------
static void armTimeout(QNetworkReply *r, int ms = kTimeoutMs)
{
    QTimer *t = new QTimer(r);
    t->setSingleShot(true);
    QObject::connect(t, &QTimer::timeout, r, &QNetworkReply::abort);
    t->start(ms);
}

QNetworkRequest ApiClient::makeRequest(const QUrl &url) const
{
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", kUserAgent);
    req.setRawHeader("Accept", "application/json");
    req.setAttribute(QNetworkRequest::FollowRedirectsAttribute, true);
    return req;
}

void ApiClient::getAbsolute(const QString &url, const std::function<void(const QString &, const QByteArray &)> &done)
{
    QNetworkReply *r = m_nam->get(makeRequest(QUrl(url)));
    armTimeout(r);
    connect(r, &QNetworkReply::finished, this, [r, done]() {
        r->deleteLater();
        const int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = r->readAll();
        if (status == 0)
            done(r->errorString(), QByteArray());
        else if (status != 200)
            done(Backend::errorFromBody(body, status), body);
        else
            done(QString(), body);
    });
}

ApiClient::Ctx ApiClient::current() const
{
    Ctx c;
    c.be = m_backend;
    c.base = ready() ? baseUrl(instance()) : QString();
    c.token = m_account.value(QStringLiteral("token")).toString();
    c.generation = m_generation;
    return c;
}

void ApiClient::send(const ApiCall &call, const Handler &done)
{
    sendWith(current(), call, done);
}

void ApiClient::sendWith(const Ctx &ctx, const ApiCall &call, const Handler &done)
{
    if (ctx.be.isNull()) {
        done(QStringLiteral("no_instance"), QJsonObject());
        return;
    }
    QUrl url(ctx.base + ctx.be->apiRoot() + call.path);
    if (!call.query.isEmpty())
        url.setQuery(call.query);

    QNetworkRequest req = makeRequest(url);
    // Lemmy v3/v4 and PieFed all take a Bearer JWT.
    if (!ctx.token.isEmpty())
        req.setRawHeader("Authorization", "Bearer " + ctx.token.toUtf8());

    QNetworkReply *r = 0;
    const QByteArray payload = QJsonDocument(call.body).toJson(QJsonDocument::Compact);
    if (call.method == QLatin1String("GET")) {
        r = m_nam->get(req);
    } else {
        req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        if (call.method == QLatin1String("PUT")) {
            r = m_nam->put(req, payload);
        } else if (call.method == QLatin1String("DELETE")) {
            // Lemmy v4 DELETE carries a JSON body; Qt 5.6 needs a QIODevice.
            QBuffer *buf = new QBuffer;
            buf->setData(payload);
            buf->open(QIODevice::ReadOnly);
            r = m_nam->sendCustomRequest(req, "DELETE", buf);
            buf->setParent(r);
        } else {
            r = m_nam->post(req, payload);
        }
    }
    armTimeout(r);

    const bool quiet = ctx.quiet;
    connect(r, &QNetworkReply::finished, this, [this, r, done, quiet]() {
        r->deleteLater();
        const int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = r->readAll();
        if (status == 0) {
            done(r->error() == QNetworkReply::OperationCanceledError ? QStringLiteral("timeout") : r->errorString(),
                 QJsonObject());
            return;
        }
        if (status < 200 || status >= 300) {
            const QString err = Backend::errorFromBody(body, status);
            if (!quiet && (status == 401 || err == QLatin1String("not_logged_in") || err == QLatin1String("incorrect_token")))
                emit authExpired();
            done(err, QJsonObject());
            return;
        }
        // Done, with nothing to say: no body, or PieFed's "null" (approving a registration).
        // Qt doesn't read a lone null as JSON, so that looked like a failure.
        if (body.trimmed().isEmpty() || body.trimmed() == "null") {
            done(QString(), QJsonObject());
            return;
        }
        QJsonParseError pe;
        const QJsonDocument doc = QJsonDocument::fromJson(body, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            done(QStringLiteral("bad_json: ") + pe.errorString(), QJsonObject());
            return;
        }
        done(QString(), doc.object());
    });
}

// Standard request -> normalise -> JS callback. Replies for a previous
// account (generation changed) are dropped.
void ApiClient::run(const ApiCall &call, const QJSValue &cb, const BeConverter &conv)
{
    if (!guard(cb))
        return;
    const Ctx ctx = current();
    sendWith(ctx, call, [this, ctx, cb, conv](const QString &e, const QJsonObject &r) {
        if (ctx.generation != m_generation)
            return;
        if (!e.isEmpty()) {
            reply(cb, e);
            return;
        }
        reply(cb, QString(), conv ? conv(ctx.be.data(), r) : QVariant(true));
    });
}

// ---------------------------------------------------------------------------
// Extras by name (Backend::pfAction): PieFed's, and the moderator / admin requests and vote
// lists Lemmy has too. One call for all of them, safe on servers without one.
// ---------------------------------------------------------------------------
bool ApiClient::pfAvailable(const QString &action) const
{
    const Ctx ctx = current();
    return !ctx.be.isNull() && !ctx.be->pfAction(action, QVariantMap()).isNull() && !m_pfMissing.contains(action);
}

void ApiClient::pf(const QString &action, const QVariantMap &args, const QJSValue &cb)
{
    if (!guard(cb))
        return;
    const Ctx ctx = current();
    const ApiCall call = ctx.be.isNull() ? ApiCall() : ctx.be->pfAction(action, args);
    if (call.isNull() || m_pfMissing.contains(action)) {
        reply(cb, QStringLiteral("not_supported"));
        return;
    }
    sendWith(ctx, call, [this, ctx, cb, action](const QString &e, const QJsonObject &r) {
        if (ctx.generation != m_generation)
            return;
        if (e == QLatin1String("http_404") || e == QLatin1String("http_405")) {
            if (!m_pfMissing.contains(action)) {
                m_pfMissing.insert(action);
                ++m_pfRev;
                emit pfRevChanged();
            }
            reply(cb, QStringLiteral("not_supported"));
            return;
        }
        if (!e.isEmpty()) {
            reply(cb, e);
            return;
        }
        QVariantMap out = r.toVariantMap();
        if (r.value(QLatin1String("post_view")).isObject())
            out.insert(QStringLiteral("post"), ctx.be->normPost(r.value(QLatin1String("post_view")).toObject()));
        if (r.value(QLatin1String("comment_view")).isObject())
            out.insert(QStringLiteral("comment"), ctx.be->normComment(r.value(QLatin1String("comment_view")).toObject()));
        // who voted: PieFed and Lemmy 0.19 {post_likes|comment_likes: [{creator, score}]},
        // Lemmy 1.0 {items: [{creator, is_upvote}], next_page}
        const QJsonValue likes = r.contains(QLatin1String("post_likes")) ? r.value(QLatin1String("post_likes"))
                               : r.contains(QLatin1String("comment_likes")) ? r.value(QLatin1String("comment_likes"))
                               : action.endsWith(QLatin1String("_votes")) ? r.value(QLatin1String("items")) : QJsonValue();
        if (likes.isArray()) {
            QVariantList votes;
            for (const QJsonValue &v : likes.toArray()) {
                QVariantMap vote;
                const QJsonObject o = v.toObject();
                vote.insert(QStringLiteral("score"), o.contains(QLatin1String("is_upvote"))
                            ? (o.value(QLatin1String("is_upvote")).toBool() ? 1 : -1) : o.value(QLatin1String("score")).toInt());
                vote.insert(QStringLiteral("person"), ctx.be->normPerson(v.toObject().value(QLatin1String("creator")).toObject()));
                votes.append(vote);
            }
            out.insert(QStringLiteral("votes"), votes);
        }
        reply(cb, QString(), out);
    });
}

// ---------------------------------------------------------------------------
// Instance detection: /.well-known/nodeinfo -> nodeinfo 2.x -> software.name
// ---------------------------------------------------------------------------
void ApiClient::detect(const QString &instance, const DetectHandler &done)
{
    getAbsolute(baseUrl(instance) + QStringLiteral("/.well-known/nodeinfo"),
                [this, instance, done](const QString &err, const QByteArray &body) {
        QString href;
        if (err.isEmpty()) {
            const QJsonArray links = QJsonDocument::fromJson(body).object().value(QLatin1String("links")).toArray();
            for (const QJsonValue &l : links) {
                const QString h = l.toObject().value(QLatin1String("href")).toString();
                if (!h.isEmpty())
                    href = h;   // last one is usually the newest schema
            }
        }
        if (href.isEmpty()) {
            detectFallback(instance, done);
            return;
        }
        getAbsolute(href, [this, instance, done](const QString &err2, const QByteArray &body2) {
            const QJsonObject sw = QJsonDocument::fromJson(body2).object().value(QLatin1String("software")).toObject();
            const QString name = sw.value(QLatin1String("name")).toString().toLower();
            if (!err2.isEmpty() || name.isEmpty()) {
                detectFallback(instance, done);
                return;
            }
            done(QString(), name, sw.value(QLatin1String("version")).toString());
        });
    });
}

// Some instances block nodeinfo; probe the API roots directly.
void ApiClient::detectFallback(const QString &instance, const DetectHandler &done)
{
    getAbsolute(baseUrl(instance) + QStringLiteral("/api/alpha/site"),
                [this, instance, done](const QString &err, const QByteArray &body) {
        if (err.isEmpty()) {
            done(QString(), QStringLiteral("piefed"),
                 QJsonDocument::fromJson(body).object().value(QLatin1String("version")).toString());
            return;
        }
        getAbsolute(baseUrl(instance) + QStringLiteral("/api/v3/site"),
                    [done](const QString &err2, const QByteArray &body2) {
            if (!err2.isEmpty()) {
                done(QStringLiteral("unknown_instance"), QString(), QString());
                return;
            }
            done(QString(), QStringLiteral("lemmy"),
                 QJsonDocument::fromJson(body2).object().value(QLatin1String("version")).toString());
        });
    });
}

void ApiClient::detectInstance(const QString &input, const QJSValue &cb)
{
    const QString inst = normaliseInstance(input);
    if (inst.isEmpty()) {
        reply(cb, QStringLiteral("invalid_instance"));
        return;
    }
    detect(inst, [this, cb, inst](const QString &err, const QString &sw, const QString &ver) {
        QVariantMap m;
        m.insert(QStringLiteral("instance"), inst);
        m.insert(QStringLiteral("software"), sw);
        m.insert(QStringLiteral("version"), ver);
        QScopedPointer<Backend> probe(createBackend(sw, ver));
        m.insert(QStringLiteral("supported"), !probe.isNull());
        m.insert(QStringLiteral("api"), probe.isNull() ? QString() : probe->apiLabel());
        m.insert(QStringLiteral("supportsTotp"), probe.isNull() ? false : probe->supportsTotp());
        reply(cb, err, m);
    });
}

// ---------------------------------------------------------------------------
// Accounts
// ---------------------------------------------------------------------------
void ApiClient::addAccount(const QString &input, const QString &user, const QString &password,
                           const QString &totp, const QString &api, const QJSValue &cb)
{
    const QString inst = normaliseInstance(input);
    if (inst.isEmpty()) {
        reply(cb, QStringLiteral("invalid_instance"));
        return;
    }
    detect(inst, [this, inst, user, password, totp, api, cb](const QString &err, const QString &sw, const QString &ver) {
        if (!err.isEmpty()) {
            reply(cb, err);
            return;
        }
        BackendPtr be(createBackend(sw, ver, api));
        if (be.isNull()) {
            reply(cb, QStringLiteral("unsupported_software: ") + sw);
            return;
        }
        QVariantMap acc;
        acc.insert(QStringLiteral("instance"), inst);
        acc.insert(QStringLiteral("software"), sw);
        acc.insert(QStringLiteral("version"), ver);
        acc.insert(QStringLiteral("username"), user);
        acc.insert(QStringLiteral("api"), api);

        // Log in through a private context; the active account is untouched
        // until the login succeeds.
        Ctx ctx;
        ctx.be = be;
        ctx.base = baseUrl(inst);
        ctx.generation = -1;
        sendWith(ctx, be->login(user, password, totp), [this, acc, be, cb](const QString &e, const QJsonObject &resp) {
            const QString token = e.isEmpty() ? be->tokenFromLogin(resp) : QString();
            if (token.isEmpty()) {
                QString why = e;
                if (why.isEmpty())
                    why = resp.value(QLatin1String("verify_email_sent")).toBool()
                            ? QStringLiteral("email_not_verified") : QStringLiteral("registration_pending");
                reply(cb, why);
                return;
            }
            QVariantMap stored = acc;
            stored.insert(QStringLiteral("token"), token);
            int idx = -1;
            for (int i = 0; i < m_accounts.size(); ++i) {
                const QVariantMap a = m_accounts.at(i).toMap();
                if (a.value(QStringLiteral("instance")) == stored.value(QStringLiteral("instance"))
                        && a.value(QStringLiteral("username")).toString().compare(
                               stored.value(QStringLiteral("username")).toString(), Qt::CaseInsensitive) == 0)
                    idx = i;
            }
            if (idx < 0) {
                m_accounts.append(stored);
                idx = m_accounts.size() - 1;
            } else {
                m_accounts[idx] = stored;
            }
            m_current = idx;
            saveAccounts();
            emit accountsChanged();
            activate(stored);
            reply(cb, QString(), accounts().value(idx));
        });
    });
}

void ApiClient::browseAnonymously(const QString &input, const QString &api, const QJSValue &cb)
{
    const QString inst = normaliseInstance(input);
    if (inst.isEmpty()) {
        reply(cb, QStringLiteral("invalid_instance"));
        return;
    }
    detect(inst, [this, inst, api, cb](const QString &err, const QString &sw, const QString &ver) {
        if (!err.isEmpty()) {
            reply(cb, err);
            return;
        }
        QScopedPointer<Backend> probe(createBackend(sw, ver, api));
        if (probe.isNull()) {
            reply(cb, QStringLiteral("unsupported_software: ") + sw);
            return;
        }
        QVariantMap acc;
        acc.insert(QStringLiteral("instance"), inst);
        acc.insert(QStringLiteral("software"), sw);
        acc.insert(QStringLiteral("version"), ver);
        acc.insert(QStringLiteral("api"), api);
        m_current = -1;
        QSettings s;
        s.setValue(QStringLiteral("anonymous"), acc);
        s.setValue(QStringLiteral("current"), -1);
        activate(acc);
        reply(cb, QString(), acc);
    });
}

void ApiClient::switchAccount(int index)
{
    if (index < 0 || index >= m_accounts.size())
        return;
    m_current = index;
    QSettings().setValue(QStringLiteral("current"), index);
    activate(m_accounts.at(index).toMap());
}

void ApiClient::removeAccount(int index)
{
    if (index < 0 || index >= m_accounts.size())
        return;
    QFile::remove(avatarPath(accountKeyOf(m_accounts.at(index).toMap())));
    m_accounts.removeAt(index);
    if (m_current == index) {
        m_current = m_accounts.isEmpty() ? -1 : 0;
        const QVariant anon = QSettings().value(QStringLiteral("anonymous"));
        activate(m_current >= 0 ? m_accounts.at(0).toMap() : anon.toMap());   // empty if none
    } else if (m_current > index) {
        --m_current;
    }
    saveAccounts();
    emit accountsChanged();
    emit unreadAllChanged();
}

void ApiClient::moveAccount(int from, int to)
{
    if (from < 0 || from >= m_accounts.size() || to < 0 || to >= m_accounts.size() || from == to)
        return;
    m_accounts.move(from, to);
    if (m_current == from)
        m_current = to;
    else if (from < m_current && to >= m_current)
        --m_current;
    else if (from > m_current && to <= m_current)
        ++m_current;
    saveAccounts();
    emit accountsChanged();
    emit accountChanged();
}

static QString avatarPath(const QString &accountKey)
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/avatars/")
           + QString::fromLatin1(QCryptographicHash::hash(accountKey.toUtf8(), QCryptographicHash::Sha1).toHex()) + QStringLiteral(".png");
}

QVariantList ApiClient::accounts() const
{
    QVariantList out;
    for (const QVariant &v : m_accounts) {
        QVariantMap a = v.toMap();
        a.remove(QStringLiteral("token"));
        const QFileInfo pic(avatarPath(accountKeyOf(a)));
        // the query makes a changed picture a new address for QML's image cache
        a.insert(QStringLiteral("avatar"), pic.exists() ? QUrl::fromLocalFile(pic.filePath()).toString()
                 + QStringLiteral("?") + QString::number(pic.lastModified().toMSecsSinceEpoch()) : QString());
        out.append(a);
    }
    return out;
}

// The server said what this account's picture is. Only a picture that really loads
// replaces the old one, so the last known one stays when anything goes wrong.
void ApiClient::keepAvatar(const QString &accountKey, const QString &url)
{
    const QString path = avatarPath(accountKey);
    const QString urlKey = QStringLiteral("account/%1/avatarUrl").arg(accountKey);
    QSettings s;
    s.setValue(QStringLiteral("account/%1/avatarChecked").arg(accountKey), QDateTime::currentMSecsSinceEpoch() / 1000);
    if (url.isEmpty()) {                                    // removed on the server
        s.remove(urlKey);
        if (QFile::remove(path))
            emit accountsChanged();
        return;
    }
    if (s.value(urlKey).toString() == url && QFile::exists(path))
        return;
    QString small = url;                                    // Lemmy scales it, and converts what the phone can't read
    if (url.contains(QLatin1String("/image_proxy?")) && !url.endsWith(QLatin1String(".gif"), Qt::CaseInsensitive)) {
        small += QStringLiteral("&thumbnail=256&format=webp");
    } else if (!url.contains(QLatin1Char('?'))) {
        if (url.contains(QLatin1String("/pictrs/image/")))
            small += QStringLiteral("?thumbnail=256&format=jpg");
        else if (url.contains(QLatin1String("/api/v4/image/")))
            small += QStringLiteral("?max_size=256&file_type=jpg");
    }
    getAbsolute(small, [this, path, urlKey, url](const QString &e, const QByteArray &data) {
        QImage img;
        if (!e.isEmpty() || !img.loadFromData(data))
            return;
        if (img.width() > 256)
            img = img.scaledToWidth(256, Qt::SmoothTransformation);
        QDir().mkpath(QFileInfo(path).absolutePath());
        if (!img.save(path, "PNG"))
            return;
        QSettings().setValue(urlKey, url);
        emit accountsChanged();
    });
}

void ApiClient::refreshAvatars()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch() / 1000;
    for (int i = 0; i < m_accounts.size(); ++i) {
        const QVariantMap a = m_accounts.at(i).toMap();
        const QString key = accountKeyOf(a);
        const qint64 checked = QSettings().value(QStringLiteral("account/%1/avatarChecked").arg(key), 0).toLongLong();
        if (i == m_current || a.value(QStringLiteral("token")).toString().isEmpty() || (checked <= now && now - checked < 24 * 3600))
            continue;                                       // the current one comes with its site; others once a day
        Ctx ctx;
        ctx.be = BackendPtr(backendFor(a));
        ctx.base = baseUrl(a.value(QStringLiteral("instance")).toString());
        ctx.token = a.value(QStringLiteral("token")).toString();
        ctx.generation = m_generation;
        ctx.quiet = true;
        auto use = [this, ctx, key](const QJsonObject &site, const QJsonObject &account) {
            const QVariantMap s = ctx.be->normSite(site, account);
            if (s.value(QStringLiteral("personId")).toInt() > 0)        // else the login didn't count
                keepAvatar(key, s.value(QStringLiteral("avatar")).toString());
        };
        sendWith(ctx, ctx.be->site(), [this, ctx, use](const QString &e, const QJsonObject &site) {
            if (!e.isEmpty())
                return;
            const ApiCall acc = ctx.be->account();
            if (acc.isNull()) {
                use(site, QJsonObject());
                return;
            }
            sendWith(ctx, acc, [site, use](const QString &e2, const QJsonObject &account) { if (e2.isEmpty()) use(site, account); });
        });
    }
}

void ApiClient::activate(const QVariantMap &account)
{
    ++m_generation;
    if (!m_pfMissing.isEmpty()) { m_pfMissing.clear(); ++m_pfRev; emit pfRevChanged(); }
    m_account = account;
    m_backend = BackendPtr(backendFor(account));
    m_site.clear();
    m_unread.clear();
    if (m_background)
        return;
    // Open the TCP/TLS connection now so the first API calls skip the
    // handshake (Qt reuses it for the following requests).
    if (!m_backend.isNull()) {
        const QUrl u(baseUrl(instance()));
        if (u.scheme() == QLatin1String("https"))
            m_nam->connectToHostEncrypted(u.host(), quint16(u.port(443)));
        else
            m_nam->connectToHost(u.host(), quint16(u.port(80)));
    }
    emit siteChanged();
    emit unreadChanged();
    emit accountChanged();
    refreshSite();
}

// /site (+ /account on v4): my person id, moderated communities, and the
// canonical username casing.
void ApiClient::refreshSite()
{
    if (m_backend.isNull())
        return;
    const Ctx ctx = current();
    sendWith(ctx, ctx.be->site(), [this, ctx](const QString &e, const QJsonObject &site) {
        if (!e.isEmpty() || ctx.generation != m_generation)
            return;
        const ApiCall acc = ctx.be->account();
        auto finish = [this, ctx, site](const QJsonObject &account) {
            if (ctx.generation != m_generation)
                return;
            m_site = ctx.be->normSite(site, account);
            if (loggedIn()) {       // the role is for checkNotifications, which has no site at hand
                if (myPersonId() > 0)
                    keepAvatar(accountKeyOf(m_account), m_site.value(QStringLiteral("avatar")).toString());
                setAccountValue(QStringLiteral("role"), isAdmin() ? QStringLiteral("admin") : isModerator() ? QStringLiteral("mod") : QString());
            }
            // The server may have been updated since the login: keep its version current (shown
            // in Settings). Only a real version number: it also picks the API engine at the next start.
            const QString ver = m_site.value(QStringLiteral("version")).toString();
            if (QRegExp(QStringLiteral("^\\d+\\.\\d+")).indexIn(ver) == 0 && m_current >= 0 && m_current < m_accounts.size()
                    && ver != softwareVersion()) {
                QVariantMap a = m_accounts.at(m_current).toMap();
                a.insert(QStringLiteral("version"), ver);
                m_accounts[m_current] = a;
                m_account.insert(QStringLiteral("version"), ver);
                saveAccounts();
                emit softwareVersionChanged();      // not accountChanged: that reloads every page
            }
            emit siteChanged();
            // Unread counts (and mod counts, which need the site) for this account.
            if (loggedIn())
                refreshUnread();
            const QString name = m_site.value(QStringLiteral("username")).toString();
            if (loggedIn() && !name.isEmpty() && name != username() && m_current >= 0) {
                QVariantMap a = m_accounts.at(m_current).toMap();
                a.insert(QStringLiteral("username"), name);
                m_accounts[m_current] = a;
                m_account.insert(QStringLiteral("username"), name);
                saveAccounts();
                emit accountsChanged();
                emit accountChanged();
            }
        };
        if (acc.isNull() || ctx.token.isEmpty()) {
            finish(QJsonObject());
            return;
        }
        sendWith(ctx, acc, [finish](const QString &e2, const QJsonObject &account) {
            finish(e2.isEmpty() ? account : QJsonObject());
        });
    });
}

// Admins can remove content in any community (on their own instance).
bool ApiClient::canModerate(int communityId) const
{
    return isAdmin() || m_site.value(QStringLiteral("moderates")).toList().contains(communityId);
}

// Account metadata lives in QSettings; tokens live in the TokenStore
// (encrypted, see tokenstore.h). Older versions kept the token inside
// each account entry; those are moved into the store on first start.
void ApiClient::loadAccounts()
{
    QSettings s;
    m_accounts = s.value(QStringLiteral("accounts")).toList();
    m_current = s.value(QStringLiteral("current"), -1).toInt();

    QVariantMap legacy;
    for (const QVariant &v : m_accounts) {
        const QVariantMap a = v.toMap();
        const QString t = a.value(QStringLiteral("token")).toString();
        if (!t.isEmpty())
            legacy.insert(accountKeyOf(a), t);
    }
    loadTokens(false);
    if (m_tokensLoaded && !legacy.isEmpty()) {
        for (auto it = legacy.constBegin(); it != legacy.constEnd(); ++it)
            if (!m_tokens.contains(it.key()))
                m_tokens.insert(it.key(), it.value());
        if (m_store->save(m_tokens) == TokenStore::Succeeded)
            saveAccounts();     // rewrites the entries without tokens
    } else if (!m_tokensLoaded) {
        // Store locked: use the old copies meanwhile; saveAccounts() below
        // parks them encrypted (savePending) and strips them from settings.
        for (auto it = legacy.constBegin(); it != legacy.constEnd(); ++it)
            m_tokens.insert(it.key(), it.value());
    }
    applyTokens();
    if (!m_tokensLoaded && !legacy.isEmpty())
        saveAccounts();

    if (m_current >= 0 && m_current < m_accounts.size())
        activate(m_accounts.at(m_current).toMap());
    else if (s.contains(QStringLiteral("anonymous")))
        activate(s.value(QStringLiteral("anonymous")).toMap());
    else
        m_current = -1;
}

void ApiClient::loadTokens(bool allowInteraction)
{
    QVariantMap stored;
    const TokenStore::Outcome o = m_store->load(&stored, allowInteraction);
    if (o == TokenStore::Succeeded || o == TokenStore::NotFound) {
        for (auto it = stored.constBegin(); it != stored.constEnd(); ++it)
            if (!m_tokens.contains(it.key()))     // tokens from logins made meanwhile win
                m_tokens.insert(it.key(), it.value());
        m_tokensLoaded = true;
        m_tokensSaved = m_tokens == stored;
        m_tokenRetry->stop();
    } else {
        // Locked: tokens kept meanwhile (logins while locked) are usable now
        for (auto it = stored.constBegin(); it != stored.constEnd(); ++it)
            if (!m_tokens.contains(it.key()))
                m_tokens.insert(it.key(), it.value());
        m_tokensLoaded = false;
        // Every account has its login already (made after the restart): what is
        // still locked is older, nothing to wait for.
        bool complete = o == TokenStore::Locked;
        for (const QVariant &v : m_accounts)
            complete = complete && m_tokens.contains(accountKeyOf(v.toMap()));
        if (complete && m_store->save(m_tokens) == TokenStore::Succeeded) {
            m_tokensLoaded = m_tokensSaved = true;
            m_tokenRetry->stop();
        } else if (!m_tokenRetry->isActive()) {
            m_tokenRetry->start();
        }
    }
    emit tokenStorageChanged();
}

// Copies m_tokens into the in-memory account entries.
void ApiClient::applyTokens()
{
    for (int i = 0; i < m_accounts.size(); ++i) {
        QVariantMap a = m_accounts.at(i).toMap();
        const QString t = m_tokens.value(accountKeyOf(a)).toString();
        if (!t.isEmpty())
            a.insert(QStringLiteral("token"), t);
        m_accounts[i] = a;
    }
}

// Retry after "locked" (common for a minute after boot). The manual retry
// from Settings may show the system unlock prompt.
void ApiClient::unlockTokens(bool interactive)
{
    const bool wasLoaded = m_tokensLoaded;
    const QString before = m_account.value(QStringLiteral("token")).toString();
    loadTokens(interactive);
    if (!m_tokensLoaded || wasLoaded)
        return;
    applyTokens();
    saveAccounts();
    if (m_current >= 0 && m_current < m_accounts.size()
            && m_accounts.at(m_current).toMap().value(QStringLiteral("token")).toString() != before)
        activate(m_accounts.at(m_current).toMap());
}

QString ApiClient::tokenStorage() const
{
    if (!m_tokensLoaded)
        return QStringLiteral("locked");
    return m_store->kind();
}

void ApiClient::saveAccounts()
{
    QVariantList stripped;
    QVariantMap tokens;
    for (const QVariant &v : m_accounts) {
        QVariantMap a = v.toMap();
        const QString t = a.take(QStringLiteral("token")).toString();
        if (!t.isEmpty())
            tokens.insert(accountKeyOf(a), t);
        stripped.append(a);
    }
    bool tokensSafe = false;
    if (m_tokensLoaded) {
        // Removed accounts drop out of the map here too.
        if (tokens != m_tokens || !m_tokensSaved) {
            m_tokens = tokens;
            m_tokensSaved = m_store->save(m_tokens) == TokenStore::Succeeded;
        }
        tokensSafe = m_tokensSaved;
    } else if (!tokens.isEmpty()) {
        // Store locked: park these encrypted until it opens.
        tokensSafe = m_store->savePending(tokens) == TokenStore::Succeeded;
    } else {
        tokensSafe = true;
    }
    QSettings s;
    // Only if no store could take them: keep them with the account entries
    // so a restart doesn't log anyone out.
    s.setValue(QStringLiteral("accounts"), tokensSafe ? stripped : m_accounts);
    s.setValue(QStringLiteral("current"), m_current);
}

// ---------------------------------------------------------------------------
// JS bridge
// ---------------------------------------------------------------------------
void ApiClient::reply(const QJSValue &cb, const QString &error, const QVariant &result)
{
    if (!cb.isCallable())
        return;
    QJSValue fn = cb;
    QJSValueList args;
    args << QJSValue(error);
    args << (m_engine ? m_engine->toScriptValue(result) : QJSValue());
    fn.call(args);
}

Backend *ApiClient::backendFor(const QVariantMap &a)
{
    return createBackend(a.value(QStringLiteral("software")).toString(),
                         a.value(QStringLiteral("version")).toString(),
                         a.value(QStringLiteral("api")).toString());
}

QVariantMap ApiClient::paged(const QVariantList &items, const QJsonObject &resp, const QString &page) const
{
    QVariantMap m;
    m.insert(QStringLiteral("items"), items);
    m.insert(QStringLiteral("nextPage"), m_backend ? m_backend->nextPage(resp, page, items.size()) : QString());
    return m;
}

bool ApiClient::guard(const QJSValue &cb)
{
    if (m_backend.isNull()) {
        reply(cb, QStringLiteral("no_instance"));
        return false;
    }
    return true;
}

static QJsonObject sub(const QJsonObject &o, const char *k)
{
    return o.value(QLatin1String(k)).toObject();
}

// ---------------------------------------------------------------------------
// Posts
// ---------------------------------------------------------------------------
void ApiClient::getPosts(const QVariantMap &opts, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const QString page = opts.value(QStringLiteral("page")).toString();
    run(m_backend->listPosts(opts), cb, [this, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normPosts(r), r, page));
    });
}

void ApiClient::getPost(int postId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->getPost(postId), cb, [](const Backend *be, const QJsonObject &r) {
        return QVariant(be->normGetPost(r));
    });
}

static const auto kPostView = [](const Backend *be, const QJsonObject &r) {
    return QVariant(be->normPost(r.value(QLatin1String("post_view")).toObject()));
};
static const auto kCommentView = [](const Backend *be, const QJsonObject &r) {
    return QVariant(be->normComment(r.value(QLatin1String("comment_view")).toObject()));
};
static const auto kCommunityView = [](const Backend *be, const QJsonObject &r) {
    return QVariant(be->normCommunity(r.value(QLatin1String("community_view")).toObject()));
};
static const auto kOk = [](const Backend *, const QJsonObject &) { return QVariant(true); };

void ApiClient::createPost(const QVariantMap &p, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->createPost(p), cb, kPostView);
}

void ApiClient::editPost(int postId, const QVariantMap &p, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->editPost(postId, p), cb, kPostView);
}

void ApiClient::deletePost(int postId, bool deleted, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->deletePost(postId, deleted), cb, kOk);
}

void ApiClient::votePost(int postId, int score, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->votePost(postId, score), cb, kPostView);
}

void ApiClient::savePost(int postId, bool save, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->savePost(postId, save), cb, kOk);
}

void ApiClient::hidePost(int postId, bool hide, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->hidePost(postId, hide), cb, kOk);
}

void ApiClient::markPostRead(int postId, bool read, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->markPostRead(postId, read), cb, kOk);
}

void ApiClient::reportPost(int postId, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->reportPost(postId, reason), cb, kOk);
}

void ApiClient::lockPost(int postId, bool locked, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->lockPost(postId, locked, reason), cb, kOk);
}

void ApiClient::featurePost(int postId, bool featured, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->featurePost(postId, featured), cb, kOk);
}

void ApiClient::removePost(int postId, bool removed, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->removePost(postId, removed, reason), cb, kOk);
}

// ---------------------------------------------------------------------------
// Comments
// ---------------------------------------------------------------------------
void ApiClient::getComments(int postId, const QString &sort, const QString &page, int parentId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->listComments(postId, sort, page, parentId), cb, [this, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normComments(r), r, page));
    });
}

void ApiClient::getComment(int commentId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->getComment(commentId), cb, kCommentView);
}

void ApiClient::createComment(int postId, int parentId, const QString &text, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->createComment(postId, parentId, text), cb, kCommentView);
}

void ApiClient::editComment(int commentId, const QString &text, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->editComment(commentId, text), cb, kCommentView);
}

void ApiClient::deleteComment(int commentId, bool deleted, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->deleteComment(commentId, deleted), cb, kOk);
}

void ApiClient::voteComment(int commentId, int score, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->voteComment(commentId, score), cb, kCommentView);
}

void ApiClient::saveComment(int commentId, bool save, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->saveComment(commentId, save), cb, kOk);
}

void ApiClient::reportComment(int commentId, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->reportComment(commentId, reason), cb, kOk);
}

void ApiClient::removeComment(int commentId, bool removed, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->removeComment(commentId, removed, reason), cb, kOk);
}

// ---------------------------------------------------------------------------
// Communities
// ---------------------------------------------------------------------------
void ApiClient::getCommunities(const QVariantMap &opts, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const QString page = opts.value(QStringLiteral("page")).toString();
    run(m_backend->listCommunities(opts), cb, [this, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normCommunities(r), r, page));
    });
}

void ApiClient::getCommunity(const QString &nameOrId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->getCommunity(nameOrId), cb, [](const Backend *be, const QJsonObject &r) {
        return QVariant(be->normGetCommunity(r));
    });
}

void ApiClient::followCommunity(int communityId, bool follow, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->followCommunity(communityId, follow), cb, kCommunityView);
}

void ApiClient::blockCommunity(int communityId, bool block, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->blockCommunity(communityId, block), cb, kOk);
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------
void ApiClient::getPerson(const QString &nameOrId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->getPerson(nameOrId, QString()), cb, [](const Backend *be, const QJsonObject &r) {
        return QVariant(be->normPersonDetails(r));
    });
}

// {posts, comments, nextPage}. v4 has a dedicated content endpoint; v3 and
// PieFed page through GET /user.
void ApiClient::getPersonContent(const QString &nameOrId, const QString &page, bool saved, const QJSValue &cb)
{
    if (!guard(cb)) return;
    ApiCall call = m_backend->personContent(nameOrId, page, saved);
    if (call.isNull())
        call = m_backend->getPerson(nameOrId, page);
    run(call, cb, [page](const Backend *be, const QJsonObject &r) {
        QVariantMap m = be->normPersonContent(r);
        const int n = m.value(QStringLiteral("posts")).toList().size() + m.value(QStringLiteral("comments")).toList().size();
        m.insert(QStringLiteral("nextPage"), be->nextPage(r, page, n));
        return QVariant(m);
    });
}

void ApiClient::blockPerson(int personId, bool block, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->blockPerson(personId, block), cb, kOk);
}

// ---------------------------------------------------------------------------
// Inbox
// ---------------------------------------------------------------------------
void ApiClient::getInbox(const QString &kind, const QString &page, bool unreadOnly, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->listInbox(kind, page, unreadOnly), cb, [this, kind, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normInbox(r, kind), r, page));
    });
}

void ApiClient::markInboxRead(const QString &kind, int id, bool read, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->markInboxRead(kind, id, read), cb, [this](const Backend *, const QJsonObject &) {
        refreshUnread();
        return QVariant(true);
    });
}

void ApiClient::markAllRead(const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->markAllRead(), cb, [this](const Backend *, const QJsonObject &) {
        refreshUnread();
        return QVariant(true);
    });
}

void ApiClient::sendMessage(int recipientId, const QString &text, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->sendMessage(recipientId, text), cb, [](const Backend *be, const QJsonObject &r) {
        return QVariant(be->normMessage(sub(r, "private_message_view")));
    });
}

void ApiClient::deleteMessage(int messageId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->deleteMessage(messageId), cb, kOk);
}

// Unread notifications, plus open reports / pending applications for
// moderators and admins (v4 has them in unread_counts; v3 asks separately;
// PieFed has no count endpoints).
// Items of PieFed's notification list that aren't replies or mentions (NOTIF_POST 3,
// NOTIF_REPLY 4, NOTIF_MENTION 6), which are counted on their own.
int ApiClient::activityOnly(const QVariantList &items)
{
    int n = 0;
    for (const QVariant &v : items) {
        const int type = v.toMap().value(QStringLiteral("type")).toInt();
        n += type == 3 || type == 4 || type == 6 ? 0 : 1;
    }
    return n;
}

void ApiClient::refreshUnread()
{
    if (m_backend.isNull() || !loggedIn())
        return;
    const Ctx ctx = current();
    sendWith(ctx, ctx.be->unreadCount(), [this, ctx](const QString &e, const QJsonObject &r) {
        if (!e.isEmpty() || ctx.generation != m_generation)
            return;
        QSharedPointer<QVariantMap> u(new QVariantMap(ctx.be->normUnread(r)));
        QSharedPointer<int> pending(new int(1));
        auto finish = [this, ctx, u, pending]() {
            if (--*pending > 0 || ctx.generation != m_generation)
                return;
            setAccountValue(QStringLiteral("unread"), u->value(QStringLiteral("total")));
            if (*u != m_unread) {
                m_unread = *u;
                emit unreadChanged();
            }
            emit unreadAllChanged();
        };
        auto extra = [this, ctx, u, pending, finish](const ApiCall &call) {
            if (call.isNull())
                return;
            ++*pending;
            sendWith(ctx, call, [ctx, u, finish](const QString &e2, const QJsonObject &r2) {
                if (e2.isEmpty()) {
                    const QVariantMap c = ctx.be->normReportCount(r2);
                    for (auto it = c.constBegin(); it != c.constEnd(); ++it)
                        u->insert(it.key(), it.value());
                }
                finish();
            });
        };
        // Adds use(answer) to one of the figures; a failed request leaves it out.
        auto count = [this, ctx, u, pending, finish](const ApiCall &call, const QString &key, bool inTotal,
                                                     const std::function<int(const QJsonObject &)> &use) {
            if (call.isNull())
                return;
            ++*pending;
            sendWith(ctx, call, [u, finish, key, inTotal, use](const QString &e2, const QJsonObject &r2) {
                const int n = e2.isEmpty() ? use(r2) : 0;
                if (n > 0) {
                    u->insert(key, u->value(key).toInt() + n);
                    if (inTotal)
                        u->insert(QStringLiteral("total"), u->value(QStringLiteral("total")).toInt() + n);
                }
                finish();
            });
        };
        // PieFed counts every kind of notification, also ones it doesn't hand to apps (a
        // registration, a report). Only what the inbox can show counts as unread there.
        const int known = u->value(QStringLiteral("total")).toInt();
        count(ctx.be->notificationCount(), QString(), false, [ctx, known, count](const QJsonObject &r2) {
            if (r2.value(QLatin1String("count")).toInt() > known)
                count(ctx.be->listInbox(QStringLiteral("activity"), QString(), true), QStringLiteral("activity"), true,
                      [ctx](const QJsonObject &r3) { return activityOnly(ctx.be->normInbox(r3, QStringLiteral("activity"))); });
            return 0;
        });
        if (isModerator()) {
            const ApiCall reports = ctx.be->reportCount(0);
            extra(reports);
            if (reports.isNull() && u->value(QStringLiteral("reports")).isNull()) {       // PieFed has no count: look at the lists
                const QStringList kinds = QStringList() << QStringLiteral("post") << QStringLiteral("comment");
                for (const QString &kind : kinds)
                    count(ctx.be->listReports(kind, QString(), true, 0), QStringLiteral("reports"), false, [ctx, kind](const QJsonObject &r2) {
                        int n = 0;
                        const QVariantList list = ctx.be->normReports(r2, kind);
                        for (const QVariant &v : list)
                            n += v.toMap().value(QStringLiteral("resolved")).toBool() ? 0 : 1;
                        return n;
                    });
            }
        }
        if (isAdmin()) {
            const ApiCall applications = ctx.be->registrationCount();
            extra(applications);
            if (applications.isNull() && u->value(QStringLiteral("registrations")).isNull())
                count(ctx.be->listRegistrations(QString(), true), QStringLiteral("registrations"), false, [ctx](const QJsonObject &r2) {
                    int n = 0;
                    const QVariantList list = ctx.be->normRegistrations(r2);
                    for (const QVariant &v : list)
                        n += v.toMap().value(QStringLiteral("status")).toString() == QLatin1String("pending") ? 1 : 0;
                    return n;
                });
        }
        finish();
    });
}

// ---------------------------------------------------------------------------
// Moderation / admin
// ---------------------------------------------------------------------------
void ApiClient::getReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->listReports(kind, page, unresolvedOnly, communityId), cb,
        [this, kind, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normReports(r, kind), r, page));
    });
}

void ApiClient::resolveReport(const QString &kind, int reportId, bool resolved, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->resolveReport(kind, reportId, resolved), cb, [this](const Backend *, const QJsonObject &) {
        refreshUnread();
        return QVariant(true);
    });
}

void ApiClient::getRegistrations(const QString &page, bool pendingOnly, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->listRegistrations(page, pendingOnly), cb, [this, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normRegistrations(r), r, page));
    });
}

void ApiClient::approveRegistration(int id, int personId, bool approve, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->approveRegistration(id, personId, approve, reason), cb, [this](const Backend *, const QJsonObject &) {
        refreshUnread();
        return QVariant(true);
    });
}

static qint64 expiryFromDays(int days)
{
    return days > 0 ? QDateTime::currentDateTimeUtc().addDays(days).toMSecsSinceEpoch() / 1000 : 0;
}

void ApiClient::banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                                 const QString &reason, int expiresDays, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->banFromCommunity(communityId, personId, ban, removeData, reason, expiryFromDays(expiresDays)), cb, kOk);
}

void ApiClient::banFromSite(int personId, bool ban, bool removeData, const QString &reason, int expiresDays, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->banFromSite(personId, ban, removeData, reason, expiryFromDays(expiresDays)), cb, kOk);
}

void ApiClient::purge(const QString &kind, int id, const QString &reason, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->purge(kind, id, reason);
    if (call.isNull()) {
        reply(cb, QStringLiteral("not_supported"));
        return;
    }
    run(call, cb, kOk);
}

void ApiClient::getModlog(const QString &page, int communityId, int personId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->modlog(page, communityId, personId), cb, [this, page](const Backend *be, const QJsonObject &r) {
        return QVariant(paged(be->normModlog(r), r, page));
    });
}

// ---------------------------------------------------------------------------
// Misc
// ---------------------------------------------------------------------------
void ApiClient::search(const QString &q, const QString &type, const QString &page, int communityId, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->search(q, type, page, communityId), cb, [page](const Backend *be, const QJsonObject &r) {
        QVariantMap m = be->normSearch(r);
        int n = 0;
        for (const QVariant &v : m)
            n += v.toList().size();
        m.insert(QStringLiteral("nextPage"), be->nextPage(r, page, n));
        return QVariant(m);
    });
}

void ApiClient::resolveObject(const QString &q, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->resolveObject(q), cb, [](const Backend *be, const QJsonObject &r) {
        return QVariant(be->normResolve(r));
    });
}

// Multipart upload of a local file to spec.path (relative to the host).
void ApiClient::uploadFile(const UploadSpec &spec, const QString &filePath,
                           const std::function<void(const QString &, const QJsonObject &)> &done)
{
    const QString local = filePath.startsWith(QLatin1String("file://")) ? QUrl(filePath).toLocalFile() : filePath;
    QFile *file = new QFile(local);
    if (!file->open(QIODevice::ReadOnly)) {
        delete file;
        done(QStringLiteral("cannot_read_file"), QJsonObject());
        return;
    }
    const Ctx ctx = current();
    QHttpMultiPart *multi = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    QHttpPart part;
    const QString mime = QMimeDatabase().mimeTypeForFile(local).name();
    part.setHeader(QNetworkRequest::ContentTypeHeader, mime);
    part.setHeader(QNetworkRequest::ContentDispositionHeader,
                   QStringLiteral("form-data; name=\"%1\"; filename=\"%2\"")
                       .arg(spec.field, QFileInfo(local).fileName()));
    part.setBodyDevice(file);
    file->setParent(multi);
    multi->append(part);

    QNetworkRequest req = makeRequest(QUrl(ctx.base + spec.path));
    req.setRawHeader("Authorization", "Bearer " + ctx.token.toUtf8());
    if (spec.cookieAuth)
        req.setRawHeader("Cookie", "jwt=" + ctx.token.toUtf8());
    QNetworkReply *r = m_nam->post(req, multi);
    multi->setParent(r);
    armTimeout(r, kUploadTimeoutMs);

    connect(r, &QNetworkReply::finished, this, [this, r, ctx, done]() {
        r->deleteLater();
        if (ctx.generation != m_generation)
            return;
        const int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = r->readAll();
        if (status < 200 || status >= 300) {
            done(status == 0 ? r->errorString() : Backend::errorFromBody(body, status), QJsonObject());
            return;
        }
        done(QString(), QJsonDocument::fromJson(body).object());
    });
}

void ApiClient::uploadImage(const QString &filePath, const QJSValue &cb)
{
    if (!guard(cb)) return;
    if (!loggedIn()) {
        reply(cb, QStringLiteral("not_logged_in"));
        return;
    }
    const Ctx ctx = current();
    uploadFile(ctx.be->uploadSpec(), filePath, [this, ctx, cb](const QString &e, const QJsonObject &resp) {
        if (!e.isEmpty()) {
            reply(cb, e);
            return;
        }
        const QString url = ctx.be->uploadedUrl(resp, ctx.base);
        reply(cb, url.isEmpty() ? QStringLiteral("upload_failed") : QString(), url);
    });
}

// ---------------------------------------------------------------------------
// PieFed topics and feeds
// ---------------------------------------------------------------------------
void ApiClient::getTopics(const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->listTopics();
    if (call.isNull()) { reply(cb, QString(), QVariantList()); return; }
    run(call, cb, [](const Backend *be, const QJsonObject &r) { return QVariant(be->normTopicTree(r, "topics")); });
}

void ApiClient::getFeeds(const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->listFeeds();
    if (call.isNull()) { reply(cb, QString(), QVariantList()); return; }
    run(call, cb, [](const Backend *be, const QJsonObject &r) { return QVariant(be->normTopicTree(r, "feeds")); });
}

// ---------------------------------------------------------------------------
// Account settings
// ---------------------------------------------------------------------------
QStringList ApiClient::settingsKeys() const
{
    return ready() && loggedIn() ? m_backend->settingsKeys() : QStringList();
}

QVariantMap ApiClient::accountCaps() const
{
    QVariantMap m;
    if (!ready())
        return m;
    m.insert(QStringLiteral("password"), !m_backend->changePassword(QString(), QString()).isNull());
    m.insert(QStringLiteral("totp"), !m_backend->totpGenerate().isNull());
    return m;
}

void ApiClient::saveAccountSettings(const QVariantMap &changes, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->saveSettings(changes), cb, [this](const Backend *, const QJsonObject &) {
        refreshSite();
        return QVariant(true);
    });
}

// The server issues a new token; keep it, or the account is logged out.
void ApiClient::changePassword(const QString &oldPassword, const QString &newPassword, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->changePassword(oldPassword, newPassword);
    if (call.isNull()) {
        reply(cb, QStringLiteral("not_supported"));
        return;
    }
    const Ctx ctx = current();
    const int index = m_current;
    sendWith(ctx, call, [this, ctx, index, cb](const QString &e, const QJsonObject &r) {
        if (!e.isEmpty()) {
            reply(cb, e);
            return;
        }
        const QString token = ctx.be->tokenFromLogin(r);
        if (!token.isEmpty() && index >= 0 && index < m_accounts.size()) {
            QVariantMap a = m_accounts.at(index).toMap();
            a.insert(QStringLiteral("token"), token);
            m_accounts[index] = a;
            if (index == m_current)
                m_account.insert(QStringLiteral("token"), token);
            saveAccounts();
        }
        reply(cb, QString(), true);
    });
}

void ApiClient::totpGenerate(const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->totpGenerate();
    if (call.isNull()) {
        reply(cb, QStringLiteral("not_supported"));
        return;
    }
    run(call, cb, [](const Backend *, const QJsonObject &r) {
        return QVariant(r.value(QLatin1String("totp_secret_url")).toString());
    });
}

void ApiClient::totpUpdate(const QString &token, bool enabled, const QJSValue &cb)
{
    if (!guard(cb)) return;
    run(m_backend->totpUpdate(token, enabled), cb, [this](const Backend *, const QJsonObject &r) {
        refreshSite();
        return QVariant(r.value(QLatin1String("enabled")).toBool());
    });
}

void ApiClient::blockInstance(int instanceId, bool block, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const QList<ApiCall> calls = m_backend->blockInstance(instanceId, block);
    const Ctx ctx = current();
    QSharedPointer<int> left(new int(calls.size()));
    QSharedPointer<QString> firstError(new QString);
    for (const ApiCall &c : calls) {
        sendWith(ctx, c, [this, ctx, left, firstError, cb](const QString &e, const QJsonObject &) {
            if (!e.isEmpty() && firstError->isEmpty())
                *firstError = e;
            if (--*left > 0 || ctx.generation != m_generation)
                return;
            if (firstError->isEmpty())
                refreshSite();
            reply(cb, *firstError, firstError->isEmpty());
        });
    }
}

// kind: "avatar" | "banner". Lemmy 1.x has upload endpoints for these;
// elsewhere upload the image and save its URL.
void ApiClient::setProfileImage(const QString &kind, const QString &filePath, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const Ctx ctx = current();
    const UploadSpec spec = ctx.be->profileImageUpload(kind);
    if (!spec.path.isEmpty()) {
        uploadFile(spec, filePath, [this, cb](const QString &e, const QJsonObject &) {
            if (e.isEmpty())
                refreshSite();
            reply(cb, e, e.isEmpty());
        });
        return;
    }
    uploadFile(ctx.be->uploadSpec(), filePath, [this, ctx, kind, cb](const QString &e, const QJsonObject &resp) {
        const QString url = e.isEmpty() ? ctx.be->uploadedUrl(resp, ctx.base) : QString();
        if (url.isEmpty()) {
            reply(cb, e.isEmpty() ? QStringLiteral("upload_failed") : e);
            return;
        }
        QVariantMap ch;
        ch.insert(kind, url);
        saveAccountSettings(ch, cb);
    });
}

void ApiClient::clearProfileImage(const QString &kind, const QJSValue &cb)
{
    if (!guard(cb)) return;
    const ApiCall call = m_backend->clearProfileImage(kind);
    if (!call.isNull()) {
        run(call, cb, [this](const Backend *, const QJsonObject &) {
            refreshSite();
            return QVariant(true);
        });
        return;
    }
    QVariantMap ch;
    ch.insert(kind, QString());
    saveAccountSettings(ch, cb);
}

// ---------------------------------------------------------------------------
// Export / import of the app's own settings (never accounts or tokens)
// ---------------------------------------------------------------------------
QString ApiClient::exportSettings(const QVariantMap &appSettings)
{
    QSettings s;
    QVariantMap perAccount;
    s.beginGroup(QStringLiteral("account"));
    for (const QString &k : s.allKeys())
        perAccount.insert(k, s.value(k));
    s.endGroup();
    QVariantMap doc;
    doc.insert(QStringLiteral("format"), QStringLiteral("threadfish-settings"));
    doc.insert(QStringLiteral("version"), 1);
    doc.insert(QStringLiteral("app"), plain(appSettings));
    doc.insert(QStringLiteral("perAccount"), perAccount);
    doc.insert(QStringLiteral("imageCacheMB"), s.value(QStringLiteral("imageCacheMB")));

    QDir dir(QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QStringLiteral("/Threadfish"));
    dir.mkpath(QStringLiteral("."));
    const QString path = dir.filePath(QStringLiteral("threadfish-settings-%1.json")
                                      .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmm"))));
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return QString();
    f.write(QJsonDocument::fromVariant(doc).toJson(QJsonDocument::Indented));
    return path;
}

// Restores per-account values (favourites, recent, sorts) and returns the
// app settings for QML to apply; an empty map means the file was not valid.
QVariantMap ApiClient::importSettings(const QString &path)
{
    const QString local = path.startsWith(QLatin1String("file://")) ? QUrl(path).toLocalFile() : path;
    QFile f(local);
    if (!f.open(QIODevice::ReadOnly))
        return QVariantMap();
    const QVariantMap doc = QJsonDocument::fromJson(f.readAll()).toVariant().toMap();
    if (doc.value(QStringLiteral("format")).toString() != QLatin1String("threadfish-settings"))
        return QVariantMap();
    QSettings s;
    const QVariantMap per = doc.value(QStringLiteral("perAccount")).toMap();
    for (auto it = per.constBegin(); it != per.constEnd(); ++it)
        s.setValue(QStringLiteral("account/") + it.key(), it.value());
    if (doc.contains(QStringLiteral("imageCacheMB")) && !doc.value(QStringLiteral("imageCacheMB")).isNull())
        s.setValue(QStringLiteral("imageCacheMB"), doc.value(QStringLiteral("imageCacheMB")));
    QVariantMap app = doc.value(QStringLiteral("app")).toMap();
    if (app.isEmpty())
        app.insert(QStringLiteral("_empty"), true);
    return app;
}

// Downloads to ~/Pictures/Threadfish/<name>; returns the local path.
void ApiClient::saveImage(const QString &url, const QJSValue &cb)
{
    QNetworkRequest req = makeRequest(QUrl(url));
    req.setRawHeader("Accept", "image/*");
    QNetworkReply *r = m_nam->get(req);
    armTimeout(r, kUploadTimeoutMs);
    connect(r, &QNetworkReply::finished, this, [this, r, url, cb]() {
        r->deleteLater();
        const int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status != 200) {
            reply(cb, status == 0 ? r->errorString() : QStringLiteral("http_%1").arg(status));
            return;
        }
        const QByteArray data = r->readAll();
        QDir dir(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + QStringLiteral("/Threadfish"));
        dir.mkpath(QStringLiteral("."));
        QString name = QFileInfo(QUrl(url).path()).fileName();
        if (name.isEmpty() || !name.contains(QLatin1Char('.'))) {
            const QString ext = QMimeDatabase().mimeTypeForData(data).preferredSuffix();
            name = QStringLiteral("image_%1.%2").arg(QDateTime::currentMSecsSinceEpoch()).arg(ext.isEmpty() ? QStringLiteral("jpg") : ext);
        }
        QString path = dir.filePath(name);
        for (int i = 1; QFile::exists(path); ++i)
            path = dir.filePath(QFileInfo(name).completeBaseName() + QStringLiteral("_%1.").arg(i) + QFileInfo(name).suffix());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly) || f.write(data) != data.size()) {
            reply(cb, QStringLiteral("cannot_write_file"));
            return;
        }
        reply(cb, QString(), path);
    });
}
