// Lemmy 1.x — /api/v4
// Reference: LemmyNet/lemmy-js-client 1.0.0-beta.2 types, cross-checked
// with Thunder's lemmy_v4_api_client.dart.

#include "backend.h"
#include "jsonutil.h"

#include <QSet>

static QJsonObject J(std::initializer_list<QPair<QString, QJsonValue> > kv)
{
    QJsonObject o;
    for (const auto &p : kv)
        o.insert(p.first, p.second);
    return o;
}

static void addCursor(ApiCall &c, const QString &page, int limit)
{
    if (!page.isEmpty())
        c.query.addQueryItem(QStringLiteral("page_cursor"), page);
    c.query.addQueryItem(QStringLiteral("limit"), QString::number(limit));
}

QString LemmyV4Backend::snake(const QString &camel)
{
    QString out;
    for (int i = 0; i < camel.size(); ++i) {
        const QChar ch = camel.at(i);
        if (ch.isUpper() && i > 0)
            out += QLatin1Char('_');
        out += ch.toLower();
    }
    return out;
}

// v4 collapsed TopHour/TopDay/... into sort=top + time_range_seconds.
QPair<QString, int> LemmyV4Backend::wireSort(const QString &ui)
{
    static const struct { const char *token; int seconds; } ranges[] = {
        { "TopHour", 3600 }, { "TopSixHour", 21600 }, { "TopTwelveHour", 43200 },
        { "TopDay", 86400 }, { "TopWeek", 604800 }, { "TopMonth", 2592000 },
        { "TopThreeMonths", 7776000 }, { "TopSixMonths", 15552000 },
        { "TopNineMonths", 23328000 }, { "TopYear", 31536000 }, { "TopAll", 0 },
    };
    for (const auto &r : ranges)
        if (ui == QLatin1String(r.token))
            return qMakePair(QStringLiteral("top"), r.seconds);
    return qMakePair(snake(ui), 0);
}

QString LemmyV4Backend::nextPage(const QJsonObject &resp, const QString &page, int count) const
{
    Q_UNUSED(page) Q_UNUSED(count)
    return str(resp, "next_page");
}

QStringList LemmyV4Backend::postSorts() const
{
    return QStringList() << "Active" << "Hot" << "Scaled" << "New" << "Old"
                         << "MostComments" << "NewComments" << "Controversial"
                         << "TopHour" << "TopSixHour" << "TopTwelveHour" << "TopDay"
                         << "TopWeek" << "TopMonth" << "TopThreeMonths" << "TopSixMonths"
                         << "TopNineMonths" << "TopYear" << "TopAll";
}
QStringList LemmyV4Backend::commentSorts() const
{
    return QStringList() << "Hot" << "Top" << "New" << "Old" << "Controversial";
}
QStringList LemmyV4Backend::communitySorts() const
{
    return QStringList() << "ActiveMonthly" << "ActiveWeekly" << "ActiveDaily" << "ActiveSixMonths"
                         << "Hot" << "New" << "Old" << "Subscribers" << "SubscribersLocal"
                         << "Posts" << "Comments" << "NameAsc" << "NameDesc";
}
QStringList LemmyV4Backend::listingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed" << "Suggested" << "ModeratorView";
}
QStringList LemmyV4Backend::communityListingTypes() const
{
    return QStringList() << "All" << "Local" << "Subscribed" << "ModeratorView";
}
QStringList LemmyV4Backend::searchTypes() const
{
    return QStringList() << "All" << "Posts" << "Comments" << "Communities" << "Users";
}

ApiCall LemmyV4Backend::login(const QString &user, const QString &password, const QString &totp) const
{
    QJsonObject b = J({{"username_or_email", user}, {"password", password}, {"stay_logged_in", true}});
    if (!totp.isEmpty())
        b.insert(QStringLiteral("totp_2fa_token"), totp);
    return post(QStringLiteral("/account/auth/login"), b);
}

// my_user moved out of /site into GET /account (MyUserInfo).
ApiCall LemmyV4Backend::account() const { return get(QStringLiteral("/account")); }
ApiCall LemmyV4Backend::unreadCount() const { return get(QStringLiteral("/account/unread_counts")); }

ApiCall LemmyV4Backend::listPosts(const QVariantMap &opts) const
{
    ApiCall c = get(QStringLiteral("/post/list"));
    const int communityId = opts.value(QStringLiteral("communityId")).toInt();
    const QString communityName = opts.value(QStringLiteral("communityName")).toString();
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    else if (!communityName.isEmpty())
        c.query.addQueryItem(QStringLiteral("community_name"), communityName);
    else {
        QString type = opts.value(QStringLiteral("type"), QStringLiteral("All")).toString();
        if (!listingTypes().contains(type))
            type = QStringLiteral("All");
        c.query.addQueryItem(QStringLiteral("type_"), snake(type));
    }
    QString sort = opts.value(QStringLiteral("sort")).toString();
    if (!postSorts().contains(sort))
        sort = defaultPostSort();
    const QPair<QString, int> ws = wireSort(sort);
    c.query.addQueryItem(QStringLiteral("sort"), ws.first);
    if (ws.second > 0)
        c.query.addQueryItem(QStringLiteral("time_range_seconds"), QString::number(ws.second));
    addCursor(c, opts.value(QStringLiteral("page")).toString(), opts.value(QStringLiteral("limit"), 20).toInt());
    return c;
}

ApiCall LemmyV4Backend::createPost(const QVariantMap &p) const
{
    QJsonObject b = J({{"name", p.value(QStringLiteral("title")).toString()},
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

ApiCall LemmyV4Backend::editPost(int postId, const QVariantMap &p) const
{
    QJsonObject b = J({{"post_id", postId},
                       {"name", p.value(QStringLiteral("title")).toString()},
                       {"body", p.value(QStringLiteral("body")).toString()},
                       {"url", p.value(QStringLiteral("url")).toString()},
                       {"nsfw", p.value(QStringLiteral("nsfw")).toBool()}});
    const QString alt = p.value(QStringLiteral("altText")).toString();
    if (!alt.isEmpty()) b.insert(QStringLiteral("alt_text"), alt);
    return put(QStringLiteral("/post"), b);
}

// v4 moved delete to the DELETE verb with a JSON body.
ApiCall LemmyV4Backend::deletePost(int postId, bool deleted) const
{
    return del(QStringLiteral("/post"), J({{"post_id", postId}, {"deleted", deleted}}));
}

// is_upvote true/false; omitted removes the vote.
ApiCall LemmyV4Backend::votePost(int postId, int score) const
{
    QJsonObject b = J({{"post_id", postId}});
    if (score != 0)
        b.insert(QStringLiteral("is_upvote"), score > 0);
    return post(QStringLiteral("/post/like"), b);
}

ApiCall LemmyV4Backend::hidePost(int postId, bool hide) const
{
    return post(QStringLiteral("/post/hide"), J({{"post_id", postId}, {"hide", hide}}));
}

ApiCall LemmyV4Backend::markPostRead(int postId, bool read) const
{
    return post(QStringLiteral("/post/mark_as_read"), J({{"post_id", postId}, {"read", read}}));
}

ApiCall LemmyV4Backend::featurePost(int postId, bool featured) const
{
    return post(QStringLiteral("/post/feature"),
                J({{"post_id", postId}, {"featured", featured}, {"feature_type", QStringLiteral("community")}}));
}

// v4 LockPost.reason is a required string.
ApiCall LemmyV4Backend::lockPost(int postId, bool locked, const QString &reason) const
{
    return post(QStringLiteral("/post/lock"), J({{"post_id", postId}, {"locked", locked}, {"reason", reason}}));
}

ApiCall LemmyV4Backend::listComments(int postId, const QString &sort, const QString &page, int parentId) const
{
    ApiCall c = get(QStringLiteral("/comment/list"));
    c.query.addQueryItem(QStringLiteral("post_id"), QString::number(postId));
    if (parentId > 0)
        c.query.addQueryItem(QStringLiteral("parent_id"), QString::number(parentId));
    c.query.addQueryItem(QStringLiteral("sort"), snake(commentSorts().contains(sort) ? sort : defaultCommentSort()));
    c.query.addQueryItem(QStringLiteral("max_depth"), QStringLiteral("8"));
    c.query.addQueryItem(QStringLiteral("type_"), QStringLiteral("all"));
    addCursor(c, page, 50);
    return c;
}

ApiCall LemmyV4Backend::deleteComment(int commentId, bool deleted) const
{
    return del(QStringLiteral("/comment"), J({{"comment_id", commentId}, {"deleted", deleted}}));
}

ApiCall LemmyV4Backend::voteComment(int commentId, int score) const
{
    QJsonObject b = J({{"comment_id", commentId}});
    if (score != 0)
        b.insert(QStringLiteral("is_upvote"), score > 0);
    return post(QStringLiteral("/comment/like"), b);
}

ApiCall LemmyV4Backend::listCommunities(const QVariantMap &opts) const
{
    ApiCall c = get(QStringLiteral("/community/list"));
    QString sort = opts.value(QStringLiteral("sort")).toString();
    if (!communitySorts().contains(sort))
        sort = communitySorts().first();
    QString type = opts.value(QStringLiteral("type"), QStringLiteral("All")).toString();
    if (!communityListingTypes().contains(type))
        type = QStringLiteral("All");
    c.query.addQueryItem(QStringLiteral("type_"), snake(type));
    c.query.addQueryItem(QStringLiteral("sort"), snake(sort));
    if (opts.value(QStringLiteral("showNsfw")).toBool())
        c.query.addQueryItem(QStringLiteral("show_nsfw"), QStringLiteral("true"));
    addCursor(c, opts.value(QStringLiteral("page")).toString(), 50);
    return c;
}

ApiCall LemmyV4Backend::blockCommunity(int communityId, bool block) const
{
    return post(QStringLiteral("/account/block/community"), J({{"community_id", communityId}, {"block", block}}));
}

static void personKey(ApiCall &c, const QString &nameOrId)
{
    bool isId = false;
    nameOrId.toInt(&isId);
    c.query.addQueryItem(isId ? QStringLiteral("person_id") : QStringLiteral("username"), nameOrId);
}

// Details and content are separate in v4.
ApiCall LemmyV4Backend::getPerson(const QString &nameOrId, const QString &page) const
{
    Q_UNUSED(page)
    ApiCall c = get(QStringLiteral("/person"));
    personKey(c, nameOrId);
    return c;
}

ApiCall LemmyV4Backend::personContent(const QString &nameOrId, const QString &page, bool saved) const
{
    ApiCall c = get(saved ? QStringLiteral("/account/saved") : QStringLiteral("/person/content"));
    if (!saved)
        personKey(c, nameOrId);
    c.query.addQueryItem(QStringLiteral("type_"), QStringLiteral("all"));
    addCursor(c, page, 20);
    return c;
}

ApiCall LemmyV4Backend::blockPerson(int personId, bool block) const
{
    return post(QStringLiteral("/account/block/person"), J({{"person_id", personId}, {"block", block}}));
}

// One notification endpoint, filtered by type_.
ApiCall LemmyV4Backend::listInbox(const QString &kind, const QString &page, bool unreadOnly) const
{
    ApiCall c = get(QStringLiteral("/account/notification/list"));
    const QString type = kind == QLatin1String("message") ? QStringLiteral("private_message") : kind;
    c.query.addQueryItem(QStringLiteral("type_"), type);
    c.query.addQueryItem(QStringLiteral("unread_only"), unreadOnly ? QStringLiteral("true") : QStringLiteral("false"));
    addCursor(c, page, 20);
    return c;
}

ApiCall LemmyV4Backend::markInboxRead(const QString &kind, int id, bool read) const
{
    Q_UNUSED(kind)
    return post(QStringLiteral("/account/notification/mark_as_read"), J({{"notification_id", id}, {"read", read}}));
}

ApiCall LemmyV4Backend::markAllRead() const
{
    return post(QStringLiteral("/account/notification/mark_as_read/all"));
}

ApiCall LemmyV4Backend::deleteMessage(int messageId) const
{
    return del(QStringLiteral("/private_message"), J({{"private_message_id", messageId}, {"deleted", true}}));
}

ApiCall LemmyV4Backend::search(const QString &q, const QString &type, const QString &page, int communityId) const
{
    ApiCall c = get(QStringLiteral("/search"));
    c.query.addQueryItem(QStringLiteral("search_term"), q);      // was "q"
    c.query.addQueryItem(QStringLiteral("type_"), snake(searchTypes().contains(type) ? type : QStringLiteral("All")));
    c.query.addQueryItem(QStringLiteral("listing_type"), QStringLiteral("all"));
    addCursor(c, page, 20);
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

UploadSpec LemmyV4Backend::uploadSpec() const
{
    UploadSpec s;
    s.path = QStringLiteral("/api/v4/image");
    s.field = QStringLiteral("image");
    s.cookieAuth = false;
    return s;
}

// ---- normalisation --------------------------------------------------------
static int voteFromActions(const QJsonObject &actions)
{
    const QJsonValue v = actions.value(QLatin1String("vote_is_upvote"));
    if (!v.isBool())
        return 0;
    return v.toBool() ? 1 : -1;
}

static QString followState(const QJsonObject &communityActions)
{
    const QString s = str(communityActions, "follow_state");
    if (s == QLatin1String("accepted"))
        return QStringLiteral("Subscribed");
    if (s == QLatin1String("pending") || s == QLatin1String("approval_required"))
        return QStringLiteral("Pending");
    return QStringLiteral("NotSubscribed");
}

static bool has(const QJsonObject &o, const char *k)
{
    const QJsonValue v = o.value(QLatin1String(k));
    return !v.isUndefined() && !v.isNull();
}

// /site (site_view.site) + /account (MyUserInfo)
QVariantMap LemmyV4Backend::normSite(const QJsonObject &site, const QJsonObject &account) const
{
    QVariantMap m;
    const QVariantMap me = normPerson(obj(obj(account, "local_user_view"), "person"));
    m.insert(QStringLiteral("personId"), me.value(QStringLiteral("id")));
    m.insert(QStringLiteral("username"), me.value(QStringLiteral("name")));
    m.insert(QStringLiteral("displayName"), me.value(QStringLiteral("displayName")));
    m.insert(QStringLiteral("avatar"), me.value(QStringLiteral("avatar")));
    QVariantList mods;
    for (const QJsonValue &v : account.value(QLatin1String("moderates")).toArray())
        mods.append(num(obj(v.toObject(), "community"), "id"));
    m.insert(QStringLiteral("moderates"), mods);
    m.insert(QStringLiteral("follows"), normFollows(account.value(QLatin1String("follows")).toArray(),
                                                    account.value(QLatin1String("moderates")).toArray()));
    m.insert(QStringLiteral("isAdmin"), flag(obj(obj(account, "local_user_view"), "local_user"), "admin"));
    const QVariantMap acc = normAccount(site, account);
    for (auto it = acc.constBegin(); it != acc.constEnd(); ++it)
        m.insert(it.key(), it.value());
    const QJsonObject s = obj(obj(site, "site_view"), "site");
    m.insert(QStringLiteral("siteName"), str(s, "name"));
    m.insert(QStringLiteral("siteIcon"), str(s, "icon"));
    m.insert(QStringLiteral("siteDescription"), nonEmpty(str(s, "sidebar"), str(s, "summary")));
    m.insert(QStringLiteral("version"), str(site, "version"));
    return m;
}

QVariantMap LemmyV4Backend::normUnread(const QJsonObject &resp) const
{
    QVariantMap m;
    m.insert(QStringLiteral("notifications"), num(resp, "notification_count"));
    m.insert(QStringLiteral("total"), num(resp, "notification_count"));
    // Only present for moderators / admins.
    if (resp.contains(QLatin1String("report_count")))
        m.insert(QStringLiteral("reports"), num(resp, "report_count"));
    if (resp.contains(QLatin1String("registration_application_count")))
        m.insert(QStringLiteral("registrations"), num(resp, "registration_application_count"));
    return m;
}

// person/content and account/saved: items[] tagged with type_.
QVariantMap LemmyV4Backend::normPersonContent(const QJsonObject &resp) const
{
    QVariantList posts, comments;
    for (const QJsonValue &v : resp.value(QLatin1String("items")).toArray()) {
        const QJsonObject o = v.toObject();
        if (str(o, "type_") == QLatin1String("post"))
            posts.append(normPost(o));
        else if (str(o, "type_") == QLatin1String("comment"))
            comments.append(normComment(o));
    }
    QVariantMap m;
    m.insert(QStringLiteral("posts"), posts);
    m.insert(QStringLiteral("comments"), comments);
    return m;
}

QVariantMap LemmyV4Backend::normPost(const QJsonObject &pv) const
{
    const QJsonObject p = obj(pv, "post");
    const QJsonObject actions = obj(pv, "post_actions");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(p, "id"));
    m.insert(QStringLiteral("title"), str(p, "name"));
    m.insert(QStringLiteral("body"), str(p, "body"));
    m.insert(QStringLiteral("url"), str(p, "url"));
    m.insert(QStringLiteral("thumbnail"), str(p, "thumbnail_url"));
    m.insert(QStringLiteral("imageRatio"), imageRatio(pv));
    m.insert(QStringLiteral("altText"), str(p, "alt_text"));
    m.insert(QStringLiteral("nsfw"), flag(p, "nsfw"));
    m.insert(QStringLiteral("locked"), flag(p, "locked"));
    m.insert(QStringLiteral("deleted"), flag(p, "deleted"));
    m.insert(QStringLiteral("removed"), flag(p, "removed"));
    m.insert(QStringLiteral("featured"), flag(p, "featured_community") || flag(p, "featured_local"));
    m.insert(QStringLiteral("featuredCommunity"), flag(p, "featured_community"));
    m.insert(QStringLiteral("featuredLocal"), flag(p, "featured_local"));
    m.insert(QStringLiteral("kind"), postKind(str(p, "url"), str(p, "url_content_type"), QString()));
    m.insert(QStringLiteral("videoUrl"), videoUrl(str(p, "url"), str(p, "url_content_type"), str(p, "embed_video_url")));
    m.insert(QStringLiteral("published"), str(p, "published_at"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(p, "published_at")));
    m.insert(QStringLiteral("updatedMs"), parseTimestamp(str(p, "updated_at")));
    m.insert(QStringLiteral("apId"), str(p, "ap_id"));
    m.insert(QStringLiteral("creatorId"), num(p, "creator_id"));
    m.insert(QStringLiteral("communityId"), num(p, "community_id"));
    m.insert(QStringLiteral("score"), num(p, "score"));
    m.insert(QStringLiteral("upvotes"), num(p, "upvotes"));
    m.insert(QStringLiteral("downvotes"), num(p, "downvotes"));
    m.insert(QStringLiteral("comments"), num(p, "comments"));
    m.insert(QStringLiteral("unreadComments"), 0);
    {
        const qint64 newest = num(p, "comments") > 0 ? parseTimestamp(str(p, "newest_comment_time_at")) : 0;
        m.insert(QStringLiteral("lastActivityMs"), newest > 0 ? newest : parseTimestamp(str(p, "published_at")));
    }
    m.insert(QStringLiteral("myVote"), voteFromActions(actions));
    m.insert(QStringLiteral("saved"), has(actions, "saved_at"));
    m.insert(QStringLiteral("read"), has(actions, "read_at"));
    m.insert(QStringLiteral("hidden"), has(actions, "hidden_at"));
    m.insert(QStringLiteral("creatorBlocked"), has(obj(pv, "person_actions"), "blocked_at"));
    m.insert(QStringLiteral("creatorIsMod"), flag(pv, "creator_is_moderator"));
    m.insert(QStringLiteral("creatorIsAdmin"), flag(pv, "creator_is_admin"));
    m.insert(QStringLiteral("creatorBannedFromCommunity"), flag(pv, "creator_banned_from_community"));
    {   // 1.0: banned from the instance is next to the post, not in the person
        QVariantMap cr = normPerson(obj(pv, "creator"));
        if (flag(pv, "creator_banned")) cr.insert(QStringLiteral("banned"), true);
        m.insert(QStringLiteral("creator"), cr);
    }
    QJsonObject wrapped;
    wrapped.insert(QStringLiteral("community"), obj(pv, "community"));
    wrapped.insert(QStringLiteral("community_actions"), obj(pv, "community_actions"));
    m.insert(QStringLiteral("community"), normCommunity(wrapped));
    return m;
}

QVariantMap LemmyV4Backend::normComment(const QJsonObject &cv) const
{
    const QJsonObject c = obj(cv, "comment");
    const QJsonObject actions = obj(cv, "comment_actions");
    QVariantMap m = pathFields(str(c, "path"));
    m.insert(QStringLiteral("id"), num(c, "id"));
    m.insert(QStringLiteral("postId"), num(c, "post_id"));
    m.insert(QStringLiteral("body"), str(c, "content"));
    m.insert(QStringLiteral("published"), str(c, "published_at"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(c, "published_at")));
    m.insert(QStringLiteral("updatedMs"), parseTimestamp(str(c, "updated_at")));
    m.insert(QStringLiteral("deleted"), flag(c, "deleted"));
    m.insert(QStringLiteral("removed"), flag(c, "removed"));
    m.insert(QStringLiteral("locked"), flag(c, "locked"));
    m.insert(QStringLiteral("distinguished"), flag(c, "distinguished"));
    m.insert(QStringLiteral("apId"), str(c, "ap_id"));
    m.insert(QStringLiteral("creatorId"), num(c, "creator_id"));
    m.insert(QStringLiteral("score"), num(c, "score"));
    m.insert(QStringLiteral("upvotes"), num(c, "upvotes"));
    m.insert(QStringLiteral("downvotes"), num(c, "downvotes"));
    m.insert(QStringLiteral("childCount"), num(c, "child_count"));
    m.insert(QStringLiteral("myVote"), voteFromActions(actions));
    m.insert(QStringLiteral("saved"), has(actions, "saved_at"));
    m.insert(QStringLiteral("creatorIsMod"), flag(cv, "creator_is_moderator"));
    m.insert(QStringLiteral("creatorIsAdmin"), flag(cv, "creator_is_admin"));
    m.insert(QStringLiteral("creatorBannedFromCommunity"), flag(cv, "creator_banned_from_community"));
    {
        QVariantMap cr = normPerson(obj(cv, "creator"));
        if (flag(cv, "creator_banned")) cr.insert(QStringLiteral("banned"), true);
        m.insert(QStringLiteral("creator"), cr);
    }
    const QJsonObject p = obj(cv, "post");
    QVariantMap postMini;
    postMini.insert(QStringLiteral("id"), num(p, "id"));
    postMini.insert(QStringLiteral("title"), str(p, "name"));
    postMini.insert(QStringLiteral("creatorId"), num(p, "creator_id"));
    m.insert(QStringLiteral("post"), postMini);
    QJsonObject wrapped;
    wrapped.insert(QStringLiteral("community"), obj(cv, "community"));
    wrapped.insert(QStringLiteral("community_actions"), obj(cv, "community_actions"));
    m.insert(QStringLiteral("community"), normCommunity(wrapped));
    return m;
}

QVariantMap LemmyV4Backend::normCommunity(const QJsonObject &cv) const
{
    const QJsonObject c = obj(cv, "community");
    const QJsonObject actions = obj(cv, "community_actions");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(c, "id"));
    m.insert(QStringLiteral("name"), str(c, "name"));
    m.insert(QStringLiteral("title"), nonEmpty(str(c, "title"), str(c, "name")));
    m.insert(QStringLiteral("actorId"), str(c, "ap_id"));
    m.insert(QStringLiteral("instanceId"), num(c, "instance_id"));
    m.insert(QStringLiteral("qualifiedName"), str(c, "name") + QLatin1Char('@') + hostOf(str(c, "ap_id")));
    m.insert(QStringLiteral("icon"), str(c, "icon"));
    m.insert(QStringLiteral("banner"), str(c, "banner"));
    m.insert(QStringLiteral("description"), nonEmpty(str(c, "sidebar"), str(c, "summary")));
    m.insert(QStringLiteral("nsfw"), flag(c, "nsfw"));
    m.insert(QStringLiteral("local"), flag(c, "local"));
    m.insert(QStringLiteral("postingRestricted"), flag(c, "posting_restricted_to_mods"));
    m.insert(QStringLiteral("removed"), flag(c, "removed"));
    m.insert(QStringLiteral("subscribed"), followState(actions));
    m.insert(QStringLiteral("blocked"), has(actions, "blocked_at"));
    m.insert(QStringLiteral("subscribers"), num(c, "subscribers"));
    m.insert(QStringLiteral("posts"), num(c, "posts"));
    m.insert(QStringLiteral("comments"), num(c, "comments"));
    m.insert(QStringLiteral("activeMonthly"), num(c, "users_active_month"));
    return m;
}

QVariantMap LemmyV4Backend::normPerson(const QJsonObject &p) const
{
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(p, "id"));
    m.insert(QStringLiteral("name"), str(p, "name"));
    m.insert(QStringLiteral("displayName"), nonEmpty(str(p, "display_name"), str(p, "name")));
    m.insert(QStringLiteral("actorId"), str(p, "ap_id"));
    m.insert(QStringLiteral("local"), flag(p, "local"));
    m.insert(QStringLiteral("qualifiedName"), str(p, "name") + QLatin1Char('@') + hostOf(str(p, "ap_id")));
    m.insert(QStringLiteral("avatar"), str(p, "avatar"));
    m.insert(QStringLiteral("banner"), str(p, "banner"));
    m.insert(QStringLiteral("bio"), str(p, "bio"));
    m.insert(QStringLiteral("bot"), flag(p, "bot_account"));
    m.insert(QStringLiteral("instanceId"), num(p, "instance_id"));
    m.insert(QStringLiteral("postCount"), num(p, "post_count"));        // counts moved onto Person
    m.insert(QStringLiteral("commentCount"), num(p, "comment_count"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(p, "published_at")));
    return m;
}

QVariantMap LemmyV4Backend::normPersonView(const QJsonObject &pv) const
{
    QVariantMap m = normPerson(obj(pv, "person"));
    m.insert(QStringLiteral("isAdmin"), flag(pv, "is_admin"));
    m.insert(QStringLiteral("banned"), flag(pv, "banned"));
    m.insert(QStringLiteral("blocked"), has(obj(pv, "person_actions"), "blocked_at"));
    return m;
}

QVariantMap LemmyV4Backend::normMessage(const QJsonObject &mv) const
{
    const QJsonObject pm = obj(mv, "private_message");
    QVariantMap m;
    m.insert(QStringLiteral("id"), num(pm, "id"));
    m.insert(QStringLiteral("body"), str(pm, "content"));
    m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(pm, "published_at")));
    m.insert(QStringLiteral("deleted"), flag(pm, "deleted"));
    m.insert(QStringLiteral("read"), false);
    m.insert(QStringLiteral("creator"), normPerson(obj(mv, "creator")));
    m.insert(QStringLiteral("recipient"), normPerson(obj(mv, "recipient")));
    return m;
}

// items[] of {notification{id,read,published_at,kind}, data{type_, ...view}}
QVariantList LemmyV4Backend::normInbox(const QJsonObject &resp, const QString &kind) const
{
    QVariantList out;
    for (const QJsonValue &v : resp.value(QLatin1String("items")).toArray()) {
        const QJsonObject o = v.toObject();
        const QJsonObject n = obj(o, "notification");
        const QJsonObject data = obj(o, "data");
        const QString type = str(data, "type_");
        QVariantMap item;
        item.insert(QStringLiteral("id"), num(n, "id"));
        item.insert(QStringLiteral("read"), flag(n, "read"));
        item.insert(QStringLiteral("publishedMs"), parseTimestamp(str(n, "published_at")));
        if (type == QLatin1String("private_message")) {
            QVariantMap msg = normMessage(data);
            msg.insert(QStringLiteral("read"), flag(n, "read"));
            item.insert(QStringLiteral("kind"), QStringLiteral("message"));
            item.insert(QStringLiteral("message"), msg);
        } else if (type == QLatin1String("comment")) {
            item.insert(QStringLiteral("kind"), kind == QLatin1String("message") ? QStringLiteral("reply") : kind);
            item.insert(QStringLiteral("comment"), normComment(data));
        } else if (type == QLatin1String("post")) {
            // a mention inside a post body
            const QVariantMap p = normPost(data);
            QVariantMap c;
            c.insert(QStringLiteral("id"), 0);
            c.insert(QStringLiteral("postId"), p.value(QStringLiteral("id")));
            c.insert(QStringLiteral("body"), p.value(QStringLiteral("body")));
            c.insert(QStringLiteral("publishedMs"), p.value(QStringLiteral("publishedMs")));
            c.insert(QStringLiteral("creator"), p.value(QStringLiteral("creator")));
            c.insert(QStringLiteral("community"), p.value(QStringLiteral("community")));
            QVariantMap mini;
            mini.insert(QStringLiteral("id"), p.value(QStringLiteral("id")));
            mini.insert(QStringLiteral("title"), p.value(QStringLiteral("title")));
            c.insert(QStringLiteral("post"), mini);
            item.insert(QStringLiteral("kind"), kind);
            item.insert(QStringLiteral("comment"), c);
        } else {
            continue;   // mod_action: not shown yet
        }
        out.append(item);
    }
    return out;
}

// ---------------------------------------------------------------------------
// Moderation / admin
// ---------------------------------------------------------------------------
// Who voted (moderators and admins): pages by cursor; the first page is asked as "1".
// And the moderator / admin requests, under the names Threadfish uses on every server.
ApiCall LemmyV4Backend::pfAction(const QString &action, const QVariantMap &args) const
{
    const bool post = action == QLatin1String("post_votes");
    if (post || action == QLatin1String("comment_votes")) {
        ApiCall c = get(post ? QStringLiteral("/post/like/list") : QStringLiteral("/comment/like/list"));
        const QString id = post ? QStringLiteral("post_id") : QStringLiteral("comment_id");
        c.query.addQueryItem(id, args.value(id).toString());
        const QString page = args.value(QStringLiteral("page")).toString();
        addCursor(c, page == QLatin1String("1") ? QString() : page, args.value(QStringLiteral("limit"), 50).toInt());
        return c;
    }
    struct Route { const char *name, *method, *path; };
    static const Route routes[] = {
        {"post_feature_local", "POST", "/post/feature"},          // + feature_type local
        {"comment_distinguish", "POST", "/comment/distinguish"},
        {"comment_lock", "POST", "/comment/lock"},                // reason is required
        {"community_mod", "POST", "/community/mod"},
        {"community_transfer", "POST", "/community/transfer"},
        {"community_remove", "POST", "/community/remove"},        // reason is required
        {"admin_add", "POST", "/admin/add"},
        {"banned_users", "GET", "/admin/users"},                  // + banned_only
    };
    for (const Route &r : routes) {
        if (action != QLatin1String(r.name))
            continue;
        QVariantMap a = args;
        if (action == QLatin1String("post_feature_local"))
            a.insert(QStringLiteral("feature_type"), QStringLiteral("local"));
        if ((action == QLatin1String("comment_lock") || action == QLatin1String("community_remove"))
                && !a.contains(QStringLiteral("reason")))
            a.insert(QStringLiteral("reason"), QString());
        if (action == QLatin1String("banned_users"))
            a.insert(QStringLiteral("banned_only"), true);
        return routed(r.method, r.path, a);
    }
    return ApiCall();
}

QVariantMap LemmyV4Backend::modCaps() const
{
    QVariantMap m = Backend::modCaps();
    m.insert(QStringLiteral("reasonRequired"), true);
    return m;
}

ApiCall LemmyV4Backend::reportCount(int) const { return ApiCall(); }        // in /account/unread_counts
ApiCall LemmyV4Backend::registrationCount() const { return ApiCall(); }

ApiCall LemmyV4Backend::listReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId) const
{
    ApiCall c = get(QStringLiteral("/report/list"));
    addCursor(c, page, 20);
    c.query.addQueryItem(QStringLiteral("type_"), kind == QLatin1String("message") ? QStringLiteral("private_messages")
                                                : kind == QLatin1String("comment") ? QStringLiteral("comments")
                                                                                   : QStringLiteral("posts"));
    c.query.addQueryItem(QStringLiteral("unresolved_only"), unresolvedOnly ? QStringLiteral("true") : QStringLiteral("false"));
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    return c;
}

ApiCall LemmyV4Backend::listRegistrations(const QString &page, bool pendingOnly) const
{
    ApiCall c = get(QStringLiteral("/admin/registration_application/list"));
    addCursor(c, page, 20);
    c.query.addQueryItem(QStringLiteral("unread_only"), pendingOnly ? QStringLiteral("true") : QStringLiteral("false"));
    return c;
}

// reason is required on v4; expires_at is unix seconds.
ApiCall LemmyV4Backend::banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                                         const QString &reason, qint64 expires) const
{
    QJsonObject b = J({{"community_id", communityId}, {"person_id", personId}, {"ban", ban},
                       {"remove_or_restore_data", removeData}, {"reason", reason}});
    if (ban && expires > 0)
        b.insert(QStringLiteral("expires_at"), double(expires));
    return post(QStringLiteral("/community/ban_user"), b);
}

ApiCall LemmyV4Backend::banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const
{
    QJsonObject b = J({{"person_id", personId}, {"ban", ban}, {"remove_or_restore_data", removeData}, {"reason", reason}});
    if (ban && expires > 0)
        b.insert(QStringLiteral("expires_at"), double(expires));
    return post(QStringLiteral("/admin/ban"), b);
}

ApiCall LemmyV4Backend::purge(const QString &kind, int id, const QString &reason) const
{
    ApiCall c = Backend::purge(kind, id, reason);
    if (!c.isNull())
        c.body.insert(QStringLiteral("reason"), reason);   // required
    return c;
}

ApiCall LemmyV4Backend::modlog(const QString &page, int communityId, int personId) const
{
    ApiCall c = get(QStringLiteral("/modlog"));
    addCursor(c, page, 20);
    if (communityId > 0)
        c.query.addQueryItem(QStringLiteral("community_id"), QString::number(communityId));
    if (personId > 0)
        c.query.addQueryItem(QStringLiteral("other_person_id"), QString::number(personId));
    return c;
}

// /report/list: items[] tagged with type_ ("post" | "comment" | …).
QVariantList LemmyV4Backend::normReports(const QJsonObject &resp, const QString &kind) const
{
    QVariantList out;
    const QString want = kind == QLatin1String("message") ? QStringLiteral("private_message")
                       : kind == QLatin1String("comment") ? QStringLiteral("comment") : QStringLiteral("post");
    for (const QJsonValue &v : resp.value(QLatin1String("items")).toArray()) {
        const QJsonObject o = v.toObject();
        if (str(o, "type_") == want)
            out.append(normReport(o, want == QLatin1String("private_message") ? QStringLiteral("message") : want));
    }
    return out;
}

// /modlog: items[] of {modlog{kind, is_revert, reason, …}, moderator, target_*}.
QVariantList LemmyV4Backend::normModlog(const QJsonObject &resp) const
{
    QVariantList out;
    for (const QJsonValue &v : resp.value(QLatin1String("items")).toArray()) {
        const QJsonObject view = v.toObject();
        const QJsonObject l = obj(view, "modlog");
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(l, "id"));
        m.insert(QStringLiteral("kind"), str(l, "kind"));
        m.insert(QStringLiteral("revert"), flag(l, "is_revert"));
        m.insert(QStringLiteral("reason"), str(l, "reason"));
        m.insert(QStringLiteral("publishedMs"), parseTimestamp(str(l, "published_at")));
        m.insert(QStringLiteral("expiresMs"), parseTimestamp(str(l, "expires_at")));
        const QJsonObject mod = obj(view, "moderator");
        m.insert(QStringLiteral("moderator"), mod.isEmpty() ? QVariant() : QVariant(normPerson(mod)));
        const QJsonObject tp = obj(view, "target_person");
        m.insert(QStringLiteral("person"), tp.isEmpty() ? QVariant() : QVariant(normPerson(tp)));
        const QJsonObject c = obj(view, "target_community");
        m.insert(QStringLiteral("community"), c.isEmpty() ? QVariant()
                 : QVariant(normCommunity(QJsonObject{{QStringLiteral("community"), c}})));
        const QJsonObject p = obj(view, "target_post");
        if (!p.isEmpty()) {
            QVariantMap pm;
            pm.insert(QStringLiteral("id"), num(p, "id"));
            pm.insert(QStringLiteral("title"), str(p, "name"));
            m.insert(QStringLiteral("post"), pm);
        } else {
            m.insert(QStringLiteral("post"), QVariant());
        }
        const QJsonObject cm = obj(view, "target_comment");
        if (!cm.isEmpty()) {
            QVariantMap x;
            x.insert(QStringLiteral("id"), num(cm, "id"));
            x.insert(QStringLiteral("postId"), num(cm, "post_id"));
            x.insert(QStringLiteral("body"), str(cm, "content"));
            m.insert(QStringLiteral("comment"), x);
        } else {
            m.insert(QStringLiteral("comment"), QVariant());
        }
        out.append(m);
    }
    return out;
}

// ---------------------------------------------------------------------------
// Account settings
// ---------------------------------------------------------------------------
QStringList LemmyV4Backend::settingsKeys() const
{
    return QStringList() << "displayName" << "bio" << "avatar" << "banner" << "email" << "botAccount"
                         << "showNsfw" << "blurNsfw" << "showBots" << "showReadPosts"
                         << "defaultListing" << "defaultSort" << "defaultCommentSort"
                         << "emailNotifications" << "privateMessages" << "languages";
}

// "TopWeek" style UI tokens back from the wire pair.
QString LemmyV4Backend::uiSort(const QString &wire, int seconds) const
{
    for (const QString &ui : postSorts()) {
        const QPair<QString, int> w = wireSort(ui);
        if (w.first == wire && (w.first != QLatin1String("top") || w.second == seconds))
            return ui;
    }
    return QString();
}

static QString pascal(const QString &snakeName)
{
    QString out;
    bool up = true;
    for (const QChar ch : snakeName) {
        if (ch == QLatin1Char('_')) { up = true; continue; }
        out += up ? ch.toUpper() : ch;
        up = false;
    }
    return out;
}

// avatar/banner are uploaded or deleted on their own endpoints.
ApiCall LemmyV4Backend::saveSettings(const QVariantMap &c) const
{
    static const char *const map[][2] = {
        {"displayName", "display_name"}, {"bio", "bio"}, {"email", "email"}, {"botAccount", "bot_account"},
        {"showNsfw", "show_nsfw"}, {"blurNsfw", "blur_nsfw"}, {"showBots", "show_bot_accounts"},
        {"showReadPosts", "show_read_posts"}, {"emailNotifications", "send_notifications_to_email"},
        {"privateMessages", "private_messages_enabled"},
    };
    QJsonObject b;
    for (const auto &m : map)
        if (c.contains(QLatin1String(m[0])))
            b.insert(QLatin1String(m[1]), QJsonValue::fromVariant(c.value(QLatin1String(m[0]))));
    if (c.contains(QStringLiteral("defaultListing")))
        b.insert(QStringLiteral("default_listing_type"), snake(c.value(QStringLiteral("defaultListing")).toString()));
    if (c.contains(QStringLiteral("defaultSort"))) {
        const QPair<QString, int> w = wireSort(c.value(QStringLiteral("defaultSort")).toString());
        b.insert(QStringLiteral("default_post_sort_type"), w.first);
        b.insert(QStringLiteral("default_post_time_range_seconds"), w.second);
    }
    if (c.contains(QStringLiteral("defaultCommentSort")))
        b.insert(QStringLiteral("default_comment_sort_type"), snake(c.value(QStringLiteral("defaultCommentSort")).toString()));
    if (c.contains(QStringLiteral("languages")))
        b.insert(QStringLiteral("discussion_languages"), QJsonArray::fromVariantList(c.value(QStringLiteral("languages")).toList()));
    return put(QStringLiteral("/account/settings/save"), b);
}

ApiCall LemmyV4Backend::changePassword(const QString &oldPassword, const QString &newPassword) const
{
    return put(QStringLiteral("/account/auth/change_password"),
               J({{"old_password", oldPassword}, {"new_password", newPassword}, {"new_password_verify", newPassword},
                  {"stay_logged_in", true}}));
}

ApiCall LemmyV4Backend::totpGenerate() const { return post(QStringLiteral("/account/auth/totp/generate")); }

ApiCall LemmyV4Backend::totpUpdate(const QString &token, bool enabled) const
{
    return post(QStringLiteral("/account/auth/totp/edit"), J({{"totp_token", token}, {"enabled", enabled}}));
}

// v4 splits instance blocks into "their communities" and "their users".
QList<ApiCall> LemmyV4Backend::blockInstance(int instanceId, bool block) const
{
    const QJsonObject b = J({{"instance_id", instanceId}, {"block", block}});
    return QList<ApiCall>() << post(QStringLiteral("/account/block/instance/communities"), b)
                            << post(QStringLiteral("/account/block/instance/persons"), b);
}

UploadSpec LemmyV4Backend::profileImageUpload(const QString &kind) const
{
    UploadSpec u;
    u.path = kind == QLatin1String("banner") ? QStringLiteral("/api/v4/account/banner") : QStringLiteral("/api/v4/account/avatar");
    u.field = QStringLiteral("image");
    u.cookieAuth = false;
    return u;
}

ApiCall LemmyV4Backend::clearProfileImage(const QString &kind) const
{
    return del(kind == QLatin1String("banner") ? QStringLiteral("/account/banner") : QStringLiteral("/account/avatar"), QJsonObject());
}

QVariantMap LemmyV4Backend::normAccount(const QJsonObject &site, const QJsonObject &my) const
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
    s.insert(QStringLiteral("defaultListing"), pascal(str(lu, "default_listing_type")));
    s.insert(QStringLiteral("defaultSort"), uiSort(str(lu, "default_post_sort_type"), num(lu, "default_post_time_range_seconds")));
    s.insert(QStringLiteral("defaultCommentSort"), pascal(str(lu, "default_comment_sort_type")));
    s.insert(QStringLiteral("emailNotifications"), flag(lu, "send_notifications_to_email"));
    s.insert(QStringLiteral("privateMessages"), lu.contains(QLatin1String("private_messages_enabled"))
                                                ? flag(lu, "private_messages_enabled") : true);
    s.insert(QStringLiteral("totpEnabled"), flag(lu, "totp_2fa_enabled"));
    s.insert(QStringLiteral("languages"), my.value(QLatin1String("discussion_languages")).toArray().toVariantList());

    QVariantList langs;
    for (const QJsonValue &v : site.value(QLatin1String("all_languages")).toArray()) {
        const QJsonObject l = v.toObject();
        if (num(l, "id") == 0)
            continue;
        QVariantMap m;
        m.insert(QStringLiteral("id"), num(l, "id"));
        m.insert(QStringLiteral("code"), str(l, "code"));
        m.insert(QStringLiteral("name"), str(l, "name"));
        langs.append(m);
    }
    QVariantList persons, communities, instances;
    for (const QJsonValue &v : my.value(QLatin1String("person_blocks")).toArray())
        persons.append(normPerson(v.toObject()));
    for (const QJsonValue &v : my.value(QLatin1String("community_blocks")).toArray())
        communities.append(normCommunity(QJsonObject{{QStringLiteral("community"), v.toObject()}}));
    QSet<int> seen;
    for (const char *key : {"instance_communities_blocks", "instance_persons_blocks"}) {
        for (const QJsonValue &v : my.value(QLatin1String(key)).toArray()) {
            const QJsonObject i = v.toObject();
            if (seen.contains(num(i, "id")))
                continue;
            seen.insert(num(i, "id"));
            QVariantMap m;
            m.insert(QStringLiteral("id"), num(i, "id"));
            m.insert(QStringLiteral("domain"), str(i, "domain"));
            instances.append(m);
        }
    }
    QVariantMap blocks;
    blocks.insert(QStringLiteral("persons"), persons);
    blocks.insert(QStringLiteral("communities"), communities);
    blocks.insert(QStringLiteral("instances"), instances);
    QVariantMap m;
    m.insert(QStringLiteral("settings"), s);
    m.insert(QStringLiteral("allLanguages"), langs);
    m.insert(QStringLiteral("blocks"), blocks);
    return m;
}
