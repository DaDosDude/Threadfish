#ifndef THREADFISH_PHONE_H
#define THREADFISH_PHONE_H

#include <QDBusAbstractAdaptor>
#include <QObject>
#include <QString>

// Notifications on the phone, and taps on them. Not part of the host tests.
//
// A tap is a D-Bus call to open(account, target) on org.threadfish.harbour-threadfish
// (OrganizationName.ApplicationName, the name Sailjail lets the app own). When the app
// isn't running, D-Bus starts it through ExecDBus in the .desktop file.
class Phone : public QObject
{
    Q_OBJECT
public:
    explicit Phone(QObject *parent = 0) : QObject(parent) {}
    void listen();                  // take the bus name (the app, not the background check)
    void open(const QString &account, const QString &target);
    // QML asks for a tap that came in before it was ready: "account\ntarget" or ""
    Q_INVOKABLE QString takePending();

public slots:
    void publish(const QString &account, const QString &summary, const QString &body, const QString &target);

signals:
    void opened();

private:
    QString m_pending;
};

class PhoneAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.threadfish.app")
public:
    explicit PhoneAdaptor(Phone *phone) : QDBusAbstractAdaptor(phone), m_phone(phone) {}

public slots:
    void open(const QString &account, const QString &target) { m_phone->open(account, target); }

private:
    Phone *m_phone;
};

#endif
