#ifndef THREADFISH_IMAGECACHE_H
#define THREADFISH_IMAGECACHE_H

#include <QAtomicInt>
#include <QObject>
#include <QQmlNetworkAccessManagerFactory>

// Network access for QML (images, video posters): a disk cache under
// ~/.cache/org.threadfish/harbour-threadfish/images, preferring cached
// copies, so feeds scroll back without refetching. Exposed to QML as
// "imageCache" for the size setting and "Clear cache".
class ImageCache : public QObject, public QQmlNetworkAccessManagerFactory
{
    Q_OBJECT
    Q_PROPERTY(int maxMB READ maxMB WRITE setMaxMB NOTIFY maxMBChanged)
public:
    explicit ImageCache(QObject *parent = 0);

    QNetworkAccessManager *create(QObject *parent) override;

    int maxMB() const { return m_maxMB.load(); }
    void setMaxMB(int mb);

    Q_INVOKABLE double sizeMB() const;
    Q_INVOKABLE void clear();

    static QString directory();

signals:
    void maxMBChanged();
    void cleared();

private:
    QAtomicInt m_maxMB;
};

#endif
