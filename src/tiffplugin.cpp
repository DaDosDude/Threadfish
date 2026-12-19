// TIFF decoder built into the app as a static Qt image plugin, using the
// system libtiff (Sailfish ships no Qt plugin for it).
// Registered with Q_IMPORT_PLUGIN(TiffPlugin) in main.cpp.
#define QT_STATICPLUGIN
#include <QImageIOHandler>
#include <QImageIOPlugin>
#include <QImage>
#include <QIODevice>
#include <QBuffer>
#include <QByteArray>
#include <QSize>
#include <QVariant>
#include <QtPlugin>

#include <tiffio.h>

static bool isTiff(const QByteArray &h)
{
    return h.size() >= 4 && (h.startsWith(QByteArray("II*\0", 4)) || h.startsWith(QByteArray("MM\0*", 4)));
}

static tsize_t tRead(thandle_t h, tdata_t buf, tsize_t n) { return static_cast<QIODevice *>(h)->read(static_cast<char *>(buf), n); }
static tsize_t tWrite(thandle_t, tdata_t, tsize_t) { return 0; }
static toff_t tSeek(thandle_t h, toff_t off, int whence)
{
    QIODevice *d = static_cast<QIODevice *>(h);
    qint64 base = whence == SEEK_CUR ? d->pos() : whence == SEEK_END ? d->size() : 0;
    if (!d->seek(base + qint64(off)))
        return toff_t(-1);
    return toff_t(d->pos());
}
static int tClose(thandle_t) { return 0; }
static toff_t tSize(thandle_t h) { return toff_t(static_cast<QIODevice *>(h)->size()); }
static int tMap(thandle_t, tdata_t *, toff_t *) { return 0; }
static void tUnmap(thandle_t, tdata_t, toff_t) {}

class TiffHandler : public QImageIOHandler
{
public:
    ~TiffHandler() { if (m_tif) TIFFClose(m_tif); }

    bool canRead() const override
    {
        if (m_done || !device()) return false;
        if (m_tif || isTiff(device()->peek(4))) { setFormat("tiff"); return true; }
        return false;
    }
    bool read(QImage *image) override
    {
        if (m_done || !open())
            return false;
        m_done = true;
        bool ok = false;
        QImage out(int(m_w), int(m_h), QImage::Format_RGBA8888_Premultiplied);
        // RGBA bytes in memory (R first), associated alpha
        if (!out.isNull() && TIFFReadRGBAImageOriented(m_tif, m_w, m_h, reinterpret_cast<uint32_t *>(out.bits()), ORIENTATION_TOPLEFT, 0)) {
            *image = out;
            ok = true;
        }
        TIFFClose(m_tif);
        m_tif = nullptr;
        return ok;
    }
    bool supportsOption(ImageOption o) const override { return o == Size; }
    QVariant option(ImageOption o) const override
    {
        if (o == Size && const_cast<TiffHandler *>(this)->open())
            return QSize(int(m_w), int(m_h));
        return QVariant();
    }

private:
    bool open()
    {
        if (m_tif) return true;
        if (m_opened || !device()) return false;
        m_opened = true;
        // libtiff seeks around the file: work on an in-memory copy
        m_buf.setData(device()->readAll());
        if (!m_buf.open(QIODevice::ReadOnly))
            return false;
        TIFFSetErrorHandler(nullptr);
        TIFFSetWarningHandler(nullptr);
        m_tif = TIFFClientOpen("qiodevice", "rm", &m_buf, tRead, tWrite, tSeek, tClose, tSize, tMap, tUnmap);
        if (!m_tif)
            return false;
        TIFFGetField(m_tif, TIFFTAG_IMAGEWIDTH, &m_w);
        TIFFGetField(m_tif, TIFFTAG_IMAGELENGTH, &m_h);
        if (m_w == 0 || m_h == 0 || m_w >= 32768 || m_h >= 32768) {
            TIFFClose(m_tif);
            m_tif = nullptr;
            return false;
        }
        return true;
    }

    bool m_done = false, m_opened = false;
    QBuffer m_buf;
    TIFF *m_tif = nullptr;
    uint32_t m_w = 0, m_h = 0;
};

class TiffPlugin : public QImageIOPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QImageIOHandlerFactoryInterface" FILE "tiffplugin.json")
public:
    Capabilities capabilities(QIODevice *dev, const QByteArray &fmt) const override
    {
        if (fmt == "tiff" || fmt == "tif") return CanRead;
        if (!fmt.isEmpty() || !dev) return Capabilities();
        return dev->isReadable() && isTiff(dev->peek(4)) ? Capabilities(CanRead) : Capabilities();
    }
    QImageIOHandler *create(QIODevice *dev, const QByteArray &fmt) const override
    {
        TiffHandler *h = new TiffHandler;
        h->setDevice(dev);
        h->setFormat(fmt.isEmpty() ? QByteArray("tiff") : fmt);
        return h;
    }
};

#include "tiffplugin.moc"
