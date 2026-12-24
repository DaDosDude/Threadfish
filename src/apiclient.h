#ifndef THREADFISH_APICLIENT_H
#define THREADFISH_APICLIENT_H

#include <QJSValue>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QScopedPointer>
#include <QSharedPointer>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <functional>

#include "backend.h"

class QNetworkAccessManager;
class QTimer;
class TokenStore;
class QNetworkRequest;
class QJSEngine;

// The only thing QML talks to. Owns the account list, picks the backend for
// the active instance and exposes async calls as  api.getPosts(opts, cb)
// where cb is  function(error, result) { ... }  — error is "" on success.
class ApiClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY accountChanged)
    Q_PROPERTY(QString instance READ instance NOTIFY accountChanged)
    Q_PROPERTY(QString baseUrl READ currentBaseUrl NOTIFY accountChanged)
    Q_PROPERTY(QString software READ software NOTIFY accountChanged)
    Q_PROPERTY(QString softwareVersion READ softwareVersion NOTIFY softwareVersionChanged)
    Q_PROPERTY(QString apiLabel READ apiLabel NOTIFY accountChanged)
    Q_PROPERTY(QString username READ username NOTIFY accountChanged)
    Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY accountChanged)
    Q_PROPERTY(int currentAccount READ currentAccount NOTIFY accountChanged)
    Q_PROPERTY(QVariantList accounts READ accounts NOTIFY accountsChanged)
    Q_PROPERTY(QStringList postSorts READ postSorts NOTIFY accountChanged)
    Q_PROPERTY(QStringList commentSorts READ commentSorts NOTIFY accountChanged)
    Q_PROPERTY(QStringList communitySorts READ communitySorts NOTIFY accountChanged)
    Q_PROPERTY(QStringList listingTypes READ listingTypes NOTIFY accountChanged)
    Q_PROPERTY(QStringList communityListingTypes READ communityListingTypes NOTIFY accountChanged)
    Q_PROPERTY(QStringList searchTypes READ searchTypes NOTIFY accountChanged)
    Q_PROPERTY(QString defaultPostSort READ defaultPostSort NOTIFY accountChanged)
    Q_PROPERTY(bool supportsTotp READ supportsTotp NOTIFY accountChanged)
    Q_PROPERTY(QVariantMap site READ site NOTIFY siteChanged)
    Q_PROPERTY(int myPersonId READ myPersonId NOTIFY siteChanged)
    Q_PROPERTY(int unread READ unread NOTIFY unreadChanged)
    // over all accounts with a login, as last seen: {total, accounts (with any), checked (all), each [per account]}
    Q_PROPERTY(QVariantMap unreadAll READ unreadAll NOTIFY unreadAllChanged)
    Q_PROPERTY(QVariantMap unreadDetail READ unreadDetail NOTIFY unreadChanged)
    Q_PROPERTY(QString tokenStorage READ tokenStorage NOTIFY tokenStorageChanged)
    Q_PROPERTY(bool isAdmin READ isAdmin NOTIFY siteChanged)
    Q_PROPERTY(bool isModerator READ isModerator NOTIFY siteChanged)
    Q_PROPERTY(QVariantMap modCaps READ modCaps NOTIFY accountChanged)
    Q_PROPERTY(QStringList settingsKeys READ settingsKeys NOTIFY accountChanged)
    Q_PROPERTY(bool supportsTopics READ supportsTopics NOTIFY accountChanged)
    Q_PROPERTY(QVariantMap accountCaps READ accountCaps NOTIFY accountChanged)
    // bumped when a PieFed extra turns out to be missing on this server
    Q_PROPERTY(int pfRev READ pfRev NOTIFY pfRevChanged)

public:
    // background: only checkNotifications (no site or unread requests for the current account)
    explicit ApiClient(QObject *parent = 0, bool background = false);
    ~ApiClient();

    void setEngine(QJSEngine *engine) { m_engine = engine; }

    bool ready() const { return !m_backend.isNull(); }
    QString instance() const { return m_account.value(QStringLiteral("instance")).toString(); }
    QString currentBaseUrl() const { return ready() ? baseUrl(instance()) : QString(); }
    QString software() const { return m_account.value(QStringLiteral("software")).toString(); }
    QString softwareVersion() const { return m_account.value(QStringLiteral("version")).toString(); }
    QString apiLabel() const { return ready() ? m_backend->apiLabel() : QString(); }
    QString username() const { return m_account.value(QStringLiteral("username")).toString(); }
    bool loggedIn() const { return !m_account.value(QStringLiteral("token")).toString().isEmpty(); }
    int currentAccount() const { return m_current; }
    QVariantList accounts() const;
    QStringList postSorts() const { return ready() ? m_backend->postSorts() : QStringList(); }
    QStringList commentSorts() const { return ready() ? m_backend->commentSorts() : QStringList(); }
    QStringList communitySorts() const { return ready() ? m_backend->communitySorts() : QStringList(); }
    QStringList listingTypes() const { return ready() ? m_backend->listingTypes() : QStringList(); }
    QStringList communityListingTypes() const { return ready() ? m_backend->communityListingTypes() : QStringList(); }
    QStringList searchTypes() const { return ready() ? m_backend->searchTypes() : QStringList(); }
    QString defaultPostSort() const { return ready() ? m_backend->defaultPostSort() : QString(); }
    bool supportsTotp() const { return ready() ? m_backend->supportsTotp() : true; }
    QVariantMap site() const { return m_site; }
    int myPersonId() const { return m_site.value(QStringLiteral("personId")).toInt(); }
    int unread() const { return m_unread.value(QStringLiteral("total")).toInt(); }
    QVariantMap unreadDetail() const { return m_unread; }
    QVariantMap unreadAll() const;
    QString tokenStorage() const;     // "encrypted" | "locked" (an older version's logins, not unlocked yet)
    bool isAdmin() const { return loggedIn() && m_site.value(QStringLiteral("isAdmin")).toBool(); }
    bool isModerator() const { return isAdmin() || (loggedIn() && !m_site.value(QStringLiteral("moderates")).toList().isEmpty()); }
    QVariantMap modCaps() const { return ready() ? m_backend->modCaps() : QVariantMap(); }
    QStringList settingsKeys() const;
    bool supportsTopics() const { return ready() && !m_backend->listTopics().isNull(); }
    QVariantMap accountCaps() const;     // {password, totp}

    // ---- accounts ----
    // api: "" = auto (from nodeinfo version), "v3" or "v4" to force for Lemmy
    Q_INVOKABLE void detectInstance(const QString &instance, const QJSValue &cb);
    Q_INVOKABLE void addAccount(const QString &instance, const QString &user, const QString &password,
                                const QString &totp, const QString &api, const QJSValue &cb);
    Q_INVOKABLE void browseAnonymously(const QString &instance, const QString &api, const QJSValue &cb);
    Q_INVOKABLE void switchAccount(int index);
    // Each entry of accounts has "avatar": the last known picture, kept as a file on the
    // phone ("" = none). Looks up the ones of accounts not opened lately.
    Q_INVOKABLE void refreshAvatars();
    Q_INVOKABLE void removeAccount(int index);
    Q_INVOKABLE void moveAccount(int from, int to);
    Q_INVOKABLE void refreshSite();
    Q_INVOKABLE void unlockTokens(bool interactive = true);
    Q_INVOKABLE bool canModerate(int communityId) const;
    Q_INVOKABLE bool isMine(int personId) const { return loggedIn() && personId != 0 && personId == myPersonId(); }

    // ---- posts ----
    Q_INVOKABLE void getPosts(const QVariantMap &opts, const QJSValue &cb);
    Q_INVOKABLE void getPost(int postId, const QJSValue &cb);
    Q_INVOKABLE void createPost(const QVariantMap &post, const QJSValue &cb);
    Q_INVOKABLE void editPost(int postId, const QVariantMap &post, const QJSValue &cb);
    Q_INVOKABLE void deletePost(int postId, bool deleted, const QJSValue &cb);
    Q_INVOKABLE void votePost(int postId, int score, const QJSValue &cb);
    Q_INVOKABLE void savePost(int postId, bool save, const QJSValue &cb);
    Q_INVOKABLE void hidePost(int postId, bool hide, const QJSValue &cb);
    Q_INVOKABLE void markPostRead(int postId, bool read, const QJSValue &cb);
    Q_INVOKABLE void reportPost(int postId, const QString &reason, const QJSValue &cb);
    Q_INVOKABLE void lockPost(int postId, bool locked, const QString &reason, const QJSValue &cb);
    Q_INVOKABLE void featurePost(int postId, bool featured, const QJSValue &cb);
    Q_INVOKABLE void removePost(int postId, bool removed, const QString &reason, const QJSValue &cb);

    // ---- comments ----
    Q_INVOKABLE void getComments(int postId, const QString &sort, const QString &page, int parentId, const QJSValue &cb);
    Q_INVOKABLE void getComment(int commentId, const QJSValue &cb);
    Q_INVOKABLE void createComment(int postId, int parentId, const QString &text, const QJSValue &cb);
    Q_INVOKABLE void editComment(int commentId, const QString &text, const QJSValue &cb);
    Q_INVOKABLE void deleteComment(int commentId, bool deleted, const QJSValue &cb);
    Q_INVOKABLE void voteComment(int commentId, int score, const QJSValue &cb);
    Q_INVOKABLE void saveComment(int commentId, bool save, const QJSValue &cb);
    Q_INVOKABLE void reportComment(int commentId, const QString &reason, const QJSValue &cb);
    Q_INVOKABLE void removeComment(int commentId, bool removed, const QString &reason, const QJSValue &cb);

    // ---- communities ----
    Q_INVOKABLE void getCommunities(const QVariantMap &opts, const QJSValue &cb);
    Q_INVOKABLE void getCommunity(const QString &nameOrId, const QJSValue &cb);
    Q_INVOKABLE void followCommunity(int communityId, bool follow, const QJSValue &cb);
    Q_INVOKABLE void blockCommunity(int communityId, bool block, const QJSValue &cb);

    // ---- people ----
    Q_INVOKABLE void getPerson(const QString &nameOrId, const QJSValue &cb);
    Q_INVOKABLE void getPersonContent(const QString &nameOrId, const QString &page, bool saved, const QJSValue &cb);
    Q_INVOKABLE void blockPerson(int personId, bool block, const QJSValue &cb);

    // ---- inbox ----  kind: "reply" | "mention" | "message" | "activity" (PieFed)
    Q_INVOKABLE void getInbox(const QString &kind, const QString &page, bool unreadOnly, const QJSValue &cb);
    Q_INVOKABLE void markInboxRead(const QString &kind, int id, bool read, const QJSValue &cb);
    Q_INVOKABLE void markAllRead(const QJSValue &cb);

    // ---- extras by name (Backend::pfAction: PieFed's, plus Lemmy's mod / admin requests
    // and vote lists). cb(err, result): result is the JSON
    // answer, plus "post"/"comment" normalised when it holds a post_view/comment_view.
    // "not_supported" when the server software or this server's version lacks it.
    Q_INVOKABLE void pf(const QString &action, const QVariantMap &args, const QJSValue &cb);
    Q_INVOKABLE bool pfAvailable(const QString &action) const;
    int pfRev() const { return m_pfRev; }
    Q_INVOKABLE void sendMessage(int recipientId, const QString &text, const QJSValue &cb);
    Q_INVOKABLE void deleteMessage(int messageId, const QJSValue &cb);
    Q_INVOKABLE void refreshUnread();

    // ---- notifications on the phone (apiclient_notify.cpp) ----
    // Looks at every account with a login and emits notification() for what is new.
    // appActive: the current account is on screen, so its news is only remembered.
    Q_INVOKABLE void checkNotifications(bool appActive);
    void runNotifyCheck(bool appActive, const std::function<void()> &done);
    Q_INVOKABLE void setNotifyOptions(bool enabled, bool whenClosed, int minutes);
    Q_INVOKABLE bool switchToAccountKey(const QString &key);       // true: it wasn't the current one
    static bool notifyCheckDue();
    static QString backgroundMarker();

    // ---- moderation / admin ----  kind: "post" | "comment" (reports also "message")
    // expiresDays: 0 = permanent. Purge kind adds "person" | "community".
    Q_INVOKABLE void getReports(const QString &kind, const QString &page, bool unresolvedOnly, int communityId, const QJSValue &cb);
    Q_INVOKABLE void resolveReport(const QString &kind, int reportId, bool resolved, const QJSValue &cb);
    Q_INVOKABLE void getRegistrations(const QString &page, bool pendingOnly, const QJSValue &cb);
    Q_INVOKABLE void approveRegistration(int id, int personId, bool approve, const QString &reason, const QJSValue &cb);
    Q_INVOKABLE void banFromCommunity(int communityId, int personId, bool ban, bool removeData,
                                      const QString &reason, int expiresDays, const QJSValue &cb);
    Q_INVOKABLE void banFromSite(int personId, bool ban, bool removeData, const QString &reason,
                                 int expiresDays, const QJSValue &cb);
    Q_INVOKABLE void purge(const QString &kind, int id, const QString &reason, const QJSValue &cb);
    Q_INVOKABLE void getModlog(const QString &page, int communityId, int personId, const QJSValue &cb);

    // ---- PieFed topics and feeds ----
    Q_INVOKABLE void getTopics(const QJSValue &cb);        // PieFed topic tree
    Q_INVOKABLE void getFeeds(const QJSValue &cb);         // PieFed feeds (same shape)

    // ---- account settings on the server ----
    // Current values: site.settings, site.allLanguages, site.blocks.
    Q_INVOKABLE void saveAccountSettings(const QVariantMap &changes, const QJSValue &cb);
    Q_INVOKABLE void changePassword(const QString &oldPassword, const QString &newPassword, const QJSValue &cb);
    Q_INVOKABLE void totpGenerate(const QJSValue &cb);                 // -> otpauth:// URL
    Q_INVOKABLE void totpUpdate(const QString &token, bool enabled, const QJSValue &cb);
    Q_INVOKABLE void blockInstance(int instanceId, bool block, const QJSValue &cb);
    Q_INVOKABLE void setProfileImage(const QString &kind, const QString &filePath, const QJSValue &cb);
    Q_INVOKABLE void clearProfileImage(const QString &kind, const QJSValue &cb);

    // App settings backup: ~/Documents/Threadfish/threadfish-settings-*.json
    Q_INVOKABLE QString exportSettings(const QVariantMap &appSettings);
    Q_INVOKABLE QVariantMap importSettings(const QString &path);

    // ---- misc ----
    Q_INVOKABLE void search(const QString &q, const QString &type, const QString &page, int communityId, const QJSValue &cb);
    Q_INVOKABLE void resolveObject(const QString &q, const QJSValue &cb);
    Q_INVOKABLE void uploadImage(const QString &filePath, const QJSValue &cb);
    Q_INVOKABLE void saveImage(const QString &url, const QJSValue &cb);

    // Per-account local state (favorites, recent communities, …) in QSettings.
    Q_INVOKABLE QVariant accountValue(const QString &key, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE void setAccountValue(const QString &key, const QVariant &value);
    // Offline cache: last good result per key, as JSON on disk.
    Q_INVOKABLE void cachePut(const QString &key, const QVariant &value);
    Q_INVOKABLE QVariant cacheGet(const QString &key) const;

    static QString normaliseInstance(const QString &input);
    static QString baseUrl(const QString &instance);

signals:
    void softwareVersionChanged();        // the server reported a newer version than at login
    void accountChanged();
    void accountsChanged();
    void siteChanged();
    void unreadChanged();
    void unreadAllChanged();
    void notification(const QString &account, const QString &summary, const QString &body, const QString &target);
    void pfRevChanged();
    void authExpired();
    void tokenStorageChanged();

private:
    typedef std::function<void(const QString &, const QJsonObject &)> Handler;
    typedef std::function<QVariant(const QJsonObject &)> Converter;
    typedef std::function<void(const QString &, const QString &, const QString &)> DetectHandler;
    typedef QSharedPointer<Backend> BackendPtr;

    // Everything a request needs, captured at send time so an account switch
    // mid-flight can't route a reply through the wrong backend.
    struct Ctx {
        BackendPtr be;
        QString base;
        QString token;
        int generation;
        bool quiet = false;         // no authExpired() when the login is refused
    };
    static int activityOnly(const QVariantList &items);
    void keepAvatar(const QString &accountKey, const QString &url);
    struct NotifyRound;
    void notifyAccount(const QSharedPointer<NotifyRound> &r);
    void notifyFinish(const QSharedPointer<NotifyRound> &r);
    static QString accountKeyOf(const QVariantMap &account);
    Ctx current() const;

    void send(const ApiCall &call, const Handler &done);
    void sendWith(const Ctx &ctx, const ApiCall &call, const Handler &done);
    typedef std::function<QVariant(const Backend *, const QJsonObject &)> BeConverter;
    void run(const ApiCall &call, const QJSValue &cb, const BeConverter &conv);
    void getAbsolute(const QString &url, const std::function<void(const QString &, const QByteArray &)> &done);
    void detect(const QString &instance, const DetectHandler &done);
    void detectFallback(const QString &instance, const DetectHandler &done);
    QNetworkRequest makeRequest(const QUrl &url) const;

    void activate(const QVariantMap &account);
    void loadAccounts();
    void saveAccounts();
    void uploadFile(const UploadSpec &spec, const QString &filePath,
                    const std::function<void(const QString &, const QJsonObject &)> &done);
    void loadTokens(bool allowInteraction);
    void applyTokens();

    void reply(const QJSValue &cb, const QString &error, const QVariant &result = QVariant());
    bool guard(const QJSValue &cb);
    QVariantMap paged(const QVariantList &items, const QJsonObject &resp, const QString &page) const;
    static Backend *backendFor(const QVariantMap &account);

    QNetworkAccessManager *m_nam;
    bool m_background;
    QJSEngine *m_engine;
    BackendPtr m_backend;
    QVariantMap m_account;         // active account (or anonymous instance)
    QVariantList m_accounts;       // stored accounts
    int m_current;                 // index into m_accounts, -1 = anonymous
    QVariantMap m_site;
    QVariantMap m_unread;
    QSet<QString> m_pfMissing;       // PieFed extras this server answered 404/405 to
    int m_pfRev = 0;
    int m_generation;              // bumps on account switch; stale replies dropped
    QScopedPointer<TokenStore> m_store;
    QVariantMap m_tokens;          // accountKey -> token
    bool m_tokensLoaded;           // false while the store is locked
    bool m_tokensSaved;
    QTimer *m_tokenRetry;
};

#endif
