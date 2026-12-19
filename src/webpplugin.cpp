// WebP decoder (still and animated) built into the app as a static Qt image
// plugin, using the system libwebp + libwebpdemux. Sailfish ships the
// library but no Qt plugin for it, and Lemmy's pict-rs stores uploads as WebP.
// Registered with Q_IMPORT_PLUGIN(WebpPlugin) in main.cpp.
// AVIF / HEIC / JPEG XL have no decoder on the device; images on Lemmy's
// pict-rs are converted server side instead (Utils.js decodable()).
#define QT_STATICPLUGIN
#include <QImageIOHandler>
#include <QImageIOPlugin>
#include <QImage>
#include <QIODevice>
#include <QByteArray>
#include <QSize>
#include <QVariant>
#include <QtPlugin>

#include <webp/decode.h>
#include <webp/demux.h>

static bool isWebp(const QByteArray &h)
{
    return h.size() >= 12 && h.startsWith("RIFF") && h.mid(8, 4) == "WEBP";
}

class WebpHandler : public QImageIOHandler
{
public:
    ~WebpHandler() { if (m_dec) WebPAnimDecoderDelete(m_dec); }

    bool canRead() const override
    {
        if (!m_loaded) {
            if (device() && isWebp(device()->peek(12))) { setFormat("webp"); return true; }
            return false;
        }
        if (!m_dec) return false;
        if (m_info.frame_count <= 1) return !m_stillDone;
        return WebPAnimDecoderHasMoreFrames(m_dec);
    }

    bool read(QImage *image) override
    {
        if (!load())
            return false;
        // a still image read with a requested size: let libwebp scale while decoding
        if (m_info.frame_count <= 1 && m_stillDone)
            return false;
        if (m_info.frame_count <= 1 && m_scaled.isValid() && !m_scaled.isEmpty())
            return readScaledStill(image);
        if (!WebPAnimDecoderHasMoreFrames(m_dec))
            return false;
        uint8_t *buf = nullptr;
        int ts = 0;
        if (!WebPAnimDecoderGetNext(m_dec, &buf, &ts))
            return false;
        QImage frame(buf, int(m_info.canvas_width), int(m_info.canvas_height),
                     int(m_info.canvas_width) * 4, QImage::Format_ARGB32_Premultiplied);
        // buf belongs to the decoder; we said we handle ScaledSize, so scale here
        *image = m_scaled.isValid() && !m_scaled.isEmpty() && m_scaled != frame.size()
                ? frame.scaled(m_scaled, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                : frame.copy();
        m_delay = ts - m_lastTs;
        m_lastTs = ts;
        m_current++;
        m_stillDone = true;
        return !image->isNull();
    }

    bool supportsOption(ImageOption o) const override
    {
        return o == Size || o == Animation || o == ScaledSize;
    }
    QVariant option(ImageOption o) const override
    {
        WebpHandler *self = const_cast<WebpHandler *>(this);
        if (!self->load())
            return QVariant();
        if (o == Size) return QSize(int(m_info.canvas_width), int(m_info.canvas_height));
        if (o == Animation) return m_info.frame_count > 1;
        if (o == ScaledSize) return m_scaled;
        return QVariant();
    }
    void setOption(ImageOption o, const QVariant &v) override
    {
        if (o == ScaledSize) m_scaled = v.toSize();
    }

    int imageCount() const override
    {
        return const_cast<WebpHandler *>(this)->load() ? int(m_info.frame_count) : 0;
    }
    int loopCount() const override
    {
        if (!const_cast<WebpHandler *>(this)->load() || m_info.frame_count <= 1) return 0;
        return m_info.loop_count == 0 ? -1 : int(m_info.loop_count) - 1;   // Qt: -1 = forever
    }
    int nextImageDelay() const override { return m_delay > 0 ? m_delay : 100; }
    int currentImageNumber() const override { return m_current - 1; }
    bool jumpToNextImage() override
    {
        QImage skip;
        return read(&skip);
    }

private:
    bool load()
    {
        if (m_loaded)
            return m_dec != nullptr;
        m_loaded = true;
        if (!device())
            return false;
        m_data = device()->readAll();
        if (!isWebp(m_data))
            return false;
        WebPAnimDecoderOptions opts;
        if (!WebPAnimDecoderOptionsInit(&opts))
            return false;
        opts.color_mode = MODE_bgrA;    // premultiplied BGRA = Qt ARGB32_Premultiplied on little endian
        opts.use_threads = 0;
        WebPData wd;
        wd.bytes = reinterpret_cast<const uint8_t *>(m_data.constData());
        wd.size = size_t(m_data.size());
        m_dec = WebPAnimDecoderNew(&wd, &opts);
        if (!m_dec || !WebPAnimDecoderGetInfo(m_dec, &m_info)) {
            if (m_dec) WebPAnimDecoderDelete(m_dec);
            m_dec = nullptr;
            return false;
        }
        return true;
    }

    bool readScaledStill(QImage *image)
    {
        WebPDecoderConfig cfg;
        if (!WebPInitDecoderConfig(&cfg))
            return false;
        int w = m_scaled.width(), h = m_scaled.height();
        QImage out(w, h, QImage::Format_ARGB32_Premultiplied);
        if (out.isNull())
            return false;
        cfg.options.use_scaling = 1;
        cfg.options.scaled_width = w;
        cfg.options.scaled_height = h;
        cfg.output.colorspace = MODE_bgrA;
        cfg.output.is_external_memory = 1;
        cfg.output.u.RGBA.rgba = out.bits();
        cfg.output.u.RGBA.stride = out.bytesPerLine();
        cfg.output.u.RGBA.size = size_t(out.bytesPerLine()) * size_t(out.height());
        VP8StatusCode st = WebPDecode(reinterpret_cast<const uint8_t *>(m_data.constData()),
                                      size_t(m_data.size()), &cfg);
        WebPFreeDecBuffer(&cfg.output);
        if (st != VP8_STATUS_OK)
            return false;
        m_stillDone = true;
        m_current = 1;
        *image = out;
        return true;
    }

    QByteArray m_data;
    WebPAnimDecoder *m_dec = nullptr;
    WebPAnimInfo m_info = WebPAnimInfo();
    bool m_loaded = false;
    bool m_stillDone = false;
    QSize m_scaled;
    int m_lastTs = 0, m_delay = 0, m_current = 0;
};

class WebpPlugin : public QImageIOPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QImageIOHandlerFactoryInterface" FILE "webpplugin.json")
public:
    Capabilities capabilities(QIODevice *dev, const QByteArray &fmt) const override
    {
        if (fmt == "webp") return CanRead;
        if (!fmt.isEmpty() || !dev) return Capabilities();
        return dev->isReadable() && isWebp(dev->peek(12)) ? Capabilities(CanRead) : Capabilities();
    }
    QImageIOHandler *create(QIODevice *dev, const QByteArray &fmt) const override
    {
        WebpHandler *h = new WebpHandler;
        h->setDevice(dev);
        h->setFormat(fmt.isEmpty() ? QByteArray("webp") : fmt);
        return h;
    }
};

#include "webpplugin.moc"
