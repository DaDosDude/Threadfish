#ifndef THREADFISH_TOKENSTORE_H
#define THREADFISH_TOKENSTORE_H

#include <QByteArray>
#include <QString>
#include <QVariantMap>

// Where login tokens live: all accounts' tokens as one map
// { accountKey: token }.
//
// They are kept encrypted in the app's own settings (OwnTokenStore around
// EncryptedSettingsTokenStore), never in plain text. Up to 0.8.8 they were in
// Sailfish Secrets; that locks after every restart until the security code is
// entered, so people looked logged out and the background check had no logins.
// What is still there is moved over, with HAVE_SAILFISH_SECRETS.
class TokenStore
{
public:
    enum Outcome { Succeeded, NotFound, Locked, Failed };

    virtual ~TokenStore() {}
    virtual QString kind() const = 0;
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

// Tokens encrypted in QSettings ("tokensEnc").
//
// The 256-bit key lives in its own file (AppDataLocation/token.key, mode
// 0600), apart from the settings file: the settings file alone (copied,
// pasted into a bug report) does not reveal the tokens. It cannot protect
// against something running as the same user with both files, or a backup
// holding both.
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

// Where the logins are now: the encrypted copy in the app's settings. Also empties
// the places older versions used, in this order of trust:
//   "tokensPending": logins parked while Secrets was locked or unreachable;
//   Sailfish Secrets: read once. Still locked: load() says Locked (with what is
//     known), the app offers to unlock, and the next load moves the rest.
// The old place is only cleared after the new copy has been written.
class OwnTokenStore : public TokenStore
{
public:
    // Takes ownership of secrets (may be null: nothing to move).
    explicit OwnTokenStore(TokenStore *secrets);
    ~OwnTokenStore();
    QString kind() const override { return QStringLiteral("encrypted"); }
    Outcome load(QVariantMap *tokens, bool allowInteraction) override;
    Outcome save(const QVariantMap &tokens) override;           // the whole map: nothing left to move
    Outcome savePending(const QVariantMap &additions) override;

private:
    TokenStore *m_secrets;
    EncryptedSettingsTokenStore m_own, m_parked;
    bool m_unreachable = false;     // Secrets didn't answer: it may still hold logins
};

#endif
