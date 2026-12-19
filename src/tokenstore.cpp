#include "tokenstore.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMessageAuthenticationCode>
#include <QSettings>
#include <QStandardPaths>

static QByteArray hmac(const QByteArray &key, const QByteArray &data)
{
    return QMessageAuthenticationCode::hash(data, key, QCryptographicHash::Sha256);
}

static QByteArray randomBytes(int n)
{
    QFile f(QStringLiteral("/dev/urandom"));
    if (f.open(QIODevice::ReadOnly)) {
        const QByteArray b = f.read(n);
        if (b.size() == n)
            return b;
    }
    return QByteArray();
}

// Constant-time comparison for the MAC.
static bool sameBytes(const QByteArray &a, const QByteArray &b)
{
    if (a.size() != b.size())
        return false;
    unsigned char d = 0;
    for (int i = 0; i < a.size(); ++i)
        d |= static_cast<unsigned char>(a.at(i) ^ b.at(i));
    return d == 0;
}

static const char kMagic[] = "TF1";
static const int kNonce = 16;
static const int kMac = 32;

TokenStore *(*TokenStore::factory)() = nullptr;

TokenStore::Outcome TokenStore::savePending(const QVariantMap &additions)
{
    QVariantMap all;
    const Outcome o = load(&all, false);
    if (o != Succeeded && o != NotFound)
        return o;
    for (auto it = additions.constBegin(); it != additions.constEnd(); ++it)
        all.insert(it.key(), it.value());
    return save(all);
}

EncryptedSettingsTokenStore::EncryptedSettingsTokenStore(const QString &keyPath, const QString &settingsKey)
    : m_keyPath(keyPath.isEmpty()
                ? QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/token.key")
                : keyPath)
    , m_settingsKey(settingsKey)
{
}

bool EncryptedSettingsTokenStore::contains() const
{
    return QSettings().contains(m_settingsKey);
}

void EncryptedSettingsTokenStore::clear()
{
    QSettings s;
    s.remove(m_settingsKey);
    s.sync();
}

bool EncryptedSettingsTokenStore::ensureKeys()
{
    if (!m_encKey.isEmpty())
        return true;
    QFile f(m_keyPath);
    QByteArray fileKey;
    if (f.open(QIODevice::ReadOnly)) {
        fileKey = f.readAll();
        f.close();
    }
    if (fileKey.size() != 32) {
        fileKey = randomBytes(32);
        if (fileKey.size() != 32)
            return false;
        QDir().mkpath(QFileInfo(m_keyPath).absolutePath());
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return false;
        f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        f.write(fileKey);
        f.close();
    }
    // Keys come from the key file alone. Up to 0.8.5 they also mixed in
    // /etc/machine-id, but Sailjail doesn't expose that file, so in the
    // sandbox it was always empty; blobs written outside the sandbox with
    // the real id are still read (m_oldEncKey).
    m_encKey = hmac(fileKey, QByteArray("enc"));
    m_macKey = hmac(fileKey, QByteArray("mac"));
    QFile mid(QStringLiteral("/etc/machine-id"));
    if (mid.open(QIODevice::ReadOnly)) {
        const QByteArray machine = mid.readAll().trimmed();
        if (!machine.isEmpty()) {
            m_oldEncKey = hmac(fileKey, QByteArray("enc") + machine);
            m_oldMacKey = hmac(fileKey, QByteArray("mac") + machine);
        }
    }
    return true;
}

static QByteArray keystream(const QByteArray &key, const QByteArray &nonce, int len)
{
    QByteArray out;
    for (quint32 i = 0; out.size() < len; ++i) {
        QByteArray ctr(4, 0);
        ctr[0] = char(i >> 24); ctr[1] = char(i >> 16); ctr[2] = char(i >> 8); ctr[3] = char(i);
        out += hmac(key, nonce + ctr);
    }
    return out.left(len);
}

QByteArray EncryptedSettingsTokenStore::encrypt(const QByteArray &plain) const
{
    const QByteArray nonce = randomBytes(kNonce);
    if (nonce.size() != kNonce || m_encKey.isEmpty())
        return QByteArray();
    const QByteArray ks = keystream(m_encKey, nonce, plain.size());
    QByteArray ct(plain.size(), 0);
    for (int i = 0; i < plain.size(); ++i)
        ct[i] = plain.at(i) ^ ks.at(i);
    const QByteArray head = QByteArray(kMagic) + nonce + ct;
    return head + hmac(m_macKey, head);
}

bool EncryptedSettingsTokenStore::decrypt(const QByteArray &blob, QByteArray *plain) const
{
    const int magic = int(sizeof(kMagic)) - 1;
    if (m_encKey.isEmpty() || blob.size() < magic + kNonce + kMac || !blob.startsWith(kMagic))
        return false;
    const QByteArray head = blob.left(blob.size() - kMac);
    QByteArray encKey = m_encKey;
    if (!sameBytes(hmac(m_macKey, head), blob.right(kMac))) {
        if (m_oldMacKey.isEmpty() || !sameBytes(hmac(m_oldMacKey, head), blob.right(kMac)))
            return false;
        encKey = m_oldEncKey;       // written by 0.8.5 or older outside the sandbox
    }
    const QByteArray nonce = head.mid(magic, kNonce);
    const QByteArray ct = head.mid(magic + kNonce);
    const QByteArray ks = keystream(encKey, nonce, ct.size());
    QByteArray pt(ct.size(), 0);
    for (int i = 0; i < ct.size(); ++i)
        pt[i] = ct.at(i) ^ ks.at(i);
    *plain = pt;
    return true;
}

TokenStore::Outcome EncryptedSettingsTokenStore::load(QVariantMap *tokens, bool)
{
    QSettings s;
    if (!ensureKeys())
        return Failed;
    if (s.contains(m_settingsKey)) {
        QByteArray pt;
        if (!decrypt(QByteArray::fromBase64(s.value(m_settingsKey).toByteArray()), &pt))
            return NotFound;        // other device / lost key: accounts need a new login
        *tokens = QJsonDocument::fromJson(pt).object().toVariantMap();
        return Succeeded;
    }
    // 0.4-0.6 kept a plain "tokens" map here; move it over.
    if (m_settingsKey == QLatin1String("tokensEnc") && s.contains(QStringLiteral("tokens"))) {
        *tokens = s.value(QStringLiteral("tokens")).toMap();
        if (save(*tokens) == Succeeded)
            s.remove(QStringLiteral("tokens"));
        return Succeeded;
    }
    return NotFound;
}

TokenStore::Outcome EncryptedSettingsTokenStore::save(const QVariantMap &tokens)
{
    if (!ensureKeys())
        return Failed;
    const QByteArray blob = encrypt(QJsonDocument(QJsonObject::fromVariantMap(tokens)).toJson(QJsonDocument::Compact));
    if (blob.isEmpty())
        return Failed;
    QSettings s;
    s.setValue(m_settingsKey, QString::fromLatin1(blob.toBase64()));
    if (m_settingsKey == QLatin1String("tokensEnc"))
        s.remove(QStringLiteral("tokens"));
    s.sync();
    return s.status() == QSettings::NoError ? Succeeded : Failed;
}

// ---------------------------------------------------------------------------
static const char kParkedPartial[] = "tokensPendingPartial";   // written by 0.8.8 and older
static const char kMoved[] = "tokensMoved";                    // Secrets has nothing we still need
static const char kOldCopy[] = "tokensOldCopy";                // but couldn't be emptied yet

OwnTokenStore::OwnTokenStore(TokenStore *secrets)
    : m_secrets(secrets), m_parked(QString(), QStringLiteral("tokensPending"))
{
}

OwnTokenStore::~OwnTokenStore()
{
    delete m_secrets;
}

TokenStore::Outcome OwnTokenStore::load(QVariantMap *tokens, bool allowInteraction)
{
    QVariantMap own;
    if (m_own.load(&own, false) == Failed)
        return Failed;
    QSettings s;
    bool changed = false, moved = !m_secrets || s.value(QLatin1String(kMoved), false).toBool(), emptySecrets = false;
    Outcome result = Succeeded;

    if (m_parked.contains()) {
        QVariantMap parked;
        if (m_parked.load(&parked, false) == Succeeded) {
            // Not partial: the whole map of a session that had read Secrets too.
            if (!s.value(QLatin1String(kParkedPartial), true).toBool()) {
                own = parked;
                moved = true;
            }
            for (auto it = parked.constBegin(); it != parked.constEnd(); ++it)
                own.insert(it.key(), it.value());
        }
        changed = true;
    }
    m_unreachable = false;
    if (!moved) {
        QVariantMap old;
        const Outcome o = m_secrets->load(&old, allowInteraction);
        if (o == Succeeded || o == NotFound) {
            for (auto it = old.constBegin(); it != old.constEnd(); ++it)
                if (!own.contains(it.key()))            // a later login wins
                    own.insert(it.key(), it.value());
            moved = changed = true;
            emptySecrets = o == Succeeded;
        } else if (o == Locked) {
            result = Locked;
        } else {
            m_unreachable = true;                       // asked again at the next start
        }
    }
    if (changed && m_own.save(own) == Succeeded) {
        m_parked.clear();
        s.remove(QLatin1String(kParkedPartial));
        if (moved)
            s.setValue(QLatin1String(kMoved), true);
        if (emptySecrets)
            s.setValue(QLatin1String(kOldCopy), true);
        s.sync();
    }
    if (m_secrets && s.value(QLatin1String(kOldCopy), false).toBool()
            && m_secrets->save(QVariantMap()) == Succeeded)
        s.remove(QLatin1String(kOldCopy));
    *tokens = own;
    return result == Locked ? Locked : own.isEmpty() ? NotFound : Succeeded;
}

TokenStore::Outcome OwnTokenStore::save(const QVariantMap &tokens)
{
    const Outcome o = m_own.save(tokens);
    if (o != Succeeded)
        return o;
    m_parked.clear();
    QSettings s;
    s.remove(QLatin1String(kParkedPartial));
    if (m_secrets && !m_unreachable && !s.value(QLatin1String(kMoved), false).toBool()) {
        s.setValue(QLatin1String(kMoved), true);
        s.setValue(QLatin1String(kOldCopy), true);      // it was locked: emptied when it opens
    }
    s.sync();
    return Succeeded;
}

TokenStore::Outcome OwnTokenStore::savePending(const QVariantMap &additions)
{
    QVariantMap own;
    if (m_own.load(&own, false) == Failed)
        return Failed;
    for (auto it = additions.constBegin(); it != additions.constEnd(); ++it)
        own.insert(it.key(), it.value());
    return m_own.save(own);
}

#ifdef HAVE_SAILFISH_SECRETS
// Only read and emptied now (OwnTokenStore). Patterned on harbour-readeck's SecretsCredentialStore, which documents the
// device findings: StandaloneDeviceLockSecret needs explicit plugin names;
// a secret cannot be overwritten, only deleted and stored again; right after
// boot the collection reports Locked/Busy for a while.
#include <QJsonDocument>
#include <QJsonObject>
#include <QDebug>
#include <QScopedPointer>

#include <Secrets/secretmanager.h>
#include <Secrets/secret.h>
#include <Secrets/storesecretrequest.h>
#include <Secrets/storedsecretrequest.h>
#include <Secrets/deletesecretrequest.h>
#include <Secrets/result.h>

namespace {
using namespace Sailfish::Secrets;

const QString kSecretName = QStringLiteral("harbour-threadfish-tokens");
const QString kStoragePlugin = QStringLiteral("org.sailfishos.secrets.plugin.storage.sqlite");
const QString kEncryptionPlugin = QStringLiteral("org.sailfishos.secrets.plugin.encryption.openssl");

Secret::Identifier ident()
{
    return Secret::Identifier(kSecretName, QString(), kStoragePlugin);
}

bool notFound(Result::ErrorCode c)
{
    return c == Result::InvalidSecretError || c == Result::InvalidSecretIdentifierError;
}

bool locked(Result::ErrorCode c)
{
    return c == Result::CollectionIsLockedError || c == Result::CollectionIsBusyError;
}

void logResult(const char *op, const Result &r)
{
    if (r.code() != Result::Succeeded)
        qWarning() << "TokenStore:" << op << "code" << int(r.errorCode()) << r.errorMessage();
}

class SecretsTokenStore : public TokenStore
{
public:
    SecretsTokenStore() : m_manager(new SecretManager) {}
    QString kind() const override { return QStringLiteral("secrets"); }

    Outcome load(QVariantMap *tokens, bool allowInteraction) override
    {
        StoredSecretRequest req;
        req.setManager(m_manager.data());
        req.setIdentifier(ident());
        req.setUserInteractionMode(allowInteraction ? SecretManager::SystemInteraction
                                                    : SecretManager::PreventInteraction);
        req.startRequest();
        req.waitForFinished();
        logResult("load", req.result());
        if (req.result().code() == Result::Succeeded) {
            *tokens = QJsonDocument::fromJson(req.secret().data()).object().toVariantMap();
            return Succeeded;
        }
        if (notFound(req.result().errorCode()))
            return NotFound;
        return locked(req.result().errorCode()) ? Locked : Failed;
    }

    Outcome save(const QVariantMap &tokens) override
    {
        const Outcome rm = remove();
        if (rm != Succeeded)
            return rm;
        if (tokens.isEmpty())
            return Succeeded;
        Secret secret(ident());
        secret.setData(QJsonDocument(QJsonObject::fromVariantMap(tokens)).toJson(QJsonDocument::Compact));
        StoreSecretRequest req;
        req.setManager(m_manager.data());
        req.setSecretStorageType(StoreSecretRequest::StandaloneDeviceLockSecret);
        req.setEncryptionPluginName(kEncryptionPlugin);
        req.setUserInteractionMode(SecretManager::PreventInteraction);
        req.setDeviceLockUnlockSemantic(SecretManager::DeviceLockKeepUnlocked);
        req.setSecret(secret);
        req.startRequest();
        req.waitForFinished();
        logResult("store", req.result());
        if (req.result().code() == Result::Succeeded)
            return Succeeded;
        return locked(req.result().errorCode()) ? Locked : Failed;
    }

private:
    Outcome remove()
    {
        DeleteSecretRequest req;
        req.setManager(m_manager.data());
        req.setIdentifier(ident());
        req.setUserInteractionMode(SecretManager::PreventInteraction);
        req.startRequest();
        req.waitForFinished();
        if (req.result().code() == Result::Succeeded || notFound(req.result().errorCode()))
            return Succeeded;
        logResult("remove", req.result());
        return locked(req.result().errorCode()) ? Locked : Failed;
    }

    QScopedPointer<SecretManager> m_manager;
};
}

TokenStore *TokenStore::create()
{
    if (factory)
        return factory();
    return new OwnTokenStore(new SecretsTokenStore);
}
#else
TokenStore *TokenStore::create()
{
    if (factory)
        return factory();
    return new OwnTokenStore(nullptr);
}
#endif
