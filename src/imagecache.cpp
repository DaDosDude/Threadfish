#include "imagecache.h"

#include <QDir>
#include <QDirIterator>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkRequest>
#include <QSettings>
#include <QStandardPaths>

namespace {
class CachingNam : public QNetworkAccessManager
{
public:
    explicit CachingNam(QObject *parent) : QNetworkAccessManager(parent) {}

protected:
    QNetworkReply *createRequest(Operation op, const QNetworkRequest &request, QIODevice *data) override
    {
        QNetworkRequest req(request);
        if (op == GetOperation) {
            // A picture once loaded comes from the disk cache, without asking the server
            // again: pictures in posts don't change at the same address, and many servers
            // send no lifetime, so the default (PreferNetwork) fetched them again when a
            // post opened right after the feed had shown them.
            req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);
            req.setAttribute(QNetworkRequest::FollowRedirectsAttribute, true);
            req.setRawHeader("User-Agent", "Threadfish/" APP_VERSION " (Sailfish OS)");
        }
        return QNetworkAccessManager::createRequest(op, req, data);
    }
};
}

ImageCache::ImageCache(QObject *parent)
    : QObject(parent)
    , m_maxMB(QSettings().value(QStringLiteral("imageCacheMB"), 250).toInt())
{
}

QString ImageCache::directory()
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/images");
}

// Called by the QML engine from loader threads; one cache object per
// manager, all on the same directory.
QNetworkAccessManager *ImageCache::create(QObject *parent)
{
    QNetworkAccessManager *nam = new CachingNam(parent);
    const int mb = m_maxMB.load();
    if (mb > 0) {
        QNetworkDiskCache *cache = new QNetworkDiskCache(nam);
        cache->setCacheDirectory(directory());
        cache->setMaximumCacheSize(qint64(mb) * 1024 * 1024);
        nam->setCache(cache);
    }
    return nam;
}

void ImageCache::setMaxMB(int mb)
{
    if (mb == m_maxMB.load())
        return;
    m_maxMB.store(mb);
    QSettings().setValue(QStringLiteral("imageCacheMB"), mb);
    emit maxMBChanged();
}

double ImageCache::sizeMB() const
{
    qint64 total = 0;
    QDirIterator it(directory(), QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        total += it.fileInfo().size();
    }
    return double(total) / (1024.0 * 1024.0);
}

void ImageCache::clear()
{
    QDir(directory()).removeRecursively();
    emit cleared();
}
