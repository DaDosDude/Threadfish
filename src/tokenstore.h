#ifndef THREADFISH_TOKENSTORE_H
#define THREADFISH_TOKENSTORE_H

#include <QByteArray>
#include <QString>
#include <QVariantMap>

// Where login tokens live: all accounts' tokens as one map
// { accountKey: token }.
//
// With HAVE_SAILFISH_SECRETS this is one Sailfish Secrets standalone
// device-lock secret, with FallbackTokenStore keeping tokens encrypted while
// Secrets is locked or unreachable. Without it (host tests, builds without
// the library) the map is encrypted into QSettings by
// EncryptedSettingsTokenStore. Tokens are never written in plain text.
class TokenStore
{
public:
    enum Outcome { Succeeded, NotFound, Locked, Failed };

    virtual ~TokenStore() {}
    virtual QString kind() const = 0;      // "secrets" | "encrypted"
    // allowInteraction: let the daemon show the system unlock prompt when the
    // collection is still locked after boot.
    // The whole map; Locked may still fill in tokens kept meanwhile.
    virtual Outcome load(QVariantMap *tokens, bool allowInteraction) = 0;
    // The whole map, replacing what is stored.
    virtual Outcome save(const QVariantMap &tokens) = 0;
    // Tokens to add while the whole map isn't readable (store locked): kept
    // safely and merged in by a later load.
    virtual Outcome savePending(const QVariantMap &additions);

    static TokenStore *create();
    // Tests: build stores with this instead (null = the normal store).
    static TokenStore *(*factory)();
};

// Fallback: tokens encrypted in QSettings ("tokensEnc").
//
// The 256-bit key lives in its own file (AppDataLocation/token.key, mode
// 0600), apart from the settings file: the settings file alone (copied,
// pasted into a bug report) does not reveal the tokens. It cannot protect
// against something running as the same user with both files, or a backup
// holding both; Sailfish Secrets is the stronger option where available.
// (Binding to /etc/machine-id was dropped: Sailjail doesn't expose it.)
//
// Construction (Qt 5.6 has no cipher API, only hashes/HMAC):
//   encKey = HMAC-SHA256(fileKey, "enc")
//   macKey = HMAC-SHA256(fileKey, "mac")
//   keystream block i = HMAC-SHA256(encKey, nonce || i)   (CTR mode, PRF)
//   blob = "TF1" || nonce(16) || ciphertext || HMAC-SHA256(macKey, "TF1" || nonce || ciphertext)
class EncryptedSettingsTokenStore : public TokenStore
{
public:
    // settingsKey: the QSettings value holding the encrypted map.
    explicit EncryptedSettingsTokenStore(const QString &keyPath = QString(),
                                         const QString &settingsKey = QStringLiteral("tokensEnc"));
    QString kind() const override { return QStringLiteral("encrypted"); }
    Outcome load(QVariantMap *tokens, bool allowInteraction) override;
    Outcome save(const QVariantMap &tokens) override;
    bool contains() const;
    void clear();

    // Exposed for tests.
    QByteArray encrypt(const QByteArray &plain) const;
    bool decrypt(const QByteArray &blob, QByteArray *plain) const;

private:
    bool ensureKeys();
    QString m_keyPath;
    QString m_settingsKey;
    QByteArray m_encKey, m_macKey;
    QByteArray m_oldEncKey, m_oldMacKey;    // machine-id keys of 0.8.5 and older (read only)
};

// The primary store (Sailfish Secrets) with an encrypted QSettings copy
// ("tokensPending") for whatever it can't take right now:
//   locked after boot: logins made meanwhile wait there (savePending) and
//     are merged in once it opens;
//   unreachable (no daemon, e.g. the emulator): the copy is the store, and
//     moves over when Secrets answers again.
// A copy saved from a session that had read Secrets replaces its content
// (account removals carry over); one saved without that ("partial") only
// adds or updates tokens.
class FallbackTokenStore : public TokenStore
{
public:
    // Takes ownership of both.
    FallbackTokenStore(TokenStore *primary, EncryptedSettingsTokenStore *pending);
    ~FallbackTokenStore();
    QString kind() const override;
    Outcome load(QVariantMap *tokens, bool allowInteraction) override;
    Outcome save(const QVariantMap &tokens) override;
    Outcome savePending(const QVariantMap &additions) override;

private:
    bool readPending(QVariantMap *tokens, bool *partial);
    Outcome writePending(const QVariantMap &tokens, bool partial);
    void clearPending();

    TokenStore *m_primary;
    EncryptedSettingsTokenStore *m_pending;
    bool m_primaryOk = false;       // the last call reached the primary store
    bool m_readPrimary = false;     // this session's map started from the primary's content
};

#endif
