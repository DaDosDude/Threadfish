#ifndef THREADFISH_BACKEND_H
#define THREADFISH_BACKEND_H

#include <QJsonArray>
#include <QList>
#include <QJsonObject>
#include <QPair>
#include <QString>
#include <QStringList>
#include <QUrlQuery>
#include <QVariantList>
#include <QVariantMap>

// One HTTP call against an instance, described independently of the network
// layer so backends stay pure (and unit-testable). An empty path means
// "not needed on this backend".
struct ApiCall {
    QString method;      // GET, POST, PUT, DELETE
    QString path;        // relative to apiRoot(), e.g. "/post/list"
    QUrlQuery query;     // GET parameters
    QJsonObject body;    // JSON body for POST/PUT/DELETE
    bool isNull() const { return path.isEmpty(); }
};

// Multipart image upload. path is relative to the *host* root, because
// Lemmy 0.19 uploads to /pictrs/image (outside /api/v3).
struct UploadSpec {
    QString path;
    QString field;
    bool cookieAuth;     // also send "Cookie: jwt=<token>" (pict-rs on 0.19)
};

// ---------------------------------------------------------------------------
// Canonical shapes (plain QVariantMaps, straight into QML):
//
// Post:      id title body url thumbnail videoUrl lastActivityMs nsfw locked featured
//            featuredCommunity featuredLocal deleted removed hidden published publishedMs
//            updatedMs score upvotes downvotes comments myVote saved read apId imageRatio
//            creatorId communityId creatorBannedFromCommunity creator{Person} community{Community}
// Comment:   id postId parentId depth path body published publishedMs
//            updatedMs score upvotes downvotes childCount myVote saved
//            deleted removed locked distinguished apId creatorId creatorBannedFromCommunity
//            creator{Person} post{id,title} community{Community}
// Community: id name title qualifiedName actorId icon banner description local
//            nsfw postingRestricted subscribed blocked removed hidden subscribers posts comments
// Person:    id name displayName qualifiedName actorId avatar banner bio bot local
//            banned isAdmin postCount commentCount publishedMs flair (PieFed)
// Inbox:     kind(reply|mention|message) id read publishedMs
//            comment{Comment}|message{Message}
// Message:   id body publishedMs deleted read creator{Person} recipient{Person}
// Site:      personId username displayName avatar isAdmin moderates[communityId]
//            siteName siteIcon siteDescription version
// ---------------------------------------------------------------------------
class Backend
{
public:
    virtual ~Backend() {}

    virtual QString software() const = 0;     // "lemmy" | "piefed"
    virtual QString apiRoot() const = 0;      // "/api/v3" | "/api/v4" | "/api/alpha"
    virtual QString apiLabel() const = 0;

    // Opaque page tokens: "" = first page. Number-paged backends return
    // page+1; Lemmy v4 returns the server cursor.
    virtual QString nextPage(const QJsonObject &resp, const QString &page, int count) const;

    // Native value lists offered by the UI (never remapped on the wire,
    // except v4 Top* -> top + time_range_seconds).
    virtual QStringList postSorts() const = 0;
    virtual QStringList commentSorts() const = 0;
    virtual QStringList communitySorts() const = 0;
    virtual QStringList listingTypes() const = 0;
    virtual QStringList communityListingTypes() const;
    virtual QStringList searchTypes() const = 0;
    virtual QString defaultPostSort() const { return QStringLiteral("Hot"); }
    virtual QString defaultCommentSort() const { return QStringLiteral("Hot"); }
    virtual bool supportsTotp() const { return true; }

    // ---- requests ---------------------------------------------------------
    virtual ApiCall login(const QString &user, const QString &password, const QString &totp) const = 0;
    virtual ApiCall site() const;
    virtual ApiCall account() const { return ApiCall(); }     // v4 only
    virtual ApiCall unreadCount() const;

    virtual ApiCall listPosts(const QVariantMap &opts) const = 0;
    virtual ApiCall getPost(int postId) const;
    virtual ApiCall createPost(const QVariantMap &p) const = 0;           // communityId title body url nsfw altText
    virtual ApiCall editPost(int postId, const QVariantMap &p) const = 0;
    virtual ApiCall deletePost(int postId, bool deleted) const;
    virtual ApiCall votePost(int postId, int score) const;
    virtual ApiCall savePost(int postId, bool save) const;
    virtual ApiCall hidePost(int postId, bool hide) const = 0;
    virtual ApiCall markPostRead(int postId, bool read) const = 0;
    virtual ApiCall reportPost(int postId, const QString &reason) const;
    virtual ApiCall lockPost(int postId, bool locked, const QString &reason) const;
    virtual ApiCall featurePost(int postId, bool featured) const;
    virtual ApiCall removePost(int postId, bool removed, const QString &reason) const;

    virtual ApiCall listComments(int postId, const QString &sort, const QString &page, int parentId) const;
    virtual ApiCall getComment(int commentId) const;
    virtual ApiCall createComment(int postId, int parentId, const QString &text) const;
    virtual ApiCall editComment(int commentId, const QString &text) const;
    virtual ApiCall deleteComment(int commentId, bool deleted) const;
    virtual ApiCall voteComment(int commentId, int score) const;
    virtual ApiCall saveComment(int commentId, bool save) const;
    virtual ApiCall reportComment(int commentId, const QString &reason) const;
    virtual ApiCall removeComment(int commentId, bool removed, const QString &reason) const;

    virtual ApiCall listCommunities(const QVariantMap &opts) const;
    virtual ApiCall getCommunity(const QString &nameOrId) const;
    virtual ApiCall followCommunity(int communityId, bool follow) const;
    virtual ApiCall blockCommunity(int communityId, bool block) const;

    virtual ApiCall getPerson(const QString &nameOrId, const QString &page) const;
    // Empty when getPerson() already returns content (v3/PieFed).
    virtual ApiCall personContent(const QString &nameOrId, const QString &page, bool saved) const;
    virtual ApiCall blockPerson(int personId, bool block) const;

    // Inbox: kind = "reply" | "mention" | "message"
    virtual ApiCall listInbox(const QString &kind, const QString &page, bool unreadOnly) const = 0;
    virtual ApiCall markInboxRead(const QString &kind, int id, bool read) const = 0;
    virtual ApiCall markAllRead() const;
    virtual ApiCall sendMessage(int recipientId, const QString &text) const;
    virtual ApiCall deleteMessage(int messageId) const;

    virtual ApiCall search(const QString &q, const QString &type, const QString &page, int communityId = 0) const = 0;
    virtual ApiCall resolveObject(const QString &q) const;

    // ---- moderation / admin ----------------------------------------------
    // kind = "post" | "comment"; purge kind adds "person" | "community".
    // expires: unix seconds, 0 = permanent. Null calls = unsupported.
    virtual QVariantMap modCaps() const;
    // Extras by name: PieFed's (polls, subscriptions, feeds, notes…) and, on Lemmy, the
    // vote lists and moderator / admin requests (the same names everywhere). Method and
    // path for that action; the args go into the body (or the query for GET). None:
    // the client answers "not_supported".
    virtual ApiCall pfAction(const QString &action, const QVariantMap &args) const
    { Q_UNUSED(action); Q_UNUSED(args); return ApiCall(); }
    virtual ApiCall reportCount(int communityId) const;
    virtual ApiCall notificationCount() const { return ApiCall(); }       // PieFed: {count} of every unread notification
    virtual ApiCall registrationCount() const;
    // kind: post | comment | message (private messages, admins)
    virtual ApiCall listReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId) const;
    // private message reports: Lemmy 0.19 /private_message_report, PieFed and Lemmy 1.0 /private_message/report
    virtual QString pmReportPath() const { return QStringLiteral("/private_message_report"); }
    virtual ApiCall resolveReport(const QString &kind, int reportId, bool resolved) const;
    virtual ApiCall listRegistrations(const QString &page, bool pendingOnly) const;
    virtual ApiCall approveRegistration(int appId, int personId, bool approve, const QString &reason) const;
    virtual ApiCall banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                                     const QString &reason, qint64 expires) const;
    virtual ApiCall banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const;
    virtual ApiCall purge(const QString &kind, int id, const QString &reason) const;
    virtual ApiCall modlog(const QString &page, int communityId, int personId) const;

    // ---- topics and feeds ----------------------------------------------
    // PieFed groups communities into topics (and user feeds); Lemmy has
    // neither (null calls).
    virtual ApiCall listTopics() const { return ApiCall(); }
    virtual ApiCall listFeeds() const { return ApiCall(); }
    // [{id, name, slug, description, communitiesCount, subscribers, subscribed,
    //   activityAlert, userId, actorId, nsfw, communities[Community], children[...]}]
    QVariantList normTopicTree(const QJsonObject &resp, const char *key) const;

    // ---- account settings stored on the server --------------------------
    // Canonical keys: displayName bio avatar banner email botAccount
    // showNsfw blurNsfw showBots showReadPosts defaultListing defaultSort
    // defaultCommentSort emailNotifications privateMessages (v4 bool)
    // acceptMessages (PieFed None|Local|Trusted|All) languages[ids]
    // hideLowQuality nsfwVisibility nsflVisibility botVisibility aiVisibility
    // (PieFed Show|Blur|Hide|Transparent; ai Show|Hide|Label|Transparent).
    virtual QStringList settingsKeys() const = 0;          // what saveSettings() can change
    virtual ApiCall saveSettings(const QVariantMap &changes) const = 0;
    virtual ApiCall changePassword(const QString &oldPassword, const QString &newPassword) const;   // null = unsupported
    virtual ApiCall totpGenerate() const;
    virtual ApiCall totpUpdate(const QString &token, bool enabled) const;
    virtual QList<ApiCall> blockInstance(int instanceId, bool block) const;
    // Lemmy 1.x uploads avatar/banner to their own endpoints; elsewhere the
    // image is uploaded normally and its URL saved (empty path here).
    virtual UploadSpec profileImageUpload(const QString &kind) const;
    virtual ApiCall clearProfileImage(const QString &kind) const;
    // {settings, allLanguages[{id,name,code}], blocks{persons, communities, instances[{id,domain}]}}
    virtual QVariantMap normAccount(const QJsonObject &site, const QJsonObject &my) const = 0;

    virtual UploadSpec uploadSpec() const = 0;
    virtual QString uploadedUrl(const QJsonObject &resp, const QString &baseUrl) const;

    // ---- normalisation ----------------------------------------------------
    virtual QVariantMap normPost(const QJsonObject &postView) const = 0;
    virtual QVariantMap normComment(const QJsonObject &commentView) const = 0;
    virtual QVariantMap normCommunity(const QJsonObject &communityView) const = 0;
    virtual QVariantMap normPerson(const QJsonObject &person) const = 0;
    virtual QVariantMap normPersonView(const QJsonObject &personView) const = 0;
    virtual QVariantMap normMessage(const QJsonObject &messageView) const = 0;
    virtual QVariantList normInbox(const QJsonObject &resp, const QString &kind) const = 0;
    virtual QVariantMap normSite(const QJsonObject &site, const QJsonObject &account) const;
    QVariantList normFollows(const QJsonArray &follows, const QJsonArray &moderates = QJsonArray()) const;
    virtual QVariantMap normUnread(const QJsonObject &resp) const;
    virtual QVariantMap normPersonContent(const QJsonObject &resp) const;   // {posts, comments}

    // Report:       kind(post|comment|message) id reason resolved publishedMs reporter{Person}
    //               resolver{Person}|null author{Person} post{Post}
    //               comment{Comment}|null community{Community} originalTitle
    //               originalBody originalUrl originalText
    // Registration: id personId name answer email publishedMs
    //               status(pending|approved|denied) denyReason admin{Person}|null
    // ModlogEntry:  kind (v4 names, e.g. mod_remove_post) revert reason
    //               publishedMs expiresMs moderator{Person}|null person{Person}|null
    //               community{Community}|null post{id,title}|null comment{id,body}|null
    virtual QVariantList normReports(const QJsonObject &resp, const QString &kind) const;
    virtual QVariantList normRegistrations(const QJsonObject &resp) const;
    virtual QVariantList normModlog(const QJsonObject &resp) const;
    virtual QVariantMap normReportCount(const QJsonObject &resp) const;   // {reports} or {registrations}
    QVariantMap normReport(const QJsonObject &view, const QString &kind) const;

    virtual QString tokenFromLogin(const QJsonObject &resp) const;
    QVariantList normPosts(const QJsonObject &resp) const;
    QVariantList normComments(const QJsonObject &resp) const;   // tree-ordered
    QVariantList normCommunities(const QJsonObject &resp) const;
    QVariantMap normSearch(const QJsonObject &resp) const;
    QVariantMap normGetPost(const QJsonObject &resp) const;     // post + communityView, moderators, crossPosts
    QVariantMap normGetCommunity(const QJsonObject &resp) const; // community + moderators
    QVariantMap normPersonDetails(const QJsonObject &resp) const; // person + moderates (+ content on v3/PieFed)
    QVariantMap normResolve(const QJsonObject &resp) const;

    // ---- helpers ----------------------------------------------------------
    static QString hostOf(const QString &actorId);
    static qint64 parseTimestamp(const QString &ts);
    static QVariantList orderCommentTree(const QVariantList &flat);
    static QString errorFromBody(const QByteArray &body, int httpStatus);
    static int pageNumber(const QString &page);
    static bool isCursor(const QString &page);
    static void addPaging(ApiCall &c, const QString &page, int limit);
    static QString postKind(const QString &url, const QString &contentType, const QString &postType);
    // A URL QtMultimedia can play directly, or "" (YouTube etc. open outside).
    static QString videoUrl(const QString &url, const QString &contentType, const QString &embedUrl);
    static QJsonArray listOf(const QJsonObject &resp, const char *key);
    // height / width of the picture, 0 when the server doesn't say (Lemmy next to the post, PieFed in it)
    static double imageRatio(const QJsonObject &postView);
    static ApiCall get(const QString &path);
    // method + path with the args: the query for GET, else the body
    static ApiCall routed(const char *method, const char *path, const QVariantMap &args);
    static ApiCall post(const QString &path, const QJsonObject &body = QJsonObject());
    static ApiCall put(const QString &path, const QJsonObject &body);
    static ApiCall del(const QString &path, const QJsonObject &body);
    static QVariantMap pathFields(const QString &path);   // parentId, depth
};

// Lemmy 0.19 (/api/v3). PieFed's API was modelled on it, so PiefedBackend
// derives from this and only overrides what differs.
class LemmyBackend : public Backend
{
public:
    // Of the PieFed extras: the vote lists and the moderator / admin requests Lemmy has too
    ApiCall pfAction(const QString &action, const QVariantMap &args) const override;
    QString software() const override { return QStringLiteral("lemmy"); }
    QString apiRoot() const override { return QStringLiteral("/api/v3"); }
    QString apiLabel() const override { return QStringLiteral("Lemmy API v3"); }

    QStringList postSorts() const override;
    QStringList commentSorts() const override;
    QStringList communitySorts() const override;
    QStringList listingTypes() const override;
    QStringList searchTypes() const override;
    QString defaultPostSort() const override { return QStringLiteral("Active"); }

    ApiCall login(const QString &user, const QString &password, const QString &totp) const override;
    ApiCall listPosts(const QVariantMap &opts) const override;
    ApiCall createPost(const QVariantMap &p) const override;
    ApiCall editPost(int postId, const QVariantMap &p) const override;
    ApiCall hidePost(int postId, bool hide) const override;
    ApiCall markPostRead(int postId, bool read) const override;
    ApiCall listInbox(const QString &kind, const QString &page, bool unreadOnly) const override;
    ApiCall markInboxRead(const QString &kind, int id, bool read) const override;
    ApiCall search(const QString &q, const QString &type, const QString &page, int communityId = 0) const override;
    UploadSpec uploadSpec() const override;
    QStringList settingsKeys() const override;
    ApiCall saveSettings(const QVariantMap &changes) const override;
    QVariantMap normAccount(const QJsonObject &site, const QJsonObject &my) const override;

    QVariantMap normPost(const QJsonObject &pv) const override;
    QVariantMap normComment(const QJsonObject &cv) const override;
    QVariantMap normCommunity(const QJsonObject &cv) const override;
    QVariantMap normPerson(const QJsonObject &p) const override;
    QVariantMap normPersonView(const QJsonObject &pv) const override;
    QVariantMap normMessage(const QJsonObject &mv) const override;
    QVariantList normInbox(const QJsonObject &resp, const QString &kind) const override;

protected:
    // Field-name hooks: the only differences PieFed needs for shared shapes.
    virtual QString postTitleKey() const { return QStringLiteral("name"); }
    virtual QString commentBodyKey() const { return QStringLiteral("content"); }
    virtual QString creatorIdKey() const { return QStringLiteral("creator_id"); }
    virtual QString inboxListKey(const QString &kind) const;
    virtual QString inboxRefKey(const QString &kind) const;
    QVariantMap commentFields(const QJsonObject &cv) const;
    QVariantMap postFields(const QJsonObject &pv) const;
};

class PiefedBackend : public LemmyBackend
{
public:
    QString pmReportPath() const override { return QStringLiteral("/private_message/report"); }
    QString software() const override { return QStringLiteral("piefed"); }
    QString apiRoot() const override { return QStringLiteral("/api/alpha"); }
    QString apiLabel() const override { return QStringLiteral("PieFed API alpha"); }
    bool supportsTotp() const override { return false; }

    QStringList postSorts() const override;
    QStringList commentSorts() const override;
    QStringList communitySorts() const override;
    QStringList listingTypes() const override;
    QStringList communityListingTypes() const override;
    QStringList searchTypes() const override;
    QString defaultPostSort() const override { return QStringLiteral("Hot"); }

    ApiCall login(const QString &user, const QString &password, const QString &totp) const override;
    ApiCall listPosts(const QVariantMap &opts) const override;
    ApiCall createPost(const QVariantMap &p) const override;
    ApiCall editPost(int postId, const QVariantMap &p) const override;
    ApiCall hidePost(int postId, bool hide) const override;
    ApiCall markPostRead(int postId, bool read) const override;
    ApiCall listComments(int postId, const QString &sort, const QString &page, int parentId) const override;
    ApiCall createComment(int postId, int parentId, const QString &text) const override;
    ApiCall editComment(int commentId, const QString &text) const override;
    ApiCall listInbox(const QString &kind, const QString &page, bool unreadOnly) const override;
    ApiCall markInboxRead(const QString &kind, int id, bool read) const override;
    ApiCall search(const QString &q, const QString &type, const QString &page, int communityId = 0) const override;
    ApiCall getPerson(const QString &nameOrId, const QString &page) const override;
    UploadSpec uploadSpec() const override;

    QVariantMap modCaps() const override;
    ApiCall pfAction(const QString &action, const QVariantMap &args) const override;
    ApiCall listTopics() const override;
    ApiCall listFeeds() const override;
    QStringList settingsKeys() const override;
    ApiCall saveSettings(const QVariantMap &changes) const override;
    ApiCall changePassword(const QString &, const QString &) const override { return ApiCall(); }   // not implemented upstream
    ApiCall totpGenerate() const override { return ApiCall(); }
    ApiCall totpUpdate(const QString &, bool) const override { return ApiCall(); }
    QVariantMap normAccount(const QJsonObject &site, const QJsonObject &my) const override;
    ApiCall reportCount(int communityId) const override;
    ApiCall registrationCount() const override;
    ApiCall notificationCount() const override { return get(QStringLiteral("/user/notifications_count")); }
    ApiCall listRegistrations(const QString &page, bool pendingOnly) const override;
    ApiCall approveRegistration(int appId, int personId, bool approve, const QString &reason) const override;
    ApiCall banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                             const QString &reason, qint64 expires) const override;
    ApiCall banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const override;
    ApiCall purge(const QString &kind, int id, const QString &reason) const override;

    QVariantMap normPost(const QJsonObject &pv) const override;
    QVariantMap normCommunity(const QJsonObject &cv) const override;
    QVariantMap normPerson(const QJsonObject &p) const override;
    QVariantMap normPersonView(const QJsonObject &pv) const override;
    QVariantMap normComment(const QJsonObject &cv) const override;
    QVariantList normInbox(const QJsonObject &resp, const QString &kind) const override;
    QVariantList normRegistrations(const QJsonObject &resp) const override;

protected:
    QString postTitleKey() const override { return QStringLiteral("title"); }
    QString commentBodyKey() const override { return QStringLiteral("body"); }
    QString creatorIdKey() const override { return QStringLiteral("user_id"); }
    QString inboxListKey(const QString &kind) const override;
    QString inboxRefKey(const QString &kind) const override;
};

// Lemmy 1.x (/api/v4).
class LemmyV4Backend : public Backend
{
public:
    QString pmReportPath() const override { return QStringLiteral("/private_message/report"); }
    ApiCall pfAction(const QString &action, const QVariantMap &args) const override;   // votes, mod / admin
    QString software() const override { return QStringLiteral("lemmy"); }
    QString apiRoot() const override { return QStringLiteral("/api/v4"); }
    QString apiLabel() const override { return QStringLiteral("Lemmy API v4"); }
    QString nextPage(const QJsonObject &resp, const QString &page, int count) const override;

    QStringList postSorts() const override;
    QStringList commentSorts() const override;
    QStringList communitySorts() const override;
    QStringList listingTypes() const override;
    QStringList communityListingTypes() const override;
    QStringList searchTypes() const override;
    QString defaultPostSort() const override { return QStringLiteral("Active"); }

    ApiCall login(const QString &user, const QString &password, const QString &totp) const override;
    ApiCall account() const override;
    ApiCall unreadCount() const override;
    ApiCall listPosts(const QVariantMap &opts) const override;
    ApiCall createPost(const QVariantMap &p) const override;
    ApiCall editPost(int postId, const QVariantMap &p) const override;
    ApiCall deletePost(int postId, bool deleted) const override;
    ApiCall votePost(int postId, int score) const override;
    ApiCall hidePost(int postId, bool hide) const override;
    ApiCall markPostRead(int postId, bool read) const override;
    ApiCall featurePost(int postId, bool featured) const override;
    ApiCall lockPost(int postId, bool locked, const QString &reason) const override;
    ApiCall listComments(int postId, const QString &sort, const QString &page, int parentId) const override;
    ApiCall deleteComment(int commentId, bool deleted) const override;
    ApiCall voteComment(int commentId, int score) const override;
    ApiCall listCommunities(const QVariantMap &opts) const override;
    ApiCall blockCommunity(int communityId, bool block) const override;
    ApiCall getPerson(const QString &nameOrId, const QString &page) const override;
    ApiCall personContent(const QString &nameOrId, const QString &page, bool saved) const override;
    ApiCall blockPerson(int personId, bool block) const override;
    ApiCall listInbox(const QString &kind, const QString &page, bool unreadOnly) const override;
    ApiCall markInboxRead(const QString &kind, int id, bool read) const override;
    ApiCall markAllRead() const override;
    ApiCall deleteMessage(int messageId) const override;
    ApiCall search(const QString &q, const QString &type, const QString &page, int communityId = 0) const override;
    UploadSpec uploadSpec() const override;

    QVariantMap modCaps() const override;
    QStringList settingsKeys() const override;
    ApiCall saveSettings(const QVariantMap &changes) const override;
    ApiCall changePassword(const QString &oldPassword, const QString &newPassword) const override;
    ApiCall totpGenerate() const override;
    ApiCall totpUpdate(const QString &token, bool enabled) const override;
    QList<ApiCall> blockInstance(int instanceId, bool block) const override;
    UploadSpec profileImageUpload(const QString &kind) const override;
    ApiCall clearProfileImage(const QString &kind) const override;
    QVariantMap normAccount(const QJsonObject &site, const QJsonObject &my) const override;
    QString uiSort(const QString &wire, int seconds) const;     // inverse of wireSort
    ApiCall reportCount(int communityId) const override;          // part of unread_counts
    ApiCall registrationCount() const override;
    ApiCall listReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId) const override;
    ApiCall listRegistrations(const QString &page, bool pendingOnly) const override;
    ApiCall banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                             const QString &reason, qint64 expires) const override;
    ApiCall banFromSite(int personId, bool ban, bool removeData, const QString &reason, qint64 expires) const override;
    ApiCall purge(const QString &kind, int id, const QString &reason) const override;
    ApiCall modlog(const QString &page, int communityId, int personId) const override;
    QVariantList normReports(const QJsonObject &resp, const QString &kind) const override;
    QVariantList normModlog(const QJsonObject &resp) const override;

    QVariantMap normSite(const QJsonObject &site, const QJsonObject &account) const override;
    QVariantMap normUnread(const QJsonObject &resp) const override;
    QVariantMap normPersonContent(const QJsonObject &resp) const override;
    QVariantMap normPost(const QJsonObject &pv) const override;
    QVariantMap normComment(const QJsonObject &cv) const override;
    QVariantMap normCommunity(const QJsonObject &cv) const override;
    QVariantMap normPerson(const QJsonObject &p) const override;
    QVariantMap normPersonView(const QJsonObject &pv) const override;
    QVariantMap normMessage(const QJsonObject &mv) const override;
    QVariantList normInbox(const QJsonObject &resp, const QString &kind) const override;

    // "TopWeek" -> ("top", 604800); "MostComments" -> ("most_comments", 0)
    static QPair<QString, int> wireSort(const QString &uiSort);
    static QString snake(const QString &camel);
};

// Picks the backend from nodeinfo: software name, and for Lemmy the major
// version (0.x -> API v3, 1.x+ -> API v4). forceApi ("v3"/"v4") overrides.
Backend *createBackend(const QString &software, const QString &version = QString(),
                       const QString &forceApi = QString());

#endif
