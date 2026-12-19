#include "phone.h"

#include <QBuffer>
#include <QDataStream>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDebug>
#include <QStringList>
#include <QVariantMap>

static const char kService[] = "org.threadfish.harbour-threadfish";
static const char kPath[] = "/org/threadfish/app";
static const char kInterface[] = "org.threadfish.app";

void Phone::listen()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    new PhoneAdaptor(this);
    if (!bus.registerObject(QString::fromLatin1(kPath), this, QDBusConnection::ExportAdaptors)
            || !bus.registerService(QString::fromLatin1(kService)))
        qWarning() << "Threadfish: taps on notifications won't open the app:" << bus.lastError().message();
}

void Phone::open(const QString &account, const QString &target)
{
    m_pending = account + QLatin1Char('\n') + target;
    emit opened();
}

QString Phone::takePending()
{
    const QString p = m_pending;
    m_pending.clear();
    return p;
}

// Arguments of a remote action, the way Nemo's notification library writes them.
static QString encoded(const QVariant &v)
{
    QByteArray data;
    QDataStream stream(&data, QIODevice::WriteOnly);
    stream << v;
    return QString::fromLatin1(data.toBase64());
}

void Phone::publish(const QString &account, const QString &summary, const QString &body, const QString &target)
{
    QVariantMap hints;
    hints.insert(QStringLiteral("category"), QStringLiteral("x-nemo.social.im"));
    hints.insert(QStringLiteral("desktop-entry"), QStringLiteral("harbour-threadfish"));
    hints.insert(QStringLiteral("x-nemo-preview-summary"), summary);
    hints.insert(QStringLiteral("x-nemo-preview-body"), body);
    hints.insert(QStringLiteral("x-nemo-remote-action-default"),
                 (QStringList() << QString::fromLatin1(kService) << QString::fromLatin1(kPath) << QString::fromLatin1(kInterface)
                                << QStringLiteral("open") << encoded(account) << encoded(target)).join(QLatin1Char(' ')));
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
                                                    QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
    m << QStringLiteral("Threadfish") << 0u << QStringLiteral("harbour-threadfish") << summary << body
      << (QStringList() << QStringLiteral("default") << QString()) << hints << -1;
    // Waits for the answer: the background check ends right after its last one.
    const QDBusMessage answer = QDBusConnection::sessionBus().call(m, QDBus::Block, 3000);
    if (answer.type() == QDBusMessage::ErrorMessage)
        qWarning() << "Threadfish: notification not shown:" << answer.errorMessage();
}
