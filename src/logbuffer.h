#ifndef LOGBUFFER_H
#define LOGBUFFER_H

#include <QObject>
#include <QString>
#include <QStringList>

// Threadfish's own recent log (the last lines of qDebug/qWarning/QML console output), in memory only, for
// "Copy log" on the About page: under Sailjail people can't easily get the app's output for a bug report.
// Every message still goes on to the normal output. Secrets are scrubbed when the text is taken (scrub()):
// login tokens, passwords, and query strings; server names stay (they help to understand a problem).
class LogBuffer : public QObject
{
    Q_OBJECT
public:
    explicit LogBuffer(QObject *parent = nullptr);
    // Starts keeping the log (once, before the QML engine)
    static void install();
    // The kept lines, scrubbed, oldest first; header: a first line such as "Threadfish 0.8.12"
    Q_INVOKABLE QString text(const QString &header = QString()) const;
    // Text with secrets removed (also used by the tests)
    Q_INVOKABLE static QString scrub(const QString &line);
};

#endif
