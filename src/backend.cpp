// Shared Backend implementation: helpers, defaults common to all three APIs,
// and list/aggregate normalisers built on the per-backend primitives.

#include "backend.h"
#include "jsonutil.h"

#include <QDateTime>
#include <QHash>
#include <QJsonDocument>
#include <QRegExp>
#include <QSet>
#include <QUrl>
#include <algorithm>
#include <functional>
#include <QMap>

Backend *createBackend(const QString &software, const QString &version, const QString &forceApi)
{
    const QString s = software.toLower();
    if (s == QLatin1String("lemmy")) {
        if (forceApi == QLatin1String("v3"))
            return new LemmyBackend;
        if (forceApi == QLatin1String("v4"))
            return new LemmyV4Backend;
        const int major = version.section(QLatin1Char('.'), 0, 0).toInt();
        return major >= 1 ? static_cast<Backend *>(new LemmyV4Backend) : new LemmyBackend;
    }
    if (s == QLatin1String("piefed"))
        return new PiefedBackend;
    return 0;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
QString Backend::hostOf(const QString &actorId)
{
    return QUrl(actorId).host();
}

// Lemmy sends "2024-05-01T12:00:00.123456Z"; PieFed sometimes sends a naive
// timestamp. Qt 5.6's ISODate parser copes with at most milliseconds, so trim
// the fraction and assume UTC when there is no zone.
qint64 Backend::parseTimestamp(const QString &tsIn)
{
    if (tsIn.isEmpty())
        return 0;
    QString ts = tsIn;
    QString zone;
    QRegExp zoneRe(QStringLiteral("(Z|[+-]\\d{2}:?\\d{2})$"));
    const int zi = zoneRe.indexIn(ts);
    if (zi > 10) {
        zone = ts.mid(zi);
        ts = ts.left(zi);
    }
    const int dot = ts.indexOf(QLatin1Char('.'));
    if (dot > 0)
        ts = ts.left(dot) + ts.mid(dot, 4).leftJustified(4, QLatin1Char('0'));
    if (zone.isEmpty() || zone == QLatin1String("Z"))
        zone = QStringLiteral("+00:00");
    QDateTime dt = QDateTime::fromString(ts + zone, Qt::ISODate);
    if (!dt.isValid())
        dt = QDateTime::fromString(ts.left(19) + zone, Qt::ISODate);
    return dt.isValid() ? dt.toMSecsSinceEpoch() : 0;
}

// "0.12.34" -> parentId 12, depth 1 (all three servers use this format).
QVariantMap Backend::pathFields(const QString &path)
{
    const QStringList parts = path.split(QLatin1Char('.'), QString::SkipEmptyParts);
    QVariantMap m;
    m.insert(QStringLiteral("path"), path);
    m.insert(QStringLiteral("parentId"), parts.size() > 2 ? parts.at(parts.size() - 2).toInt() : 0);
    m.insert(QStringLiteral("depth"), qMax(0, parts.size() - 2));
    return m;
}

// Depth-first order keeping the server's sibling order; comments whose
// parent isn't in the page become roots (depth recomputed).
QVariantList Backend::orderCommentTree(const QVariantList &flat)
{
    QHash<int, bool> present;
    for (const QVariant &v : flat)
        present.insert(v.toMap().value(QStringLiteral("id")).toInt(), true);

    QHash<int, QVariantList> children;
    QVariantList roots;
    for (const QVariant &v : flat) {
        const int parent = v.toMap().value(QStringLiteral("parentId")).toInt();
        if (parent == 0 || !present.contains(parent))
            roots.append(v);
        else
            children[parent].append(v);
    }

    QVariantList out;
    QList<QPair<QVariantMap, int> > stack;
    for (int i = roots.size() - 1; i >= 0; --i) {
        const QVariantMap r = roots.at(i).toMap();
        stack.append(qMakePair(r, r.value(QStringLiteral("depth")).toInt()));
    }
    while (!stack.isEmpty()) {
        QPair<QVariantMap, int> cur = stack.takeLast();
        cur.first.insert(QStringLiteral("depth"), cur.second);
        out.append(cur.first);
        const QVariantList kids = children.value(cur.first.value(QStringLiteral("id")).toInt());
        for (int i = kids.size() - 1; i >= 0; --i)
            stack.append(qMakePair(kids.at(i).toMap(), cur.second + 1));
    }
    return out;
}

// {"error": code} on all three; PieFed can also answer with an HTML page.
QString Backend::errorFromBody(const QByteArray &body, int httpStatus)
{
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(body, &pe);
    if (pe.error == QJsonParseError::NoError && doc.isObject()) {
        const QJsonObject o = doc.object();
        QString e = str(o, "error");
        if (e.isEmpty())
            e = str(o, "message");
        if (!e.isEmpty())
            return e;
    }
    if (httpStatus == 429)
        return QStringLiteral("rate_limit_error");
    return QStringLiteral("http_%1").arg(httpStatus);
}

int Backend::pageNumber(const QString &page)
{
    return qMax(1, page.toInt());
}

// Lemmy 0.19 post/list returns an opaque next_page cursor ("Pab12…"),
// PieFed a page number as a string; otherwise count pages ourselves.
QString Backend::nextPage(const QJsonObject &resp, const QString &page, int count) const
{
    if (count <= 0)
        return QString();
    const QJsonValue np = resp.value(QLatin1String("next_page"));
    if (np.isString() && !np.toString().isEmpty())
        return np.toString();
    if (np.isDouble())
        return QString::number(np.toInt());
    if (np.isNull())            // "next_page": null is the last page; asking for more is an error on PieFed
        return QString();
    return QString::number(pageNumber(page) + 1);
}

bool Backend::isCursor(const QString &page)
{
    bool numeric = false;
    page.toInt(&numeric);
    return !page.isEmpty() && !numeric;
}

void Backend::addPaging(ApiCall &c, const QString &page, int limit)
{
    if (isCursor(page))
        c.query.addQueryItem(QStringLiteral("page_cursor"), page);
    else
        c.query.addQueryItem(QStringLiteral("page"), QString::number(pageNumber(page)));
    c.query.addQueryItem(QStringLiteral("limit"), QString::number(limit));
}

// Image if the server says so (Lemmy url_content_type, PieFed post_type)
// or the URL looks like one.
QString Backend::postKind(const QString &url, const QString &contentType, const QString &postType)
{
    static const QRegExp imageExt(QStringLiteral("\\.(jpe?g|png|gif|webp|avif|heic|heif|jxl|bmp|tiff?|svg|ico)(\\?.*)?$"), Qt::CaseInsensitive);
    static const QRegExp videoExt(QStringLiteral("\\.(mp4|webm|mov|m4v|gifv)(\\?.*)?$"), Qt::CaseInsensitive);
    // Lemmy's image proxy has no ".jpg" at the end, and PieFed calls such a post a "Link"
    static const QRegExp imageProxy(QStringLiteral("/api/v\\d/image[_/]proxy\\?"), Qt::CaseInsensitive);
    if (url.isEmpty())
        return postType == QLatin1String("Poll") ? QStringLiteral("poll") : QStringLiteral("text");
    if (contentType.startsWith(QLatin1String("image/")) || postType == QLatin1String("Image")
            || QRegExp(imageExt).indexIn(url) >= 0 || url.contains(QLatin1String("/pictrs/image/"))
            || QRegExp(imageProxy).indexIn(url) >= 0)
        return QStringLiteral("image");
    if (contentType.startsWith(QLatin1String("video/")) || postType == QLatin1String("Video")
            || QRegExp(videoExt).indexIn(url) >= 0)
        return QStringLiteral("video");
    return QStringLiteral("link");
}

QString Backend::videoUrl(const QString &url, const QString &contentType, const QString &embedUrl)
{
    static const QRegExp direct(QStringLiteral("\\.(mp4|webm|mov|m4v)(\\?.*)?$"), Qt::CaseInsensitive);
    static const QRegExp gifv(QStringLiteral("\\.gifv(\\?.*)?$"), Qt::CaseInsensitive);
    if (!url.isEmpty()) {
        if (contentType.startsWith(QLatin1String("video/")) || QRegExp(direct).indexIn(url) >= 0)
            return url;
        QRegExp g(gifv);
        if (g.indexIn(url) >= 0)      // imgur: .gifv is an HTML page around .mp4
            return url.left(g.pos()) + QStringLiteral(".mp4");
    }
    if (!embedUrl.isEmpty() && QRegExp(direct).indexIn(embedUrl) >= 0)
        return embedUrl;
    return QString();
}

QJsonArray Backend::listOf(const QJsonObject &resp, const char *key)
{
    const QJsonValue v = resp.value(QLatin1String(key));
    return v.isArray() ? v.toArray() : resp.value(QLatin1String("items")).toArray();
}

ApiCall Backend::get(const QString &path)
{
    ApiCall c;
    c.method = QStringLiteral("GET");
    c.path = path;
    return c;
}

ApiCall Backend::post(const QString &path, const QJsonObject &body)
{
    ApiCall c;
    c.method = QStringLiteral("POST");
    c.path = path;
    c.body = body;
    return c;
}

ApiCall Backend::put(const QString &path, const QJsonObject &body)
{
    ApiCall c = post(path, body);
    c.method = QStringLiteral("PUT");
    return c;
}

ApiCall Backend::del(const QString &path, const QJsonObject &body)
{
    ApiCall c = post(path, body);
    c.method = QStringLiteral("DELETE");
    return c;
}

static QJsonObject J(std::initializer_list<QPair<QString, QJsonValue> > kv)
{
    QJsonObject o;
    for (const auto &p : kv)
        o.insert(p.first, p.second);
    return o;
}

// ---------------------------------------------------------------------------
// Request defaults (identical on Lemmy v3 and PieFed; v4 overrides some)
// ---------------------------------------------------------------------------
QStringList Backend::communityListingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed";
}

ApiCall Backend::site() const { return get(QStringLiteral("/site")); }
ApiCall Backend::unreadCount() const { return get(QStringLiteral("/user/unread_count")); }

ApiCall Backend::getPost(int postId) const
{
    ApiCall c = get(QStringLiteral("/post"));
    c.query.addQueryItem(QStringLiteral("id"), QString::number(postId));
    return c;
}

ApiCall Backend::deletePost(int postId, bool deleted) const
{
    return post(QStringLiteral("/post/delete"), J({{"post_id", postId}, {"deleted", deleted}}));
}

ApiCall Backend::votePost(int postId, int score) const
{
    return post(QStringLiteral("/post/like"), J({{"post_id", postId}, {"score", score}}));
}

ApiCall Backend::savePost(int postId, bool save) const
{
    return put(QStringLiteral("/post/save"), J({{"post_id", postId}, {"save", save}}));
}

ApiCall Backend::reportPost(int postId, const QString &reason) const
{
    return post(QStringLiteral("/post/report"), J({{"post_id", postId}, {"reason", reason}}));
}

ApiCall Backend::lockPost(int postId, bool locked, const QString &reason) const
{
    QJsonObject b = J({{"post_id", postId}, {"locked", locked}});
    if (!reason.isEmpty())
        b.insert(QStringLiteral("reason"), reason);   // v4 requires it; others ignore
    return post(QStringLiteral("/post/lock"), b);
}

ApiCall Backend::routed(const char *method, const char *path, const QVariantMap &args)
{
    ApiCall c;
    c.method = QLatin1String(method);
    c.path = QLatin1String(path);
    if (c.method == QLatin1String("GET")) {
        for (auto it = args.constBegin(); it != args.constEnd(); ++it)
            c.query.addQueryItem(it.key(), it.value().type() == QVariant::Bool
                                 ? (it.value().toBool() ? QStringLiteral("true") : QStringLiteral("false"))
                                 : it.value().toString());
    } else {
        c.body = QJsonObject::fromVariantMap(args);
    }
    return c;
}

double Backend::imageRatio(const QJsonObject &pv)
{
    QJsonObject d = obj(pv, "image_details");
    if (d.isEmpty())
        d = obj(obj(pv, "post"), "image_details");
    const int w = num(d, "width"), h = num(d, "height");
    return w > 0 && h > 0 ? double(h) / w : 0;
}

ApiCall Backend::featurePost(int postId, bool featured) const
{
    return post(QStringLiteral("/post/feature"),
                J({{"post_id", postId}, {"featured", featured}, {"feature_type", QStringLiteral("Community")}}));
}

ApiCall Backend::removePost(int postId, bool removed, const QString &reason) const
{
    return post(QStringLiteral("/post/remove"), J({{"post_id", postId}, {"removed", removed}, {"reason", reason}}));
}

ApiCall Backend::listComments(int postId, const QString &sort, const QString &page, int parentId) const
{
    ApiCall c = get(QStringLiteral("/comment/list"));
    c.query.addQueryItem(QStringLiteral("post_id"), QString::number(postId));
    if (parentId > 0)
        c.query.addQueryItem(QStringLiteral("parent_id"), QString::number(parentId));
    c.query.addQueryItem(QStringLiteral("sort"), commentSorts().contains(sort) ? sort : defaultCommentSort());
    c.query.addQueryItem(QStringLiteral("max_depth"), QStringLiteral("8"));
    addPaging(c, page, 50);
    c.query.addQueryItem(QStringLiteral("type_"), QStringLiteral("All"));
    return c;
}

ApiCall Backend::getComment(int commentId) const
{
    ApiCall c = get(QStringLiteral("/comment"));
    c.query.addQueryItem(QStringLiteral("id"), QString::number(commentId));
    return c;
}

ApiCall Backend::createComment(int postId, int parentId, const QString &text) const
{
    QJsonObject b = J({{"content", text}, {"post_id", postId}});
    if (parentId > 0)
        b.insert(QStringLiteral("parent_id"), parentId);
    return post(QStringLiteral("/comment"), b);
}

ApiCall Backend::editComment(int commentId, const QString &text) const
{
    return put(QStringLiteral("/comment"), J({{"comment_id", commentId}, {"content", text}}));
}

ApiCall Backend::deleteComment(int commentId, bool deleted) const
{
    return post(QStringLiteral("/comment/delete"), J({{"comment_id", commentId}, {"deleted", deleted}}));
}

ApiCall Backend::voteComment(int commentId, int score) const
{
    return post(QStringLiteral("/comment/like"), J({{"comment_id", commentId}, {"score", score}}));
}

ApiCall Backend::saveComment(int commentId, bool save) const
{
    return put(QStringLiteral("/comment/save"), J({{"comment_id", commentId}, {"save", save}}));
}

ApiCall Backend::reportComment(int commentId, const QString &reason) const
{
    return post(QStringLiteral("/comment/report"), J({{"comment_id", commentId}, {"reason", reason}}));
}

ApiCall Backend::removeComment(int commentId, bool removed, const QString &reason) const
{
    return post(QStringLiteral("/comment/remove"), J({{"comment_id", commentId}, {"removed", removed}, {"reason", reason}}));
}

ApiCall Backend::listCommunities(const QVariantMap &opts) const
{
    ApiCall c = get(QStringLiteral("/community/list"));
    QString sort = opts.value(QStringLiteral("sort")).toString();
    if (!communitySorts().contains(sort))
        sort = communitySorts().first();
    QString type = opts.value(QStringLiteral("type"), QStringLiteral("All")).toString();
    if (!communityListingTypes().contains(type))
        type = QStringLiteral("All");
    c.query.addQueryItem(QStringLiteral("type_"), type);
    c.query.addQueryItem(QStringLiteral("sort"), sort);
    c.query.addQueryItem(QStringLiteral("page"), QString::number(pageNumber(opts.value(QStringLiteral("page")).toString())));
    c.query.addQueryItem(QStringLiteral("limit"), QStringLiteral("50"));
    if (opts.value(QStringLiteral("showNsfw")).toBool())
        c.query.addQueryItem(QStringLiteral("show_nsfw"), QStringLiteral("true"));
    return c;
}

ApiCall Backend::getCommunity(const QString &nameOrId) const
{
    ApiCall c = get(QStringLiteral("/community"));
    bool isId = false;
    nameOrId.toInt(&isId);
    c.query.addQueryItem(isId ? QStringLiteral("id") : QStringLiteral("name"), nameOrId);
    return c;
}

ApiCall Backend::followCommunity(int communityId, bool follow) const
{
    return post(QStringLiteral("/community/follow"), J({{"community_id", communityId}, {"follow", follow}}));
}

ApiCall Backend::blockCommunity(int communityId, bool block) const
{
    return post(QStringLiteral("/community/block"), J({{"community_id", communityId}, {"block", block}}));
}

static void personKey(ApiCall &c, const QString &nameOrId)
{
    bool isId = false;
    nameOrId.toInt(&isId);
    c.query.addQueryItem(isId ? QStringLiteral("person_id") : QStringLiteral("username"), nameOrId);
}

// v3/PieFed: GET /user returns details *and* the posts/comments page.
ApiCall Backend::getPerson(const QString &nameOrId, const QString &page) const
{
    ApiCall c = get(QStringLiteral("/user"));
    personKey(c, nameOrId);
    c.query.addQueryItem(QStringLiteral("sort"), QStringLiteral("New"));
    c.query.addQueryItem(QStringLiteral("page"), QString::number(pageNumber(page)));
    c.query.addQueryItem(QStringLiteral("limit"), QStringLiteral("20"));
    return c;
}

// Saved items come from the same endpoint with saved_only (own profile).
ApiCall Backend::personContent(const QString &nameOrId, const QString &page, bool saved) const
{
    if (!saved)
        return ApiCall();
    ApiCall c = getPerson(nameOrId, page);
    c.query.addQueryItem(QStringLiteral("saved_only"), QStringLiteral("true"));
    return c;
}

ApiCall Backend::blockPerson(int personId, bool block) const
{
    return post(QStringLiteral("/user/block"), J({{"person_id", personId}, {"block", block}}));
}

ApiCall Backend::markAllRead() const
{
    return post(QStringLiteral("/user/mark_all_as_read"));
}

ApiCall Backend::sendMessage(int recipientId, const QString &text) const
{
    return post(QStringLiteral("/private_message"), J({{"content", text}, {"recipient_id", recipientId}}));
}

ApiCall Backend::deleteMessage(int messageId) const
{
    return post(QStringLiteral("/private_message/delete"), J({{"private_message_id", messageId}, {"deleted", true}}));
}

ApiCall Backend::resolveObject(const QString &q) const
{
    ApiCall c = get(QStringLiteral("/resolve_object"));
    c.query.addQueryItem(QStringLiteral("q"), q);
    return c;
}

// Lemmy 0.19 pict-rs: {"msg":"ok","files":[{"file":"x.png",...}]}
// PieFed: {"url": "..."}; Lemmy 1.x: {"image_url": "...", "filename": "..."}
QString Backend::uploadedUrl(const QJsonObject &resp, const QString &baseUrl) const
{
    QString u = str(resp, "url");
    if (u.isEmpty())
        u = str(resp, "image_url");
    if (u.isEmpty()) {
        const QJsonArray files = resp.value(QLatin1String("files")).toArray();
        if (!files.isEmpty())
            u = baseUrl + QStringLiteral("/pictrs/image/") + str(files.first().toObject(), "file");
    }
    return u;
}

// ---------------------------------------------------------------------------
// Aggregate normalisers
// ---------------------------------------------------------------------------
QString Backend::tokenFromLogin(const QJsonObject &resp) const
{
    return str(resp, "jwt");
}

// v3/PieFed: /site carries my_user and site_view/site.
QVariantMap Backend::normSite(const QJsonObject &resp, const QJsonObject &account) const
{
    Q_UNUSED(account)
    QVariantMap m;
    const QJsonObject my = obj(resp, "my_user");
    const QVariantMap me = normPerson(obj(obj(my, "local_user_view"), "person"));
    m.insert(QStringLiteral("personId"), me.value(QStringLiteral("id")));
    m.insert(QStringLiteral("username"), me.value(QStringLiteral("name")));
    m.insert(QStringLiteral("displayName"), me.value(QStringLiteral("displayName")));
    m.insert(QStringLiteral("avatar"), me.value(QStringLiteral("avatar")));
    QVariantList mods;
    for (const QJsonValue &v : my.value(QLatin1String("moderates")).toArray())
        mods.append(num(obj(v.toObject(), "community"), "id"));
    m.insert(QStringLiteral("moderates"), mods);
    m.insert(QStringLiteral("follows"), normFollows(my.value(QLatin1String("follows")).toArray(),
                                                    my.value(QLatin1String("moderates")).toArray()));
    // Lemmy: local_user.admin. PieFed has no such flag; it lists admins.
    bool admin = flag(obj(obj(my, "local_user_view"), "local_user"), "admin");
    const int myId = me.value(QStringLiteral("id")).toInt();
    for (const QJsonValue &v : resp.value(QLatin1String("admins")).toArray())
        if (myId > 0 && num(obj(v.toObject(), "person"), "id") == myId)
            admin = true;
    m.insert(QStringLiteral("isAdmin"), admin);
    const QVariantMap acc = normAccount(resp, my);
    for (auto it = acc.constBegin(); it != acc.constEnd(); ++it)
        m.insert(it.key(), it.value());
    QJsonObject site = obj(obj(resp, "site_view"), "site");
    if (site.isEmpty())
        site = obj(resp, "site");   // PieFed
    m.insert(QStringLiteral("siteName"), str(site, "name"));
    m.insert(QStringLiteral("siteIcon"), str(site, "icon"));
    m.insert(QStringLiteral("siteDescription"), nonEmpty(str(site, "sidebar"), str(site, "description")));
    m.insert(QStringLiteral("version"), str(resp, "version"));
    return m;
}

// my_user.follows[] (CommunityFollowerView) -> communities, A-Z. Communities
// the user moderates (CommunityModeratorView, same "community" key) are added
// too, once, flagged "moderated": they belong in the user's own list.
QVariantList Backend::normFollows(const QJsonArray &follows, const QJsonArray &moderates) const
{
    QList<QVariantMap> list;
    QSet<qint64> seen, modIds;
    for (const QJsonValue &v : moderates)
        modIds.insert(qint64(obj(v.toObject(), "community").value(QLatin1String("id")).toDouble()));
    for (const QJsonValue &v : follows) {
        QJsonObject wrapped;
        wrapped.insert(QStringLiteral("community"), obj(v.toObject(), "community"));
        wrapped.insert(QStringLiteral("subscribed"), QStringLiteral("Subscribed"));
        wrapped.insert(QStringLiteral("community_actions"), QJsonObject{{QStringLiteral("follow_state"), QStringLiteral("accepted")}});
        QVariantMap c = normCommunity(wrapped);
        const qint64 id = c.value(QStringLiteral("id")).toLongLong();
        if (seen.contains(id))
            continue;
        seen.insert(id);
        if (modIds.contains(id))
            c.insert(QStringLiteral("moderated"), true);
        list.append(c);
    }
    for (const QJsonValue &v : moderates) {
        QJsonObject wrapped;
        wrapped.insert(QStringLiteral("community"), obj(v.toObject(), "community"));
        QVariantMap c = normCommunity(wrapped);
        const qint64 id = c.value(QStringLiteral("id")).toLongLong();
        if (seen.contains(id))
            continue;
        seen.insert(id);
        c.insert(QStringLiteral("moderated"), true);
        list.append(c);
    }
    std::sort(list.begin(), list.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a.value(QStringLiteral("name")).toString().compare(b.value(QStringLiteral("name")).toString(), Qt::CaseInsensitive) < 0;
    });
    QVariantList out;
    for (const QVariantMap &c : list)
        out.append(c);
    return out;
}

QVariantMap Backend::normUnread(const QJsonObject &resp) const
{
    QVariantMap m;
    const int r = num(resp, "replies"), me = num(resp, "mentions"), pm = num(resp, "private_messages");
    m.insert(QStringLiteral("replies"), r);
    m.insert(QStringLiteral("mentions"), me);
    m.insert(QStringLiteral("messages"), pm);
    m.insert(QStringLiteral("total"), r + me + pm);
    return m;
}

QVariantList Backend::normPosts(const QJsonObject &resp) const
{
    QVariantList out;
    for (const QJsonValue &v : listOf(resp, "posts"))
        out.append(normPost(v.toObject()));
    return out;
}

QVariantList Backend::normComments(const QJsonObject &resp) const
{
    QVariantList flat;
    for (const QJsonValue &v : listOf(resp, "comments"))
        flat.append(normComment(v.toObject()));
    return orderCommentTree(flat);
}

QVariantList Backend::normCommunities(const QJsonObject &resp) const
{
    QVariantList out;
    for (const QJsonValue &v : listOf(resp, "communities"))
        out.append(normCommunity(v.toObject()));
    return out;
}

QVariantMap Backend::normSearch(const QJsonObject &resp) const
{
    QVariantMap out;
    out.insert(QStringLiteral("posts"), normPosts(resp));
    out.insert(QStringLiteral("communities"), normCommunities(resp));
    QVariantList comments;
    for (const QJsonValue &v : resp.value(QLatin1String("comments")).toArray())
        comments.append(normComment(v.toObject()));
    out.insert(QStringLiteral("comments"), comments);
    // 0.19/PieFed: "users"; Lemmy 1.x: "persons". Both are PersonView.
    QJsonArray userArr = resp.value(QLatin1String("users")).toArray();
    if (userArr.isEmpty())
        userArr = resp.value(QLatin1String("persons")).toArray();
    QVariantList users;
    for (const QJsonValue &v : userArr)
        users.append(normPersonView(v.toObject()));
    out.insert(QStringLiteral("users"), users);
    return out;
}

static QVariantList moderatorList(const Backend *be, const QJsonArray &arr)
{
    QVariantList mods;
    for (const QJsonValue &v : arr)
        mods.append(be->normPerson(obj(v.toObject(), "moderator")));
    return mods;
}

QVariantMap Backend::normGetPost(const QJsonObject &resp) const
{
    QVariantMap m = normPost(obj(resp, "post_view"));
    const QJsonObject cv = obj(resp, "community_view");
    if (!cv.isEmpty())
        m.insert(QStringLiteral("communityView"), normCommunity(cv));
    m.insert(QStringLiteral("moderators"), moderatorList(this, resp.value(QLatin1String("moderators")).toArray()));
    QVariantList cross;
    for (const QJsonValue &v : resp.value(QLatin1String("cross_posts")).toArray())
        cross.append(normPost(v.toObject()));
    m.insert(QStringLiteral("crossPosts"), cross);
    return m;
}

QVariantMap Backend::normGetCommunity(const QJsonObject &resp) const
{
    QVariantMap m = normCommunity(obj(resp, "community_view"));
    m.insert(QStringLiteral("moderators"), moderatorList(this, resp.value(QLatin1String("moderators")).toArray()));
    return m;
}

QVariantMap Backend::normPersonContent(const QJsonObject &resp) const
{
    QVariantMap m;
    m.insert(QStringLiteral("posts"), normPosts(resp));
    QVariantList comments;
    for (const QJsonValue &v : resp.value(QLatin1String("comments")).toArray())
        comments.append(normComment(v.toObject()));
    m.insert(QStringLiteral("comments"), comments);
    return m;
}

QVariantMap Backend::normPersonDetails(const QJsonObject &resp) const
{
    QVariantMap m;
    m.insert(QStringLiteral("person"), normPersonView(obj(resp, "person_view")));
    QVariantList moderates;
    for (const QJsonValue &v : resp.value(QLatin1String("moderates")).toArray()) {
        QJsonObject wrapped;
        wrapped.insert(QStringLiteral("community"), obj(v.toObject(), "community"));
        moderates.append(normCommunity(wrapped));
    }
    m.insert(QStringLiteral("moderates"), moderates);
    const QVariantMap content = normPersonContent(resp);
    m.insert(QStringLiteral("posts"), content.value(QStringLiteral("posts")));
    m.insert(QStringLiteral("comments"), content.value(QStringLiteral("comments")));
    return m;
}

QVariantMap Backend::normResolve(const QJsonObject &resp) const
{
    QVariantMap m;
    if (resp.value(QLatin1String("post")).isObject())
        m.insert(QStringLiteral("post"), normPost(obj(resp, "post")));
    if (resp.value(QLatin1String("comment")).isObject())
        m.insert(QStringLiteral("comment"), normComment(obj(resp, "comment")));
    if (resp.value(QLatin1String("community")).isObject())
        m.insert(QStringLiteral("community"), normCommunity(obj(resp, "community")));
    if (resp.value(QLatin1String("person")).isObject())
        m.insert(QStringLiteral("person"), normPersonView(obj(resp, "person")));
    return m;
}

// ---------------------------------------------------------------------------
// Moderation / admin (Lemmy v3 shapes; PieFed and v4 override what differs)
// ---------------------------------------------------------------------------
QVariantMap Backend::modCaps() const
{
    QVariantMap m;
    m.insert(QStringLiteral("purge"), true);
    m.insert(QStringLiteral("siteBanExpiry"), true);
    m.insert(QStringLiteral("communityBanRemoveData"), true);
    m.insert(QStringLiteral("denyReason"), true);
    m.insert(QStringLiteral("siteBanReasonMax"), 0);
    m.insert(QStringLiteral("reasonRequired"), false);
    return m;
}

ApiCall Backend::reportCount(int communityId) const
{
    ApiCall c = get(QStringLiteral("/user/report_count"));
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

ApiCall Backend::registrationCount() const
{
    return get(QStringLiteral("/admin/registration_application/count"));
}

ApiCall Backend::listReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId) const
{
    ApiCall c = get(kind == QLatin1String("message") ? pmReportPath() + QStringLiteral("/list")
                    : kind == QLatin1String("comment") ? QStringLiteral("/comment/report/list")
                                                       : QStringLiteral("/post/report/list"));
    addPaging(c, page, 20);
    c.query.addQueryItem(QStringLiteral("unresolved_only"), unresolvedOnly ? QStringLiteral("true") : QStringLiteral("false"));
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

ApiCall Backend::resolveReport(const QString &kind, int reportId, bool resolved) const
{
    return put(kind == QLatin1String("message") ? pmReportPath() + QStringLiteral("/resolve")
               : kind == QLatin1String("comment") ? QStringLiteral("/comment/report/resolve")
                                                  : QStringLiteral("/post/report/resolve"),
               J({{"report_id", reportId}, {"resolved", resolved}}));
}

ApiCall Backend::listRegistrations(const QString &page, bool pendingOnly) const
{
    ApiCall c = get(QStringLiteral("/admin/registration_application/list"));
    addPaging(c, page, 20);
    c.query.addQueryItem(QStringLiteral("unread_only"), pendingOnly ? QStringLiteral("true") : QStringLiteral("false"));
    return c;
}

ApiCall Backend::approveRegistration(int appId, int personId, bool approve, const QString &reason) const
{
    Q_UNUSED(personId)
    QJsonObject b = J({{"id", appId}, {"approve", approve}});
    if (!approve && !reason.isEmpty())
        b.insert(QStringLiteral("deny_reason"), reason);
    return put(QStringLiteral("/admin/registration_application/approve"), b);
}

ApiCall Backend::banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                                  const QString &reason, qint64 expires) const
{
    QJsonObject b = J({{"community_id", communityId}, {"person_id", personId}, {"ban", ban}, {"remove_data", removeData}});
    if (!reason.isEmpty())
        b.insert(QStringLiteral("reason"), reason);
    if (ban && expires > 0)
        b.insert(QStringLiteral("expires"), double(expires));
    return post(QStringLiteral("/community/ban_user"), b);
}

ApiCall Backend::banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const
{
    QJsonObject b = J({{"person_id", personId}, {"ban", ban}, {"remove_data", removeData}});
    if (!reason.isEmpty())
        b.insert(QStringLiteral("reason"), reason);
    if (ban && expires > 0)
        b.insert(QStringLiteral("expires"), double(expires));
    return post(QStringLiteral("/user/ban"), b);
}

ApiCall Backend::purge(const QString &kind, int id, const QString &reason) const
{
    static const char *const kinds[] = {"post", "comment", "person", "community"};
    for (const char *k : kinds) {
        if (kind == QLatin1String(k)) {
            QJsonObject b;
            b.insert(kind + QStringLiteral("_id"), id);
            if (!reason.isEmpty())
                b.insert(QStringLiteral("reason"), reason);
            return post(QStringLiteral("/admin/purge/") + kind, b);
        }
    }
    return ApiCall();
}

ApiCall Backend::modlog(const QString &page, int communityId, int personId) const
{
    ApiCall c = get(QStringLiteral("/modlog"));
    // Lemmy 0.19 fills the limit for each of its 15 kinds of action: 20 meant up to 300
    // entries and half a megabyte, so slow that the page looked stuck. 5 a kind is plenty.
    addPaging(c, page, software() == QLatin1String("lemmy") ? 5 : 20);
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    if (personId > 0)
        c.query.addQueryItem(QStringLiteral("other_person_id"), QString::number(personId));
    return c;
}

static QString published(const QJsonObject &o)
{
    return nonEmpty(str(o, "published"), str(o, "published_at"));
}

// One report view. Lemmy and PieFed agree: `creator` is the reporter and
// post_creator / comment_creator the author. The rest is an ordinary
// post/comment view once creator is swapped back to the author.
QVariantMap Backend::normReport(const QJsonObject &view, const QString &kind) const
{
    if (kind == QLatin1String("message")) {     // the same shape on all three servers
        const QJsonObject r = obj(view, "private_message_report");
        const QJsonObject resolver = obj(view, "resolver");
        QVariantMap m;
        m.insert(QStringLiteral("kind"), QStringLiteral("message"));
        m.insert(QStringLiteral("id"), num(r, "id"));
        m.insert(QStringLiteral("reason"), str(r, "reason"));
        m.insert(QStringLiteral("resolved"), flag(r, "resolved"));
        m.insert(QStringLiteral("publishedMs"), parseTimestamp(published(r)));
        m.insert(QStringLiteral("reporter"), normPerson(obj(view, "creator")));
        m.insert(QStringLiteral("resolver"), resolver.isEmpty() ? QVariant() : QVariant(normPerson(resolver)));
        m.insert(QStringLiteral("author"), normPerson(obj(view, "private_message_creator")));
        m.insert(QStringLiteral("originalText"), nonEmpty(str(obj(view, "private_message"), "content"), str(r, "original_pm_text")));
        m.insert(QStringLiteral("post"), QVariant());
        m.insert(QStringLiteral("comment"), QVariant());
        m.insert(QStringLiteral("community"), QVariant());
        return m;
    }
    const bool isComment = kind == QLatin1String("comment");
    const QJsonObject r = obj(view, isComment ? "comment_report" : "post_report");
    const QJsonObject author = obj(view, isComment ? "comment_creator" : "post_creator");
    QJsonObject content = view;
    content.insert(QStringLiteral("creator"), author);

    QVariantMap m;
    m.insert(QStringLiteral("kind"), isComment ? QStringLiteral("comment") : QStringLiteral("post"));
    m.insert(QStringLiteral("id"), num(r, "id"));
    QString reason = str(r, "reason");
    const QString extra = str(r, "description");     // PieFed: free text next to the category
    if (!extra.isEmpty())
        reason = reason.isEmpty() ? extra : reason + QStringLiteral(" — ") + extra;
    m.insert(QStringLiteral("reason"), reason);
    m.insert(QStringLiteral("resolved"), flag(r, "resolved"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(published(r)));
    m.insert(QStringLiteral("reporter"), normPerson(obj(view, "creator")));
    const QJsonObject resolver = obj(view, "resolver");
    m.insert(QStringLiteral("resolver"), resolver.isEmpty() ? QVariant() : QVariant(normPerson(resolver)));
    m.insert(QStringLiteral("author"), normPerson(author));
    if (isComment) {
        const QVariantMap c = normComment(content);
        m.insert(QStringLiteral("comment"), c);
        m.insert(QStringLiteral("post"), c.value(QStringLiteral("post")));
        m.insert(QStringLiteral("community"), c.value(QStringLiteral("community")));
    } else {
        const QVariantMap p = normPost(content);
        m.insert(QStringLiteral("post"), p);
        m.insert(QStringLiteral("comment"), QVariant());
        m.insert(QStringLiteral("community"), p.value(QStringLiteral("community")));
    }
    m.insert(QStringLiteral("originalTitle"), str(r, "original_post_name"));
    m.insert(QStringLiteral("originalBody"), str(r, "original_post_body"));
    m.insert(QStringLiteral("originalUrl"), str(r, "original_post_url"));
    m.insert(QStringLiteral("originalText"), str(r, "original_comment_text"));
    return m;
}

QVariantList Backend::normReports(const QJsonObject &resp, const QString &kind) const
{
    QVariantList out;
    const bool isComment = kind == QLatin1String("comment");
    const char *key = kind == QLatin1String("message") ? "private_message_reports" : isComment ? "comment_reports" : "post_reports";
    for (const QJsonValue &v : resp.value(QLatin1String(key)).toArray())
        out.append(normReport(v.toObject(), kind));
    return out;
}

// Lemmy v3/v4: RegistrationApplicationView (v4 wraps them in items[]).
QVariantList Backend::normRegistrations(const QJsonObject &resp) const
{
    QJsonArray list = resp.value(QLatin1String("registration_applications")).toArray();
    if (list.isEmpty())
        list = resp.value(QLatin1String("items")).toArray();
    QVariantList out;
    for (const QJsonValue &v : list) {
        const QJsonObject view = v.toObject();
        const QJsonObject a = obj(view, "registration_application");
        const QVariantMap person = normPerson(obj(view, "creator"));
        const QJsonObject admin = obj(view, "admin");
        const QString deny = str(a, "deny_reason");
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(a, "id"));
        m.insert(QStringLiteral("personId"), person.value(QStringLiteral("id")));
        m.insert(QStringLiteral("name"), person.value(QStringLiteral("name")));
        m.insert(QStringLiteral("person"), person);
        m.insert(QStringLiteral("answer"), str(a, "answer"));
        m.insert(QStringLiteral("email"), str(obj(view, "creator_local_user"), "email"));
        m.insert(QStringLiteral("publishedMs"), parseTimestamp(published(a)));
        const bool decided = num(a, "admin_id") > 0 || !admin.isEmpty();
        // Lemmy marks the outcome on the person (accepted_application); a denial needs no
        // reason, so the reason alone showed some denied people as approved
        const QJsonObject lu = obj(view, "creator_local_user");
        const bool accepted = lu.contains(QLatin1String("accepted_application")) ? flag(lu, "accepted_application") : deny.isEmpty();
        m.insert(QStringLiteral("status"), !decided ? QStringLiteral("pending")
                                         : accepted ? QStringLiteral("approved") : QStringLiteral("denied"));
        m.insert(QStringLiteral("denyReason"), deny);
        m.insert(QStringLiteral("admin"), admin.isEmpty() ? QVariant() : QVariant(normPerson(admin)));
        out.append(m);
    }
    return out;
}

QVariantMap Backend::normReportCount(const QJsonObject &resp) const
{
    QVariantMap m;
    if (resp.contains(QLatin1String("registration_applications")))
        m.insert(QStringLiteral("registrations"), num(resp, "registration_applications"));
    if (resp.contains(QLatin1String("post_reports")) || resp.contains(QLatin1String("comment_reports")))
        m.insert(QStringLiteral("reports"), num(resp, "post_reports") + num(resp, "comment_reports")
                                            + num(resp, "private_message_reports"));
    return m;
}

// Lemmy v3 / PieFed modlog: one array per action type, each view holding
// an action object (when_, reason, a boolean) plus the people and things
// involved. Merged and sorted newest first; kinds use the v4 names.
QVariantList Backend::normModlog(const QJsonObject &resp) const
{
    struct Spec { const char *list; const char *action; const char *kind; const char *flagKey; bool revertWhen; };
    static const Spec specs[] = {
        {"removed_posts", "mod_remove_post", "mod_remove_post", "removed", false},
        {"locked_posts", "mod_lock_post", "mod_lock_post", "locked", false},
        {"featured_posts", "mod_feature_post", "mod_feature_post_community", "featured", false},
        {"removed_comments", "mod_remove_comment", "mod_remove_comment", "removed", false},
        {"removed_communities", "mod_remove_community", "admin_remove_community", "removed", false},
        {"banned_from_community", "mod_ban_from_community", "mod_ban_from_community", "banned", false},
        {"banned", "mod_ban", "admin_ban", "banned", false},
        {"added_to_community", "mod_add_community", "mod_add_to_community", "removed", true},
        {"transferred_to_community", "mod_transfer_community", "mod_transfer_community", "", false},
        {"added", "mod_add", "admin_add", "removed", true},
        {"admin_purged_persons", "admin_purge_person", "admin_purge_person", "", false},
        {"admin_purged_communities", "admin_purge_community", "admin_purge_community", "", false},
        {"admin_purged_posts", "admin_purge_post", "admin_purge_post", "", false},
        {"admin_purged_comments", "admin_purge_comment", "admin_purge_comment", "", false},
        {"hidden_communities", "mod_hide_community", "mod_change_community_visibility", "hidden", false},
    };
    QList<QVariantMap> all;
    for (const Spec &sp : specs) {
        for (const QJsonValue &v : resp.value(QLatin1String(sp.list)).toArray()) {
            const QJsonObject view = v.toObject();
            const QJsonObject a = obj(view, sp.action);
            QVariantMap m;
            m.insert(QStringLiteral("id"), num(a, "id"));
            m.insert(QStringLiteral("kind"), QString::fromLatin1(sp.kind));
            bool revert = false;
            if (*sp.flagKey && a.contains(QLatin1String(sp.flagKey)))
                revert = flag(a, sp.flagKey) == sp.revertWhen;
            m.insert(QStringLiteral("revert"), revert);
            m.insert(QStringLiteral("reason"), str(a, "reason"));
            m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(a, "when_")));
            m.insert(QStringLiteral("expiresMs"), parseTimestamp(str(a, "expires")));
            QJsonObject mod = obj(view, "moderator");
            if (mod.isEmpty())
                mod = obj(view, "admin");
            m.insert(QStringLiteral("moderator"), mod.isEmpty() ? QVariant() : QVariant(normPerson(mod)));
            QJsonObject target = obj(view, "banned_person");
            if (target.isEmpty()) target = obj(view, "modded_person");
            if (target.isEmpty()) target = obj(view, "commenter");
            m.insert(QStringLiteral("person"), target.isEmpty() ? QVariant() : QVariant(normPerson(target)));
            const QJsonObject c = obj(view, "community");
            m.insert(QStringLiteral("community"), c.isEmpty() ? QVariant()
                     : QVariant(normCommunity(QJsonObject{{QStringLiteral("community"), c}})));
            const QJsonObject p = obj(view, "post");
            if (!p.isEmpty()) {
                QVariantMap pm;
                pm.insert(QStringLiteral("id"), num(p, "id"));
                pm.insert(QStringLiteral("title"), nonEmpty(str(p, "name"), str(p, "title")));
                m.insert(QStringLiteral("post"), pm);
            } else {
                m.insert(QStringLiteral("post"), QVariant());
            }
            const QJsonObject cm = obj(view, "comment");
            if (!cm.isEmpty()) {
                QVariantMap x;
                x.insert(QStringLiteral("id"), num(cm, "id"));
                x.insert(QStringLiteral("postId"), num(cm, "post_id"));
                x.insert(QStringLiteral("body"), nonEmpty(str(cm, "content"), str(cm, "body")));
                m.insert(QStringLiteral("comment"), x);
            } else {
                m.insert(QStringLiteral("comment"), QVariant());
            }
            all.append(m);
        }
    }
    std::stable_sort(all.begin(), all.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a.value(QStringLiteral("publishedMs")).toLongLong() > b.value(QStringLiteral("publishedMs")).toLongLong();
    });
    QVariantList out;
    for (const QVariantMap &m : all)
        out.append(m);
    return out;
}

// ---------------------------------------------------------------------------
// Account settings: Lemmy v3 paths (PieFed and v4 override)
// ---------------------------------------------------------------------------
ApiCall Backend::changePassword(const QString &oldPassword, const QString &newPassword) const
{
    return put(QStringLiteral("/user/change_password"),
               J({{"old_password", oldPassword}, {"new_password", newPassword}, {"new_password_verify", newPassword}}));
}

ApiCall Backend::totpGenerate() const { return post(QStringLiteral("/user/totp/generate")); }

ApiCall Backend::totpUpdate(const QString &token, bool enabled) const
{
    return post(QStringLiteral("/user/totp/update"), J({{"totp_token", token}, {"enabled", enabled}}));
}

QList<ApiCall> Backend::blockInstance(int instanceId, bool block) const
{
    return QList<ApiCall>() << post(QStringLiteral("/site/block"), J({{"instance_id", instanceId}, {"block", block}}));
}

UploadSpec Backend::profileImageUpload(const QString &) const
{
    UploadSpec u;
    u.cookieAuth = false;
    return u;
}

ApiCall Backend::clearProfileImage(const QString &) const { return ApiCall(); }

// ---------------------------------------------------------------------------
// PieFed topics and feeds
// ---------------------------------------------------------------------------
// PieFed's topic and feed lists: nested via children, or flat with
// parent_topic_id / parent_feed_id. Either way a tree, children A-Z.
QVariantList Backend::normTopicTree(const QJsonObject &resp, const char *key) const
{
    QList<QJsonObject> flat;
    std::function<void(const QJsonArray &, int)> walk = [&](const QJsonArray &arr, int parent) {
        for (const QJsonValue &v : arr) {
            QJsonObject o = v.toObject();
            if (parent && !o.contains(QLatin1String("parent_topic_id")) && !o.contains(QLatin1String("parent_feed_id")))
                o.insert(QStringLiteral("parent_topic_id"), parent);
            flat.append(o);
            walk(o.value(QLatin1String("children")).toArray(), num(o, "id"));
        }
    };
    walk(resp.value(QLatin1String(key)).toArray(), 0);

    QMap<int, QVariantMap> byId;
    QList<int> order;
    QMap<int, int> parentOf;
    for (const QJsonObject &o : flat) {
        const int id = num(o, "id");
        if (byId.contains(id))
            continue;
        QVariantMap m;
        m.insert(QStringLiteral("id"), id);
        m.insert(QStringLiteral("name"), nonEmpty(str(o, "title"), str(o, "name")));
        m.insert(QStringLiteral("slug"), str(o, "name"));
        m.insert(QStringLiteral("description"), str(o, "description"));
        m.insert(QStringLiteral("communitiesCount"), num(o, "communities_count"));
        m.insert(QStringLiteral("subscribers"), num(o, "subscriptions_count"));
        m.insert(QStringLiteral("subscribed"), flag(o, "subscribed"));
        m.insert(QStringLiteral("activityAlert"), flag(o, "activity_alert"));   // topics: notified of new posts
        m.insert(QStringLiteral("nsfw"), flag(o, "nsfw"));
        m.insert(QStringLiteral("userId"), num(o, "user_id"));          // feeds: who made it
        m.insert(QStringLiteral("actorId"), str(o, "actor_id"));
        QVariantList comms;
        for (const QJsonValue &c : o.value(QLatin1String("communities")).toArray())
            comms.append(normCommunity(QJsonObject{{QStringLiteral("community"), c.toObject()}}));
        m.insert(QStringLiteral("communities"), comms);
        m.insert(QStringLiteral("children"), QVariantList());
        byId.insert(id, m);
        order.append(id);
        const int parent = o.value(QLatin1String("parent_topic_id")).toInt(o.value(QLatin1String("parent_feed_id")).toInt(0));
        parentOf.insert(id, parent);
    }
    // attach children bottom-up (deepest first) so nested copies are complete
    // (depth-capped: a parent loop in bad data must not recurse forever)
    std::function<QVariantMap(int, int)> build = [&](int id, int depth) -> QVariantMap {
        QVariantMap m = byId.value(id);
        QList<QVariantMap> kids;
        for (int cid : order)
            if (depth < 16 && parentOf.value(cid) == id && cid != id)
                kids.append(build(cid, depth + 1));
        std::sort(kids.begin(), kids.end(), [](const QVariantMap &a, const QVariantMap &b) {
            return a.value(QStringLiteral("name")).toString().compare(b.value(QStringLiteral("name")).toString(), Qt::CaseInsensitive) < 0;
        });
        QVariantList kl;
        for (const QVariantMap &k : kids)
            kl.append(k);
        m.insert(QStringLiteral("children"), kl);
        return m;
    };
    QVariantList roots;
    for (int id : order)
        if (!byId.contains(parentOf.value(id)) || parentOf.value(id) == id)
            roots.append(build(id, 0));
    return roots;
}
