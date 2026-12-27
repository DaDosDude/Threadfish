#include "logbuffer.h"
#include <QCoreApplication>
#include <QGuiApplication>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QScopedPointer>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QtPlugin>

#include <sailfishapp.h>

#include "apiclient.h"
#include "imagecache.h"
#include "markdown.h"
#include "phone.h"

// WebP / TIFF decoders built into the app (src/webpplugin.cpp, src/tiffplugin.cpp)
Q_IMPORT_PLUGIN(WebpPlugin)
Q_IMPORT_PLUGIN(TiffPlugin)

static void setUp(QCoreApplication *app)
{
    app->setOrganizationName(QStringLiteral("org.threadfish"));
    app->setApplicationName(QStringLiteral("harbour-threadfish"));
    app->setApplicationVersion(QStringLiteral(APP_VERSION));

    // Sailjail only lets the app into ~/.config/<org>/<app>/, but QSettings'
    // default file is ~/.config/<org>/<app>.conf, next to that directory, so
    // inside the sandbox nothing (accounts included) would survive a restart.
    // Put it inside, and bring over a file from an unsandboxed run.
    {
        const QString cfg = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
        const QString dir = cfg + QStringLiteral("/org.threadfish/harbour-threadfish");
        QDir().mkpath(dir);
        QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope, dir);
        const QString oldFile = cfg + QStringLiteral("/org.threadfish/harbour-threadfish.conf");
        const QString newFile = QSettings().fileName();
        if (!QFile::exists(newFile) && QFile::exists(oldFile)) {
            QDir().mkpath(QFileInfo(newFile).absolutePath());
            QFile::copy(oldFile, newFile);
        }
    }
}

// THREADFISH_CHECK=1: look for new notifications without a window and end
// (systemd/harbour-threadfish-check.service, opt-in). Not an argument: Sailjail only
// starts the exact command line of the .desktop file.
static int backgroundCheck(int &argc, char **argv)
{
    QCoreApplication app(argc, argv);
    setUp(&app);
    if (!QFile::exists(ApiClient::backgroundMarker()) || !ApiClient::notifyCheckDue())
        return 0;
    ApiClient api(0, true);
    Phone phone;
    QObject::connect(&api, &ApiClient::notification, &phone, &Phone::publish);
    QTimer::singleShot(60000, &app, SLOT(quit()));
    QTimer::singleShot(0, &app, [&api, &app]() { api.runNotifyCheck(false, [&app]() { app.quit(); }); });
    return app.exec();
}

int main(int argc, char *argv[])
{
    if (qEnvironmentVariableIsSet("THREADFISH_CHECK"))
        return backgroundCheck(argc, argv);
    LogBuffer::install();           // the recent log for "Copy log" (About), in memory only

    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    setUp(app.data());
    Phone phone;
    phone.listen();

    QScopedPointer<QQuickView> view(SailfishApp::createView());
    ImageCache imageCache;
    view->engine()->setNetworkAccessManagerFactory(&imageCache);
    ApiClient api;
    api.setEngine(view->engine());
    Emoji::setDir(SailfishApp::pathTo(QStringLiteral("emoji")).toLocalFile());
    Markdown markdown;
    QObject::connect(&api, &ApiClient::notification, &phone, &Phone::publish);

    view->rootContext()->setContextProperty(QStringLiteral("api"), &api);
    view->rootContext()->setContextProperty(QStringLiteral("markdown"), &markdown);
    view->rootContext()->setContextProperty(QStringLiteral("phone"), &phone);
    view->rootContext()->setContextProperty(QStringLiteral("imageCache"), &imageCache);
    view->rootContext()->setContextProperty(QStringLiteral("appVersion"), QStringLiteral(APP_VERSION));
    static LogBuffer log;
    view->rootContext()->setContextProperty(QStringLiteral("Log"), &log);
    view->setSource(SailfishApp::pathToMainQml());
    // Pages are created by Silica's PageStack, outside main.qml's id scope,
    // so expose the window explicitly.
    view->rootContext()->setContextProperty(QStringLiteral("app"), view->rootObject());
    view->show();
    return app->exec();
}
