// Lemmy 0.19 (/api/v3) and PieFed (/api/alpha).
// PieFed's API was modelled on Lemmy v3; the differences live in the
// PiefedBackend overrides and the field-name hooks.
// PieFed reference: pyfedi app/api/alpha/{routes,schema}.py.

#include "backend.h"
#include <algorithm>
#include "jsonutil.h"

#include <QDateTime>

static QJsonObject J(std::initializer_list<QPair<QString, QJsonValue> > kv)
{
    QJsonObject o;
    for (const auto &p : kv)
        o.insert(p.first, p.second);
    return o;
}

static void addPage(ApiCall &c, const QString &page, int limit)
{
    Backend::addPaging(c, page, limit);
}

// Shared post/list builder. Never send type_ on a community-scoped request:
// PieFed ignores community_id/community_name when type_=Subscribed is also
// present (confirmed by LemmyBeProxy) — harmless to omit on Lemmy too.
static ApiCall postList(const Backend *be, const QVariantMap &opts)
{
    ApiCall c = Backend::get(QStringLiteral("/post/list"));
    const int communityId = opts.value(QStringLiteral("communityId")).toInt();
    const QString communityName = opts.value(QStringLiteral("communityName")).toString();
    const int topicId = opts.value(QStringLiteral("topicId")).toInt();
    const int feedId = opts.value(QStringLiteral("feedId")).toInt();
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    else if (!communityName.isEmpty())
        c.query.addQueryItem(QStringLiteral("community_name"), communityName);
    else if (topicId > 0)            // PieFed only
        c.query.addQueryItem(QStringLiteral("topic_id"), QString::number(topicId));
    else if (feedId > 0)             // PieFed only
        c.query.addQueryItem(QStringLiteral("feed_id"), QString::number(feedId));
    else {
        QString type = opts.value(QStringLiteral("type"), QStringLiteral("All")).toString();
        if (!be->listingTypes().contains(type))
            type = QStringLiteral("All");
        c.query.addQueryItem(QStringLiteral("type_"), type);
    }
    QString sort = opts.value(QStringLiteral("sort")).toString();
    if (!be->postSorts().contains(sort))
        sort = be->defaultPostSort();
    c.query.addQueryItem(QStringLiteral("sort"), sort);
    if (opts.value(QStringLiteral("ignoreSticky")).toBool())        // PieFed: pinned posts in their own place
        c.query.addQueryItem(QStringLiteral("ignore_sticky"), QStringLiteral("true"));
    addPage(c, opts.value(QStringLiteral("page")).toString(), opts.value(QStringLiteral("limit"), 20).toInt());
    return c;
}

// ===========================================================================
// Lemmy 0.19
// ===========================================================================
QStringList LemmyBackend::postSorts() const
{
    return QStringList() << "Active" << "Hot" << "Scaled" << "New" << "Old"
                         << "MostComments" << "NewComments" << "Controversial"
                         << "TopHour" << "TopSixHour" << "TopTwelveHour" << "TopDay"
                         << "TopWeek" << "TopMonth" << "TopThreeMonths" << "TopSixMonths"
                         << "TopNineMonths" << "TopYear" << "TopAll";
}
QStringList LemmyBackend::commentSorts() const
{
    return QStringList() << "Hot" << "Top" << "New" << "Old" << "Controversial";
}
QStringList LemmyBackend::communitySorts() const
{
    return QStringList() << "Active" << "Hot" << "New" << "Old" << "TopAll"
                         << "TopMonth" << "TopWeek" << "MostComments";
}
QStringList LemmyBackend::listingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed" << "ModeratorView";
}
QStringList LemmyBackend::searchTypes() const
{
    return QStringList() << "All" << "Posts" << "Comments" << "Communities" << "Users" << "Url";
}

ApiCall LemmyBackend::login(const QString &user, const QString &password, const QString &totp) const
{
    QJsonObject b = J({{"username_or_email", user}, {"password", password}});
    if (!totp.isEmpty())
        b.insert(QStringLiteral("totp_2fa_token"), totp);
    return post(QStringLiteral("/user/login"), b);
}

ApiCall LemmyBackend::listPosts(const QVariantMap &opts) const
{
    return postList(this, opts);
}

ApiCall LemmyBackend::createPost(const QVariantMap &p) const
{
    QJsonObject b = J({{postTitleKey(), p.value(QStringLiteral("title")).toString()},
                       {"community_id", p.value(QStringLiteral("communityId")).toInt()},
                       {"nsfw", p.value(QStringLiteral("nsfw")).toBool()}});
    const QString body = p.value(QStringLiteral("body")).toString();
    const QString url = p.value(QStringLiteral("url")).toString();
    const QString alt = p.value(QStringLiteral("altText")).toString();
    if (!body.isEmpty()) b.insert(QStringLiteral("body"), body);
    if (!url.isEmpty()) b.insert(QStringLiteral("url"), url);
    if (!alt.isEmpty()) b.insert(QStringLiteral("alt_text"), alt);
    return post(QStringLiteral("/post"), b);
}

// Edit sends every field: Lemmy treats an absent url as "unchanged", so a
// cleared link is sent as "" (removes it).
ApiCall LemmyBackend::editPost(int postId, const QVariantMap &p) const
{
    QJsonObject b = J({{"post_id", postId},
                       {postTitleKey(), p.value(QStringLiteral("title")).toString()},
                       {"body", p.value(QStringLiteral("body")).toString()},
                       {"url", p.value(QStringLiteral("url")).toString()},
                       {"nsfw", p.value(QStringLiteral("nsfw")).toBool()}});
    const QString alt = p.value(QStringLiteral("altText")).toString();
    if (!alt.isEmpty()) b.insert(QStringLiteral("alt_text"), alt);
    return put(QStringLiteral("/post"), b);
}

ApiCall LemmyBackend::hidePost(int postId, bool hide) const
{
    return post(QStringLiteral("/post/hide"), J({{"post_ids", QJsonArray() << postId}, {"hide", hide}}));
}

// 0.19.0-0.19.3 used post_id, 0.19.4+ post_ids; sending both works on all.
ApiCall LemmyBackend::markPostRead(int postId, bool read) const
{
    return post(QStringLiteral("/post/mark_as_read"),
                J({{"post_id", postId}, {"post_ids", QJsonArray() << postId}, {"read", read}}));
}

QString LemmyBackend::inboxListKey(const QString &kind) const
{
    if (kind == QLatin1String("mention")) return QStringLiteral("mentions");
    if (kind == QLatin1String("message")) return QStringLiteral("private_messages");
    return QStringLiteral("replies");
}

QString LemmyBackend::inboxRefKey(const QString &kind) const
{
    return kind == QLatin1String("mention") ? QStringLiteral("person_mention") : QStringLiteral("comment_reply");
}

ApiCall LemmyBackend::listInbox(const QString &kind, const QString &page, bool unreadOnly) const
{
    ApiCall c;
    if (kind == QLatin1String("message"))
        c = get(QStringLiteral("/private_message/list"));
    else {
        c = get(kind == QLatin1String("mention") ? QStringLiteral("/user/mention") : QStringLiteral("/user/replies"));
        c.query.addQueryItem(QStringLiteral("sort"), QStringLiteral("New"));
    }
    addPage(c, page, 20);
    c.query.addQueryItem(QStringLiteral("unread_only"), unreadOnly ? QStringLiteral("true") : QStringLiteral("false"));
    return c;
}

ApiCall LemmyBackend::markInboxRead(const QString &kind, int id, bool read) const
{
    if (kind == QLatin1String("message"))
        return post(QStringLiteral("/private_message/mark_as_read"), J({{"private_message_id", id}, {"read", read}}));
    if (kind == QLatin1String("mention"))
        return post(QStringLiteral("/user/mention/mark_as_read"), J({{"person_mention_id", id}, {"read", read}}));
    return post(QStringLiteral("/comment/mark_as_read"), J({{"comment_reply_id", id}, {"read", read}}));
}

ApiCall LemmyBackend::search(const QString &q, const QString &type, const QString &page, int communityId) const
{
    ApiCall c = get(QStringLiteral("/search"));
    c.query.addQueryItem(QStringLiteral("q"), q);
    c.query.addQueryItem(QStringLiteral("type_"), searchTypes().contains(type) ? type : searchTypes().first());
    c.query.addQueryItem(QStringLiteral("listing_type"), QStringLiteral("All"));
    addPage(c, page, 20);
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

UploadSpec LemmyBackend::uploadSpec() const
{
    UploadSpec s;
    s.path = QStringLiteral("/pictrs/image");
    s.field = QStringLiteral("images[]");
    s.cookieAuth = true;
    return s;
}

// ---- normalisation --------------------------------------------------------
QVariantMap LemmyBackend::postFields(const QJsonObject &pv) const
{
    const QJsonObject p = obj(pv, "post");
    const QJsonObject counts = obj(pv, "counts");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(p, "id"));
    m.insert(QStringLiteral("title"), p.value(postTitleKey()).toString());
    m.insert(QStringLiteral("body"), str(p, "body"));
    m.insert(QStringLiteral("url"), str(p, "url"));
    m.insert(QStringLiteral("thumbnail"), str(p, "thumbnail_url"));
    m.insert(QStringLiteral("imageRatio"), imageRatio(pv));
    m.insert(QStringLiteral("altText"), str(p, "alt_text"));
    m.insert(QStringLiteral("nsfw"), flag(p, "nsfw"));
    m.insert(QStringLiteral("locked"), flag(p, "locked"));
    m.insert(QStringLiteral("deleted"), flag(p, "deleted"));
    m.insert(QStringLiteral("removed"), flag(p, "removed"));
    m.insert(QStringLiteral("published"), str(p, "published"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(p, "published")));
    m.insert(QStringLiteral("updatedMs"), parseTimestamp(str(p, "updated")));
    m.insert(QStringLiteral("apId"), str(p, "ap_id"));
    m.insert(QStringLiteral("creatorId"), num(p, qPrintable(creatorIdKey())));
    m.insert(QStringLiteral("communityId"), num(p, "community_id"));
    m.insert(QStringLiteral("score"), num(counts, "score"));
    m.insert(QStringLiteral("upvotes"), num(counts, "upvotes"));
    m.insert(QStringLiteral("downvotes"), num(counts, "downvotes"));
    m.insert(QStringLiteral("comments"), num(counts, "comments"));
    m.insert(QStringLiteral("unreadComments"), num(pv, "unread_comments"));
    // Last reply, or posting time for threads without replies.
    {
        const qint64 newest = num(counts, "comments") > 0 ? parseTimestamp(str(counts, "newest_comment_time")) : 0;
        m.insert(QStringLiteral("lastActivityMs"), newest > 0 ? newest : parseTimestamp(str(p, "published")));
    }
    m.insert(QStringLiteral("myVote"), num(pv, "my_vote"));
    m.insert(QStringLiteral("saved"), flag(pv, "saved"));
    m.insert(QStringLiteral("read"), flag(pv, "read"));
    m.insert(QStringLiteral("hidden"), flag(pv, "hidden"));
    m.insert(QStringLiteral("creatorBlocked"), flag(pv, "creator_blocked"));
    m.insert(QStringLiteral("creatorIsMod"), flag(pv, "creator_is_moderator"));
    m.insert(QStringLiteral("creatorIsAdmin"), flag(pv, "creator_is_admin"));
    m.insert(QStringLiteral("creatorBannedFromCommunity"), flag(pv, "creator_banned_from_community"));
    const QVariantMap creator = normPerson(obj(pv, "creator"));
    m.insert(QStringLiteral("creator"), creator);
    if (m.value(QStringLiteral("creatorId")).toInt() == 0)
        m.insert(QStringLiteral("creatorId"), creator.value(QStringLiteral("id")));
    QJsonObject wrapped;
    wrapped.insert(QStringLiteral("community"), obj(pv, "community"));
    wrapped.insert(QStringLiteral("subscribed"), pv.value(QLatin1String("subscribed")));
    m.insert(QStringLiteral("community"), normCommunity(wrapped));
    return m;
}

QVariantMap LemmyBackend::normPost(const QJsonObject &pv) const
{
    QVariantMap m = postFields(pv);
    const QJsonObject p = obj(pv, "post");
    m.insert(QStringLiteral("featured"), flag(p, "featured_community") || flag(p, "featured_local"));
    m.insert(QStringLiteral("featuredCommunity"), flag(p, "featured_community"));
    m.insert(QStringLiteral("featuredLocal"), flag(p, "featured_local"));
    m.insert(QStringLiteral("kind"), postKind(str(p, "url"), str(p, "url_content_type"), QString()));
    m.insert(QStringLiteral("videoUrl"), videoUrl(str(p, "url"), str(p, "url_content_type"), str(p, "embed_video_url")));
    return m;
}

QVariantMap LemmyBackend::commentFields(const QJsonObject &cv) const
{
    const QJsonObject c = obj(cv, "comment");
    const QJsonObject counts = obj(cv, "counts");
    QVariantMap m = pathFields(str(c, "path"));
    m.insert(QStringLiteral("id"), num(c, "id"));
    m.insert(QStringLiteral("postId"), num(c, "post_id"));
    m.insert(QStringLiteral("body"), c.value(commentBodyKey()).toString());
    m.insert(QStringLiteral("published"), str(c, "published"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(c, "published")));
    m.insert(QStringLiteral("updatedMs"), parseTimestamp(str(c, "updated")));
    m.insert(QStringLiteral("deleted"), flag(c, "deleted"));
    m.insert(QStringLiteral("removed"), flag(c, "removed"));
    m.insert(QStringLiteral("locked"), flag(c, "locked"));
    m.insert(QStringLiteral("distinguished"), flag(c, "distinguished"));
    m.insert(QStringLiteral("apId"), str(c, "ap_id"));
    m.insert(QStringLiteral("score"), num(counts, "score"));
    m.insert(QStringLiteral("upvotes"), num(counts, "upvotes"));
    m.insert(QStringLiteral("downvotes"), num(counts, "downvotes"));
    m.insert(QStringLiteral("childCount"), num(counts, "child_count"));
    m.insert(QStringLiteral("myVote"), num(cv, "my_vote"));
    m.insert(QStringLiteral("saved"), flag(cv, "saved"));
    m.insert(QStringLiteral("creatorIsMod"), flag(cv, "creator_is_moderator"));
    m.insert(QStringLiteral("creatorIsAdmin"), flag(cv, "creator_is_admin"));
    m.insert(QStringLiteral("creatorBannedFromCommunity"), flag(cv, "creator_banned_from_community"));
    const QVariantMap creator = normPerson(obj(cv, "creator"));
    m.insert(QStringLiteral("creator"), creator);
    int creatorId = num(c, qPrintable(creatorIdKey()));
    m.insert(QStringLiteral("creatorId"), creatorId ? creatorId : creator.value(QStringLiteral("id")).toInt());
    const QJsonObject p = obj(cv, "post");
    QVariantMap postMini;
    postMini.insert(QStringLiteral("id"), num(p, "id"));
    postMini.insert(QStringLiteral("title"), p.value(postTitleKey()).toString());
    postMini.insert(QStringLiteral("creatorId"), num(p, qPrintable(creatorIdKey())));
    m.insert(QStringLiteral("post"), postMini);
    QJsonObject wrapped;
    wrapped.insert(QStringLiteral("community"), obj(cv, "community"));
    m.insert(QStringLiteral("community"), normCommunity(wrapped));
    return m;
}

QVariantMap LemmyBackend::normComment(const QJsonObject &cv) const
{
    return commentFields(cv);
}

QVariantMap LemmyBackend::normCommunity(const QJsonObject &cv) const
{
    const QJsonObject c = obj(cv, "community");
    const QJsonObject counts = obj(cv, "counts");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(c, "id"));
    m.insert(QStringLiteral("name"), str(c, "name"));
    m.insert(QStringLiteral("title"), nonEmpty(str(c, "title"), str(c, "name")));
    m.insert(QStringLiteral("actorId"), str(c, "actor_id"));
    m.insert(QStringLiteral("qualifiedName"), str(c, "name") + QLatin1Char('@') + hostOf(str(c, "actor_id")));
    m.insert(QStringLiteral("icon"), str(c, "icon"));
    m.insert(QStringLiteral("banner"), str(c, "banner"));
    m.insert(QStringLiteral("description"), str(c, "description"));
    m.insert(QStringLiteral("nsfw"), flag(c, "nsfw"));
    m.insert(QStringLiteral("local"), flag(c, "local"));
    m.insert(QStringLiteral("instanceId"), num(c, "instance_id"));
    m.insert(QStringLiteral("postingRestricted"), flag(c, "posting_restricted_to_mods"));
    m.insert(QStringLiteral("removed"), flag(c, "removed"));
    m.insert(QStringLiteral("hidden"), flag(c, "hidden"));
    m.insert(QStringLiteral("subscribed"), nonEmpty(str(cv, "subscribed"), QStringLiteral("NotSubscribed")));
    m.insert(QStringLiteral("blocked"), flag(cv, "blocked"));
    m.insert(QStringLiteral("subscribers"), num(counts, "subscribers"));
    m.insert(QStringLiteral("posts"), num(counts, "posts"));
    m.insert(QStringLiteral("comments"), num(counts, "comments"));
    m.insert(QStringLiteral("activeMonthly"), num(counts, "users_active_month"));
    return m;
}

QVariantMap LemmyBackend::normPerson(const QJsonObject &p) const
{
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(p, "id"));
    m.insert(QStringLiteral("name"), str(p, "name"));
    m.insert(QStringLiteral("displayName"), nonEmpty(str(p, "display_name"), str(p, "name")));
    m.insert(QStringLiteral("actorId"), str(p, "actor_id"));
    m.insert(QStringLiteral("local"), flag(p, "local"));
    m.insert(QStringLiteral("qualifiedName"), str(p, "name") + QLatin1Char('@') + hostOf(str(p, "actor_id")));
    m.insert(QStringLiteral("avatar"), str(p, "avatar"));
    m.insert(QStringLiteral("banner"), str(p, "banner"));
    m.insert(QStringLiteral("bio"), str(p, "bio"));
    m.insert(QStringLiteral("bot"), flag(p, "bot_account"));
    m.insert(QStringLiteral("banned"), flag(p, "banned"));
    m.insert(QStringLiteral("instanceId"), num(p, "instance_id"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(p, "published")));
    return m;
}

QVariantMap LemmyBackend::normPersonView(const QJsonObject &pv) const
{
    QVariantMap m = normPerson(obj(pv, "person"));
    const QJsonObject counts = obj(pv, "counts");
    m.insert(QStringLiteral("postCount"), num(counts, "post_count"));
    m.insert(QStringLiteral("commentCount"), num(counts, "comment_count"));
    m.insert(QStringLiteral("isAdmin"), flag(pv, "is_admin"));
    return m;
}

QVariantMap LemmyBackend::normMessage(const QJsonObject &mv) const
{
    const QJsonObject pm = obj(mv, "private_message");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(pm, "id"));
    m.insert(QStringLiteral("body"), str(pm, "content"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(pm, "published")));
    m.insert(QStringLiteral("deleted"), flag(pm, "deleted"));
    m.insert(QStringLiteral("read"), flag(pm, "read"));
    m.insert(QStringLiteral("creator"), normPerson(obj(mv, "creator")));
    m.insert(QStringLiteral("recipient"), normPerson(obj(mv, "recipient")));
    return m;
}

// Replies/mentions are CommentView + a ref object carrying the id used for
// marking read; private messages carry their own read flag.
QVariantList LemmyBackend::normInbox(const QJsonObject &resp, const QString &kind) const
{
    QVariantList out;
    for (const QJsonValue &v : resp.value(inboxListKey(kind)).toArray()) {
        const QJsonObject o = v.toObject();
        QVariantMap n;
        n.insert(QStringLiteral("kind"), kind);
        if (kind == QLatin1String("message")) {
            const QVariantMap msg = normMessage(o);
            n.insert(QStringLiteral("id"), msg.value(QStringLiteral("id")));
            n.insert(QStringLiteral("read"), msg.value(QStringLiteral("read")));
            n.insert(QStringLiteral("publishedMs"), msg.value(QStringLiteral("publishedMs")));
            n.insert(QStringLiteral("message"), msg);
        } else {
            const QJsonObject ref = o.value(inboxRefKey(kind)).toObject();
            const QVariantMap c = normComment(o);
            n.insert(QStringLiteral("id"), num(ref, "id"));
            n.insert(QStringLiteral("read"), flag(ref, "read"));
            const qint64 ts = parseTimestamp(str(ref, "published"));
            n.insert(QStringLiteral("publishedMs"), ts ? ts : c.value(QStringLiteral("publishedMs")).toLongLong());
            n.insert(QStringLiteral("comment"), c);
        }
        out.append(n);
    }
    return out;
}

// ===========================================================================
// PieFed
// ===========================================================================
QStringList PiefedBackend::postSorts() const
{
    // schema.py post_sort_list
    return QStringList() << "Hot" << "Active" << "Scaled" << "New" << "Old" << "Top"
                         << "TopHour" << "TopSixHour" << "TopTwelveHour" << "TopDay"
                         << "TopWeek" << "TopMonth" << "TopThreeMonths" << "TopSixMonths"
                         << "TopNineMonths" << "TopYear" << "TopAll";
}
QStringList PiefedBackend::commentSorts() const
{
    // schema.py comment_sort_list
    return QStringList() << "Hot" << "Top" << "TopAll" << "New" << "Old" << "Controversial";
}
QStringList PiefedBackend::communitySorts() const
{
    return QStringList() << "Active" << "Hot" << "Top" << "New" << "Old" << "TopAll"
                         << "TopPosts" << "TopSubscribers" << "NewFederated" << "OldFederated";
}
QStringList PiefedBackend::listingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed" << "Popular" << "Moderating" << "ModeratorView";
}
QStringList PiefedBackend::communityListingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed" << "Moderating";
}
// type_ is required and has no "All".
QStringList PiefedBackend::searchTypes() const
{
    return QStringList() << "Posts" << "Comments" << "Communities" << "Users" << "Url";
}

ApiCall PiefedBackend::login(const QString &user, const QString &password, const QString &totp) const
{
    Q_UNUSED(totp)
    return post(QStringLiteral("/user/login"), J({{"username", user}, {"password", password}}));
}

ApiCall PiefedBackend::listPosts(const QVariantMap &opts) const
{
    return postList(this, opts);
}

ApiCall PiefedBackend::createPost(const QVariantMap &p) const
{
    return LemmyBackend::createPost(p);   // title key via hook
}

ApiCall PiefedBackend::editPost(int postId, const QVariantMap &p) const
{
    return LemmyBackend::editPost(postId, p);
}

ApiCall PiefedBackend::hidePost(int postId, bool hide) const
{
    return post(QStringLiteral("/post/hide"), J({{"post_id", postId}, {"hidden", hide}}));
}

ApiCall PiefedBackend::markPostRead(int postId, bool read) const
{
    return post(QStringLiteral("/post/mark_as_read"), J({{"post_id", postId}, {"read", read}}));
}

ApiCall PiefedBackend::createComment(int postId, int parentId, const QString &text) const
{
    QJsonObject b = J({{"body", text}, {"post_id", postId}});
    if (parentId > 0)
        b.insert(QStringLiteral("parent_id"), parentId);
    return post(QStringLiteral("/comment"), b);
}

ApiCall PiefedBackend::editComment(int commentId, const QString &text) const
{
    return put(QStringLiteral("/comment"), J({{"comment_id", commentId}, {"body", text}}));
}

// depth_first keeps every page self-contained (parents before children),
// which PieFed recommends for clients that render page by page.
ApiCall PiefedBackend::listComments(int postId, const QString &sort, const QString &page, int parentId) const
{
    // "TopAll" is the same as "Top", but picks the first page by date on the server
    ApiCall c = Backend::listComments(postId, sort == QLatin1String("TopAll") ? QStringLiteral("Top") : sort, page, parentId);
    // depth_first keeps reply chains together across pages. PieFed 1.8.11
    // fails with an SQL error when max_depth comes with it ("depth <=
    // {max_depth}" left unformatted), and without it the whole tree comes back.
    c.query.removeAllQueryItems(QStringLiteral("max_depth"));
    c.query.addQueryItem(QStringLiteral("depth_first"), QStringLiteral("true"));
    return c;
}

QString PiefedBackend::inboxListKey(const QString &kind) const
{
    // mentions also come back under "replies"
    return kind == QLatin1String("message") ? QStringLiteral("private_messages") : QStringLiteral("replies");
}

QString PiefedBackend::inboxRefKey(const QString &kind) const
{
    Q_UNUSED(kind)
    return QStringLiteral("comment_reply");
}

ApiCall PiefedBackend::listInbox(const QString &kind, const QString &page, bool unreadOnly) const
{
    ApiCall c;
    if (kind == QLatin1String("activity")) {        // every kind of notification in one list
        c = get(QStringLiteral("/user/notifications"));
        c.query.addQueryItem(QStringLiteral("status"), unreadOnly ? QStringLiteral("Unread") : QStringLiteral("All"));
        addPage(c, page, 20);
        return c;
    }
    if (kind == QLatin1String("message"))
        c = get(QStringLiteral("/private_message/list"));
    else {
        c = get(kind == QLatin1String("mention") ? QStringLiteral("/user/mentions") : QStringLiteral("/user/replies"));
        c.query.addQueryItem(QStringLiteral("sort"), QStringLiteral("New"));
    }
    addPage(c, page, 20);
    c.query.addQueryItem(QStringLiteral("unread_only"), unreadOnly ? QStringLiteral("true") : QStringLiteral("false"));
    return c;
}

// Replies and mentions share comment_reply ids on PieFed.
ApiCall PiefedBackend::markInboxRead(const QString &kind, int id, bool read) const
{
    if (kind == QLatin1String("activity"))
        return put(QStringLiteral("/user/notification_state"), J({{"notif_id", id}, {"read_state", read}}));
    if (kind == QLatin1String("message"))
        return post(QStringLiteral("/private_message/mark_as_read"), J({{"private_message_id", id}, {"read", read}}));
    return post(QStringLiteral("/comment/mark_as_read"), J({{"comment_reply_id", id}, {"read", read}}));
}

ApiCall PiefedBackend::search(const QString &q, const QString &type, const QString &page, int communityId) const
{
    ApiCall c = get(QStringLiteral("/search"));
    c.query.addQueryItem(QStringLiteral("q"), q);
    c.query.addQueryItem(QStringLiteral("type_"), searchTypes().contains(type) ? type : QStringLiteral("Posts"));
    c.query.addQueryItem(QStringLiteral("listing_type"), QStringLiteral("All"));
    addPage(c, page, 20);
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

// Newer PieFed (1.9.x) only returns the posts and comments with include_content;
// older versions ignore the unknown field (the API excludes unknown fields).
ApiCall PiefedBackend::getPerson(const QString &nameOrId, const QString &page) const
{
    ApiCall c = LemmyBackend::getPerson(nameOrId, page);
    c.query.addQueryItem(QStringLiteral("include_content"), QStringLiteral("true"));
    return c;
}

UploadSpec PiefedBackend::uploadSpec() const
{
    UploadSpec s;
    s.path = QStringLiteral("/api/alpha/upload/image");
    s.field = QStringLiteral("file");
    s.cookieAuth = false;
    return s;
}

QVariantMap PiefedBackend::normPost(const QJsonObject &pv) const
{
    QVariantMap m = postFields(pv);
    const QJsonObject p = obj(pv, "post");
    m.insert(QStringLiteral("featured"), flag(p, "sticky") || flag(p, "instance_sticky"));
    m.insert(QStringLiteral("featuredCommunity"), flag(p, "sticky"));
    m.insert(QStringLiteral("featuredLocal"), flag(p, "instance_sticky"));
    // PieFed provides a smaller thumbnail; prefer it in lists.
    if (!str(p, "small_thumbnail_url").isEmpty())
        m.insert(QStringLiteral("thumbnail"), str(p, "small_thumbnail_url"));
    m.insert(QStringLiteral("postType"), str(p, "post_type"));
    m.insert(QStringLiteral("kind"), postKind(str(p, "url"), QString(), str(p, "post_type")));
    m.insert(QStringLiteral("videoUrl"), videoUrl(str(p, "url"), QString(), QString()));

    // ---- PieFed extras; each only when the server sends it (older ones don't)
    const QJsonObject poll = obj(p, "poll");
    if (!poll.isEmpty()) {
        QVariantList choices;
        int total = 0;
        QList<QJsonObject> cl;
        for (const QJsonValue &v : poll.value(QLatin1String("choices")).toArray())
            cl.append(v.toObject());
        std::sort(cl.begin(), cl.end(), [](const QJsonObject &a, const QJsonObject &b) {
            return a.value(QLatin1String("sort_order")).toInt() < b.value(QLatin1String("sort_order")).toInt();
        });
        for (const QJsonObject &c : cl) {
            QVariantMap ch;
            ch.insert(QStringLiteral("id"), num(c, "id"));
            ch.insert(QStringLiteral("text"), str(c, "choice_text"));
            ch.insert(QStringLiteral("votes"), num(c, "num_votes"));
            total += num(c, "num_votes");
            choices.append(ch);
        }
        QVariantList mine;
        for (const QJsonValue &v : poll.value(QLatin1String("my_votes")).toArray())
            mine.append(v.toInt());
        QVariantMap pm;
        pm.insert(QStringLiteral("multiple"), str(poll, "mode") == QLatin1String("multiple"));
        pm.insert(QStringLiteral("endMs"), parseTimestamp(str(poll, "end_poll")));
        pm.insert(QStringLiteral("localOnly"), flag(poll, "local_only"));
        pm.insert(QStringLiteral("choices"), choices);
        pm.insert(QStringLiteral("myVotes"), mine);
        pm.insert(QStringLiteral("total"), total);
        m.insert(QStringLiteral("poll"), pm);
    }
    const QJsonObject ev = obj(p, "event");
    if (!ev.isEmpty()) {
        QVariantMap em;
        em.insert(QStringLiteral("startMs"), parseTimestamp(str(ev, "start")));
        em.insert(QStringLiteral("endMs"), parseTimestamp(str(ev, "end")));
        em.insert(QStringLiteral("timezone"), str(ev, "timezone"));
        em.insert(QStringLiteral("online"), flag(ev, "online"));
        em.insert(QStringLiteral("onlineLink"), str(ev, "online_link"));
        em.insert(QStringLiteral("maxAttendees"), num(ev, "max_attendees"));
        em.insert(QStringLiteral("participants"), num(ev, "participant_count"));
        em.insert(QStringLiteral("full"), flag(ev, "full"));
        em.insert(QStringLiteral("joinMode"), str(ev, "join_mode"));
        em.insert(QStringLiteral("joinUrl"), str(ev, "external_participation_url"));
        em.insert(QStringLiteral("ticketsUrl"), str(ev, "buy_tickets_link"));
        const double fee = ev.value(QLatin1String("event_fee_amount")).toDouble();
        em.insert(QStringLiteral("fee"), fee > 0 ? QString::number(fee) + QLatin1Char(' ') + str(ev, "event_fee_currency") : QString());
        // location is free-form JSON: join its text parts
        QStringList where;
        const QJsonObject loc = obj(ev, "location");
        for (auto it = loc.constBegin(); it != loc.constEnd(); ++it)
            if (it.value().isString() && !it.value().toString().trimmed().isEmpty())
                where << it.value().toString().trimmed();
        em.insert(QStringLiteral("location"), where.join(QStringLiteral(", ")));
        m.insert(QStringLiteral("event"), em);
    }
    QVariantList gallery;
    for (const QJsonValue &v : p.value(QLatin1String("gallery")).toArray())
        if (v.isString() && !v.toString().isEmpty())
            gallery.append(v.toString());
    if (gallery.size() > 1) {
        m.insert(QStringLiteral("gallery"), gallery);
        m.insert(QStringLiteral("kind"), QStringLiteral("gallery"));    // "url" is only the post's own page
    } else if (gallery.size() == 1) {                                   // one picture: an ordinary image post
        m.insert(QStringLiteral("url"), gallery.first());
        m.insert(QStringLiteral("kind"), QStringLiteral("image"));
    }
    QVariantList flair;
    for (const QJsonValue &v : pv.value(QLatin1String("flair_list")).toArray()) {
        const QJsonObject f = v.toObject();
        if (str(f, "flair_title").isEmpty())
            continue;
        QVariantMap fm;
        fm.insert(QStringLiteral("id"), num(f, "id"));
        fm.insert(QStringLiteral("title"), str(f, "flair_title"));
        fm.insert(QStringLiteral("textColor"), str(f, "text_color"));
        fm.insert(QStringLiteral("backgroundColor"), str(f, "background_color"));
        flair.append(fm);
    }
    if (flair.isEmpty())                 // older servers: a plain comma-separated text
        for (const QString &t : str(p, "flair").split(QLatin1Char(','), QString::SkipEmptyParts)) {
            QVariantMap fm;
            fm.insert(QStringLiteral("title"), t.trimmed());
            flair.append(fm);
        }
    if (!flair.isEmpty())
        m.insert(QStringLiteral("flair"), flair);
    QVariantList reactions;
    for (const QJsonValue &v : p.value(QLatin1String("emoji_reactions")).toArray()) {
        const QJsonObject r = v.toObject();
        if (num(r, "count") <= 0)
            continue;
        QVariantMap rm;
        rm.insert(QStringLiteral("token"), str(r, "token"));
        rm.insert(QStringLiteral("url"), str(r, "url"));
        rm.insert(QStringLiteral("count"), num(r, "count"));
        reactions.append(rm);
    }
    if (!reactions.isEmpty())
        m.insert(QStringLiteral("reactions"), reactions);
    m.insert(QStringLiteral("subscribedActivity"), flag(pv, "activity_alert"));
    m.insert(QStringLiteral("canModerate"), flag(pv, "can_auth_user_moderate"));
    m.insert(QStringLiteral("question"), flag(p, "question_answer"));
    return m;
}

QVariantMap PiefedBackend::normCommunity(const QJsonObject &cv) const
{
    const QJsonObject c = obj(cv, "community");
    const QJsonObject counts = obj(cv, "counts");
    QVariantMap m = LemmyBackend::normCommunity(cv);
    const QString domain = nonEmpty(str(c, "ap_domain"), hostOf(str(c, "actor_id")));
    m.insert(QStringLiteral("qualifiedName"), str(c, "name") + QLatin1Char('@') + domain);
    m.insert(QStringLiteral("postingRestricted"), flag(c, "restricted_to_mods"));
    // subscriptions_count is local-only; total_subscriptions_count is the
    // federated figure (seen on retrofed.com: 4 vs 5565).
    m.insert(QStringLiteral("subscribers"), counts.contains(QLatin1String("total_subscriptions_count"))
             ? num(counts, "total_subscriptions_count") : num(counts, "subscriptions_count"));
    m.insert(QStringLiteral("posts"), num(counts, "post_count"));
    m.insert(QStringLiteral("comments"), num(counts, "post_reply_count"));
    m.insert(QStringLiteral("activeMonthly"), num(counts, "active_monthly"));
    m.insert(QStringLiteral("subscribedActivity"), flag(cv, "activity_alert"));
    return m;
}

QVariantMap PiefedBackend::normPersonView(const QJsonObject &pv) const
{
    QVariantMap m = LemmyBackend::normPersonView(pv);
    m.insert(QStringLiteral("subscribedActivity"), flag(pv, "activity_alert"));
    return m;
}

QVariantMap PiefedBackend::normComment(const QJsonObject &cv) const
{
    QVariantMap m = LemmyBackend::normComment(cv);
    m.insert(QStringLiteral("subscribedActivity"), flag(cv, "activity_alert"));
    return m;
}

// "activity": {id, read, publishedMs, type (NOTIF_* number), creator, body, community,
// post and/or comment}. Which of the two is there depends on the type.
QVariantList PiefedBackend::normInbox(const QJsonObject &resp, const QString &kind) const
{
    if (kind != QLatin1String("activity"))
        return LemmyBackend::normInbox(resp, kind);
    QVariantList out;
    for (const QJsonValue &v : resp.value(QLatin1String("items")).toArray()) {
        const QJsonObject o = v.toObject();
        if (!num(o, "notif_id"))
            continue;
        QVariantMap n;
        n.insert(QStringLiteral("kind"), kind);
        n.insert(QStringLiteral("id"), num(o, "notif_id"));
        n.insert(QStringLiteral("type"), num(o, "notif_type"));
        n.insert(QStringLiteral("read"), str(o, "status") == QLatin1String("Read"));
        n.insert(QStringLiteral("publishedMs"), parseTimestamp(str(o, "published")));
        n.insert(QStringLiteral("creator"), normPerson(obj(o, "author")));
        n.insert(QStringLiteral("body"), str(o, "notif_body"));
        const QJsonObject pv = obj(o, "post");
        if (!pv.isEmpty())
            n.insert(QStringLiteral("post"), normPost(pv));
        QJsonObject cv = obj(o, "comment_view");
        const QJsonObject bare = obj(o, "comment");
        if (cv.isEmpty() && !bare.isEmpty()) {          // only the comment itself: add what is around it
            cv.insert(QStringLiteral("comment"), bare);
            cv.insert(QStringLiteral("creator"), obj(o, "author"));
            cv.insert(QStringLiteral("post"), obj(pv, "post"));
            cv.insert(QStringLiteral("community"), obj(pv, "community"));
        }
        if (!cv.isEmpty())
            n.insert(QStringLiteral("comment"), normComment(cv));
        QJsonObject com;
        com.insert(QStringLiteral("community"), !obj(o, "community").isEmpty() ? obj(o, "community")
                                              : !obj(pv, "community").isEmpty() ? obj(pv, "community") : obj(cv, "community"));
        n.insert(QStringLiteral("community"), normCommunity(com));
        out.append(n);
    }
    return out;
}

QVariantMap PiefedBackend::normPerson(const QJsonObject &p) const
{
    QVariantMap m = LemmyBackend::normPerson(p);
    const QString name = str(p, "user_name");
    m.insert(QStringLiteral("name"), name);
    m.insert(QStringLiteral("displayName"), nonEmpty(str(p, "title"), name));
    m.insert(QStringLiteral("qualifiedName"), name + QLatin1Char('@') + hostOf(str(p, "actor_id")));
    m.insert(QStringLiteral("bio"), str(p, "about"));
    m.insert(QStringLiteral("bot"), flag(p, "bot"));
    m.insert(QStringLiteral("flair"), str(p, "flair"));       // newer servers only
    m.insert(QStringLiteral("note"), str(p, "note"));         // your private note on them
    return m;
}

// ---------------------------------------------------------------------------
// Extras by name (Backend::pfAction)
// ---------------------------------------------------------------------------
// Lemmy 0.19's share of the extras: vote lists and the moderator / admin requests,
// under the names Threadfish uses on every server.
ApiCall LemmyBackend::pfAction(const QString &action, const QVariantMap &args) const
{
    struct Route { const char *name, *method, *path; };
    static const Route routes[] = {
        {"post_votes", "GET", "/post/like/list"},
        {"comment_votes", "GET", "/comment/like/list"},
        {"post_feature_local", "POST", "/post/feature"},          // + feature_type Local
        {"comment_distinguish", "POST", "/comment/distinguish"},
        {"community_mod", "POST", "/community/mod"},
        {"community_transfer", "POST", "/community/transfer"},
        {"community_remove", "POST", "/community/remove"},
        {"community_hide", "PUT", "/community/hide"},
        {"admin_add", "POST", "/admin/add"},
        {"banned_users", "GET", "/user/banned"},
    };
    for (const Route &r : routes) {
        if (action != QLatin1String(r.name))
            continue;
        QVariantMap a = args;
        if (action == QLatin1String("post_feature_local"))
            a.insert(QStringLiteral("feature_type"), QStringLiteral("Local"));
        return routed(r.method, r.path, a);
    }
    return ApiCall();
}

// PieFed's extras (pyfedi app/api/alpha/routes.py). Args are the request fields as the
// API names them. An older server without the route answers 404/405; ApiClient::pf
// turns that into "not_supported".
ApiCall PiefedBackend::pfAction(const QString &action, const QVariantMap &args) const
{
    struct Route { const char *name, *method, *path; };
    static const Route routes[] = {
        // reading and taking part
        {"poll_vote", "POST", "/post/poll_vote"},
        {"post_subscribe", "PUT", "/post/subscribe"},
        {"comment_subscribe", "PUT", "/comment/subscribe"},
        {"community_subscribe", "PUT", "/community/subscribe"},
        {"user_subscribe", "PUT", "/user/subscribe"},
        {"notifications", "GET", "/user/notifications"},
        {"notification_state", "PUT", "/user/notification_state"},
        {"notifications_count", "GET", "/user/notifications_count"},
        {"notifications_read_all", "PUT", "/user/mark_all_notifications_read"},
        {"user_follow", "POST", "/user/follow"},
        {"user_unfollow", "POST", "/user/unfollow"},
        {"conversation", "GET", "/private_message/conversation"},
        {"conversation_leave", "POST", "/private_message/conversation/leave"},
        {"mark_answer", "POST", "/comment/mark_as_answer"},
        {"suggest", "GET", "/suggest_completion"},
        // feeds, filters, notes, flair, scheduled posts
        {"feed_get", "GET", "/feed"},
        {"person_name", "GET", "/user"},                          // person_id: just who (no posts)
        {"feed_create", "POST", "/feed"},
        {"feed_edit", "PUT", "/feed"},
        {"feed_delete", "POST", "/feed/delete"},
        {"feed_follow", "POST", "/feed/follow"},
        {"feed_subscribe", "PUT", "/feed/subscribe"},
        {"topic_subscribe", "PUT", "/topic/subscribe"},
        {"filter_list", "GET", "/user/filter/list"},
        {"filter_add", "POST", "/user/filter"},
        {"filter_edit", "PUT", "/user/filter"},
        {"filter_delete", "POST", "/user/filter/delete"},
        {"domain_block", "POST", "/domain/block"},
        {"blocklist_list", "GET", "/blocklist/list"},
        {"blocklist_get", "GET", "/blocklist"},
        {"blocklist_follow", "POST", "/blocklist/follow"},
        {"user_note", "POST", "/user/note"},
        {"user_set_flair", "POST", "/user/set_flair"},
        {"post_assign_flair", "POST", "/post/assign_flair"},
        {"scheduled_list", "GET", "/post/scheduled/list"},
        {"scheduled_create", "POST", "/post/scheduled"},
        {"scheduled_edit", "PUT", "/post/scheduled"},
        {"scheduled_delete", "POST", "/post/scheduled/delete"},
        // account
        {"register", "POST", "/user/register"},
        {"captcha", "GET", "/user/get_captcha"},
        {"password_change", "POST", "/user/password_change"},
        {"password_reset", "POST", "/user/password_reset"},
        {"logout", "POST", "/user/logout"},
        {"logins", "GET", "/user/list_logins"},
        {"export_settings", "GET", "/user/export_settings"},
        {"import_settings", "POST", "/user/import_settings"},
        {"delete_account", "POST", "/user/delete_account"},
        {"media", "GET", "/user/media"},
        {"image_delete", "POST", "/image/delete"},
        // moderation
        {"comment_lock", "POST", "/comment/lock"},
        {"comment_distinguish", "POST", "/comment/distinguish"},
        {"post_votes", "GET", "/post/like/list"},
        {"comment_votes", "GET", "/comment/like/list"},
        {"post_nsfw", "POST", "/community/moderate/post/nsfw"},
        {"community_bans", "GET", "/community/moderate/bans"},
        {"community_mod", "POST", "/community/mod"},
        {"community_delete", "POST", "/community/delete"},
        {"post_feature_local", "POST", "/post/feature"},          // + feature_type Local
        {"comment_distinguish", "POST", "/comment/distinguish"},  // comment_id -> comment_reply_id
        {"pm_report", "POST", "/private_message/report"},
        {"pm_reports", "GET", "/private_message/report/list"},
        {"pm_report_resolve", "PUT", "/private_message/report/resolve"},
        // admin. Not here: adding admins, the banned list, purge, and removing, hiding or
        // handing over a community (PieFed's app API answers "not_yet_implemented")
        {"site_version", "GET", "/site/version"},
    };
    for (const Route &r : routes) {
        if (action != QLatin1String(r.name))
            continue;
        QVariantMap a = args;
        if (action == QLatin1String("post_feature_local"))
            a.insert(QStringLiteral("feature_type"), QStringLiteral("Local"));
        if (action == QLatin1String("comment_distinguish") && a.contains(QStringLiteral("comment_id")))
            a.insert(QStringLiteral("comment_reply_id"), a.take(QStringLiteral("comment_id")));
        return routed(r.method, r.path, a);
    }
    return ApiCall();
}

// ---------------------------------------------------------------------------
// PieFed moderation / admin. Reports and the modlog use the Lemmy shapes;
// bans, registrations and purge differ (pyfedi app/api/alpha).
// ---------------------------------------------------------------------------
QVariantMap PiefedBackend::modCaps() const
{
    QVariantMap m = LemmyBackend::modCaps();
    m.insert(QStringLiteral("purge"), false);                  // routes return "not yet implemented"
    m.insert(QStringLiteral("siteBanExpiry"), true);           // newer PieFed (expires_at); older ignores it
    m.insert(QStringLiteral("localCommunityBanOnly"), true);   // the API bans only from this instance's communities
    m.insert(QStringLiteral("communityBanRemoveData"), false);
    m.insert(QStringLiteral("denyReason"), false);
    m.insert(QStringLiteral("siteBanReasonMax"), 50);
    m.insert(QStringLiteral("reasonRequired"), true);          // community ban
    return m;
}

ApiCall PiefedBackend::reportCount(int) const { return ApiCall(); }   // unimplemented upstream
ApiCall PiefedBackend::registrationCount() const { return ApiCall(); }

ApiCall PiefedBackend::listRegistrations(const QString &page, bool pendingOnly) const
{
    ApiCall c = get(QStringLiteral("/admin/registration_application/list"));
    addPaging(c, page, 20);
    c.query.addQueryItem(QStringLiteral("pending_only"), pendingOnly ? QStringLiteral("true") : QStringLiteral("false"));
    return c;
}

// Keyed by user id, no deny reason.
ApiCall PiefedBackend::approveRegistration(int appId, int personId, bool approve, const QString &) const
{
    return put(QStringLiteral("/admin/registration_application/approve"),
               J({{"user_id", personId > 0 ? personId : appId}, {"approve", approve}}));
}

// PieFed's dates: "2025-06-07T02:29:07.980084Z", the fraction is required
static QString pfTime(qint64 secs)
{
    return QDateTime::fromMSecsSinceEpoch(secs * 1000, Qt::UTC).toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzz")) + QLatin1Char('Z');
}

ApiCall PiefedBackend::banFromCommunity(int communityId, int personId, bool ban, bool,
                                        const QString &reason, qint64 expires) const
{
    if (!ban)
        return put(QStringLiteral("/community/moderate/unban"),
                   J({{"community_id", communityId}, {"user_id", personId}}));
    QJsonObject b = J({{"community_id", communityId}, {"user_id", personId},
                       {"reason", reason.isEmpty() ? QStringLiteral("-") : reason}});
    if (expires > 0)
        b.insert(QStringLiteral("expires_at"), pfTime(expires));
    else
        b.insert(QStringLiteral("permanent"), true);
    return post(QStringLiteral("/community/moderate/ban"), b);
}

ApiCall PiefedBackend::banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const
{
    if (!ban)
        return post(QStringLiteral("/user/unban"), J({{"person_id", personId}}));
    QJsonObject b = J({{"person_id", personId}, {"ban_ip_address", false}, {"purge_content", removeData},
                       {"reason", reason.left(50)}});
    b.insert(QStringLiteral("expires_at"), expires > 0 ? QJsonValue(pfTime(expires)) : QJsonValue());   // null: permanent
    return post(QStringLiteral("/user/ban"), b);
}

ApiCall PiefedBackend::purge(const QString &, int, const QString &) const { return ApiCall(); }

QVariantList PiefedBackend::normRegistrations(const QJsonObject &resp) const
{
    QVariantList out;
    for (const QJsonValue &v : resp.value(QLatin1String("registrations")).toArray()) {
        const QJsonObject r = v.toObject();
        QVariantMap person;
        person.insert(QStringLiteral("id"), num(r, "user_id"));
        person.insert(QStringLiteral("name"), str(r, "user_name"));
        person.insert(QStringLiteral("displayName"), str(r, "user_name"));
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(r, "user_id"));
        m.insert(QStringLiteral("personId"), num(r, "user_id"));
        m.insert(QStringLiteral("name"), str(r, "user_name"));
        m.insert(QStringLiteral("person"), person);
        m.insert(QStringLiteral("answer"), str(r, "answer"));
        m.insert(QStringLiteral("email"), str(r, "email"));
        m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(r, "applied_at")));
        m.insert(QStringLiteral("status"), str(r, "status") == QLatin1String("approved")
                                           ? QStringLiteral("approved") : QStringLiteral("pending"));
        m.insert(QStringLiteral("denyReason"), QString());
        const QJsonObject admin = obj(r, "approved_by");
        m.insert(QStringLiteral("admin"), admin.isEmpty() ? QVariant() : QVariant(normPerson(admin)));
        out.append(m);
    }
    return out;
}

// ---------------------------------------------------------------------------
// Account settings
// ---------------------------------------------------------------------------
static QVariantList languageList(const QJsonArray &a)
{
    QVariantList out;
    for (const QJsonValue &v : a) {
        const QJsonObject l = v.toObject();
        if (num(l, "id") == 0)          // "Undetermined" is implied
            continue;
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(l, "id"));
        m.insert(QStringLiteral("code"), str(l, "code"));
        m.insert(QStringLiteral("name"), str(l, "name"));
        out.append(m);
    }
    return out;
}

// Lemmy v3 and PieFed share the block list shapes (views with a target).
static QVariantMap blockLists(const Backend *be, const QJsonObject &my)
{
    QVariantList persons, communities, instances;
    for (const QJsonValue &v : my.value(QLatin1String("person_blocks")).toArray())
        persons.append(be->normPerson(obj(v.toObject(), "target")));
    for (const QJsonValue &v : my.value(QLatin1String("community_blocks")).toArray())
        communities.append(be->normCommunity(QJsonObject{{QStringLiteral("community"), obj(v.toObject(), "community")}}));
    for (const QJsonValue &v : my.value(QLatin1String("instance_blocks")).toArray()) {
        const QJsonObject i = obj(v.toObject(), "instance");
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(i, "id"));
        m.insert(QStringLiteral("domain"), str(i, "domain"));
        instances.append(m);
    }
    QVariantMap b;
    b.insert(QStringLiteral("persons"), persons);
    b.insert(QStringLiteral("communities"), communities);
    b.insert(QStringLiteral("instances"), instances);
    return b;
}

QStringList LemmyBackend::settingsKeys() const
{
    return QStringList() << "displayName" << "bio" << "avatar" << "banner" << "email" << "botAccount"
                         << "showNsfw" << "blurNsfw" << "showBots" << "showReadPosts"
                         << "defaultListing" << "defaultSort" << "emailNotifications" << "languages";
}

ApiCall LemmyBackend::saveSettings(const QVariantMap &c) const
{
    static const char *const map[][2] = {
        {"displayName", "display_name"}, {"bio", "bio"}, {"avatar", "avatar"}, {"banner", "banner"},
        {"email", "email"}, {"botAccount", "bot_account"}, {"showNsfw", "show_nsfw"}, {"blurNsfw", "blur_nsfw"},
        {"showBots", "show_bot_accounts"}, {"showReadPosts", "show_read_posts"},
        {"defaultListing", "default_listing_type"}, {"defaultSort", "default_sort_type"},
        {"emailNotifications", "send_notifications_to_email"},
    };
    QJsonObject b;
    for (const auto &m : map)
        if (c.contains(QLatin1String(m[0])))
            b.insert(QLatin1String(m[1]), QJsonValue::fromVariant(c.value(QLatin1String(m[0]))));
    if (c.contains(QStringLiteral("languages")))
        b.insert(QStringLiteral("discussion_languages"), QJsonArray::fromVariantList(c.value(QStringLiteral("languages")).toList()));
    return put(QStringLiteral("/user/save_user_settings"), b);
}

QVariantMap LemmyBackend::normAccount(const QJsonObject &site, const QJsonObject &my) const
{
    const QJsonObject luv = obj(my, "local_user_view");
    const QJsonObject lu = obj(luv, "local_user");
    const QJsonObject p = obj(luv, "person");
    QVariantMap s;
    s.insert(QStringLiteral("displayName"), str(p, "display_name"));
    s.insert(QStringLiteral("bio"), str(p, "bio"));
    s.insert(QStringLiteral("avatar"), str(p, "avatar"));
    s.insert(QStringLiteral("banner"), str(p, "banner"));
    s.insert(QStringLiteral("email"), str(lu, "email"));
    s.insert(QStringLiteral("botAccount"), flag(p, "bot_account"));
    s.insert(QStringLiteral("showNsfw"), flag(lu, "show_nsfw"));
    s.insert(QStringLiteral("blurNsfw"), flag(lu, "blur_nsfw"));
    s.insert(QStringLiteral("showBots"), flag(lu, "show_bot_accounts"));
    s.insert(QStringLiteral("showReadPosts"), flag(lu, "show_read_posts"));
    s.insert(QStringLiteral("defaultListing"), str(lu, "default_listing_type"));
    s.insert(QStringLiteral("defaultSort"), str(lu, "default_sort_type"));
    s.insert(QStringLiteral("emailNotifications"), flag(lu, "send_notifications_to_email"));
    s.insert(QStringLiteral("totpEnabled"), flag(lu, "totp_2fa_enabled"));
    s.insert(QStringLiteral("languages"), my.value(QLatin1String("discussion_languages")).toArray().toVariantList());
    QVariantMap m;
    m.insert(QStringLiteral("settings"), s);
    m.insert(QStringLiteral("allLanguages"), languageList(site.value(QLatin1String("all_languages")).toArray()));
    m.insert(QStringLiteral("blocks"), blockLists(this, my));
    return m;
}

// PieFed: visibility selects instead of show/blur booleans, its own key
// names (cover, email_unread, bot), no languages, no default listing.
QStringList PiefedBackend::settingsKeys() const
{
    return QStringList() << "displayName" << "bio" << "avatar" << "banner" << "botAccount"
                         << "showReadPosts" << "defaultSort" << "defaultCommentSort" << "emailNotifications"
                         << "acceptMessages" << "hideLowQuality" << "nsfwVisibility" << "nsflVisibility"
                         << "botVisibility" << "aiVisibility";
}

ApiCall PiefedBackend::saveSettings(const QVariantMap &c) const
{
    static const char *const map[][2] = {
        {"displayName", "display_name"}, {"bio", "bio"}, {"avatar", "avatar"}, {"banner", "cover"},
        {"botAccount", "bot"}, {"showReadPosts", "show_read_posts"}, {"defaultSort", "default_sort_type"},
        {"defaultCommentSort", "default_comment_sort_type"}, {"emailNotifications", "email_unread"},
        {"acceptMessages", "accept_private_messages"}, {"hideLowQuality", "hide_low_quality"},
        {"nsfwVisibility", "nsfw_visibility"}, {"nsflVisibility", "nsfl_visibility"},
        {"botVisibility", "bot_visibility"}, {"aiVisibility", "genai_visibility"},
    };
    QJsonObject b;
    for (const auto &m : map) {
        if (!c.contains(QLatin1String(m[0])))
            continue;
        const QVariant v = c.value(QLatin1String(m[0]));
        // An empty image or display name is removed by sending null.
        const bool clear = (v.type() == QVariant::String && v.toString().isEmpty())
                && (qstrcmp(m[0], "avatar") == 0 || qstrcmp(m[0], "banner") == 0 || qstrcmp(m[0], "displayName") == 0);
        b.insert(QLatin1String(m[1]), clear ? QJsonValue(QJsonValue::Null) : QJsonValue::fromVariant(v));
    }
    return put(QStringLiteral("/user/save_user_settings"), b);
}

QVariantMap PiefedBackend::normAccount(const QJsonObject &site, const QJsonObject &my) const
{
    const QJsonObject luv = obj(my, "local_user_view");
    const QJsonObject lu = obj(luv, "local_user");
    const QJsonObject p = obj(luv, "person");
    QVariantMap s;
    s.insert(QStringLiteral("displayName"), str(p, "title"));
    s.insert(QStringLiteral("bio"), str(p, "about"));
    s.insert(QStringLiteral("avatar"), str(p, "avatar"));
    s.insert(QStringLiteral("banner"), str(p, "banner"));
    s.insert(QStringLiteral("botAccount"), flag(p, "bot"));
    s.insert(QStringLiteral("showReadPosts"), flag(lu, "show_read_posts"));
    s.insert(QStringLiteral("defaultSort"), str(lu, "default_sort_type"));
    s.insert(QStringLiteral("defaultCommentSort"), str(lu, "default_comment_sort_type"));
    s.insert(QStringLiteral("emailNotifications"), flag(lu, "email_unread"));
    s.insert(QStringLiteral("acceptMessages"), str(lu, "accept_private_messages"));
    s.insert(QStringLiteral("hideLowQuality"), flag(lu, "hide_low_quality"));
    s.insert(QStringLiteral("nsfwVisibility"), str(lu, "nsfw_visibility"));
    s.insert(QStringLiteral("nsflVisibility"), str(lu, "nsfl_visibility"));
    s.insert(QStringLiteral("botVisibility"), str(lu, "bot_visibility"));
    s.insert(QStringLiteral("aiVisibility"), str(lu, "ai_visibility"));
    QVariantList langs;
    for (const QJsonValue &v : my.value(QLatin1String("discussion_languages")).toArray())
        langs.append(v.isObject() ? num(v.toObject(), "id") : v.toInt());
    s.insert(QStringLiteral("languages"), langs);
    QVariantMap m;
    m.insert(QStringLiteral("settings"), s);
    m.insert(QStringLiteral("allLanguages"), languageList(obj(site, "site").value(QLatin1String("all_languages")).toArray()));
    m.insert(QStringLiteral("blocks"), blockLists(this, my));
    return m;
}

// ---------------------------------------------------------------------------
// PieFed topics and feeds
// ---------------------------------------------------------------------------
ApiCall PiefedBackend::listTopics() const
{
    ApiCall c = get(QStringLiteral("/topic/list"));
    c.query.addQueryItem(QStringLiteral("include_communities"), QStringLiteral("true"));
    return c;
}

ApiCall PiefedBackend::listFeeds() const
{
    ApiCall c = get(QStringLiteral("/feed/list"));
    c.query.addQueryItem(QStringLiteral("include_communities"), QStringLiteral("true"));
    return c;
}
