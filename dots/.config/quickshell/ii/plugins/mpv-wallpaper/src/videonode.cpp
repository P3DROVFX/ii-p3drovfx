#include "videonode.h"

#include <QMatrix4x4>
#include <QOpenGLContext>
#include <QOpenGLExtraFunctions>
#include <QQuickWindow>
#include <QSGMaterial>
#include <QSGTexture>
#include <QVector4D>

extern "C" {
#include <libavutil/frame.h>
}

#ifndef GL_R16
#define GL_R16 0x822A
#define GL_RG16 0x822C
#endif

namespace {

class VideoShader : public QSGMaterialShader {
public:
    VideoShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/mpvwallpaper/shaders/video.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/mpvwallpaper/shaders/video.frag.qsb"));
    }
    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override;
    void updateSampledImage(RenderState &, int binding, QSGTexture **texture, QSGMaterial *newMaterial, QSGMaterial *) override;
};

// Y'CbCr (0..1 as sampled) to R'G'B'.
QMatrix4x4 colorMatrix(const AVFrame *frame)
{
    float kr = 0.2126f, kb = 0.0722f; // BT.709
    switch (frame->colorspace) {
    case AVCOL_SPC_BT470BG:
    case AVCOL_SPC_SMPTE170M:
        kr = 0.299f, kb = 0.114f;
        break;
    case AVCOL_SPC_BT2020_NCL:
    case AVCOL_SPC_BT2020_CL:
        kr = 0.2627f, kb = 0.0593f;
        break;
    case AVCOL_SPC_UNSPECIFIED:
        if (frame->height < 720)
            kr = 0.299f, kb = 0.114f;
        break;
    default:
        break;
    }
    const float kg = 1 - kr - kb;
    const bool full = frame->color_range == AVCOL_RANGE_JPEG;
    const float ys = full ? 1.0f : 255.0f / 219.0f;
    const float cs = full ? 1.0f : 255.0f / 224.0f;
    const float y0 = full ? 0.0f : 16.0f / 255.0f;
    const float c0 = 128.0f / 255.0f;
    const float rv = 2 * (1 - kr) * cs;
    const float bu = 2 * (1 - kb) * cs;
    const float gu = -bu * kb / kg;
    const float gv = -rv * kr / kg;
    return QMatrix4x4(
        ys, 0, rv, -ys * y0 - rv * c0,
        ys, gu, gv, -ys * y0 - (gu + gv) * c0,
        ys, bu, 0, -ys * y0 - bu * c0,
        0, 0, 0, 1);
}

} // namespace

// The two planes on the GPU, for every node of one window that draws them.
class VideoTextures {
public:
    ~VideoTextures() { release(); }

    bool ready() const { return planes[0].wrapper && planes[1].wrapper; }

    QSize size() const { return m_size; }

    // The edge blur reads mipmaps; without one they are not worth making.
    void requireMipmaps()
    {
        if (m_mipmaps)
            return;
        m_mipmaps = true;
        if (QOpenGLContext *context = QOpenGLContext::currentContext(); context && ready())
            makeMipmaps(context->functions());
    }

    void upload(QQuickWindow *window, const AVFrame *frame)
    {
        QOpenGLContext *context = QOpenGLContext::currentContext();
        if (!context)
            return;
        QOpenGLFunctions *gl = context->functions();
        const QSize size(frame->width, frame->height);
        const bool deep = frame->format == AV_PIX_FMT_P010;
        if (size != m_size || deep != m_deep) {
            release();
            m_size = size;
            m_deep = deep;
        }
        gl->glActiveTexture(GL_TEXTURE0);
        gl->glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        const int sample = deep ? 2 : 1;
        uploadPlane(gl, window, planes[0], size, frame->data[0], frame->linesize[0], sample,
            deep ? GL_R16 : GL_R8, GL_RED);
        uploadPlane(gl, window, planes[1], QSize((size.width() + 1) / 2, (size.height() + 1) / 2), frame->data[1],
            frame->linesize[1], sample * 2, deep ? GL_RG16 : GL_RG8, GL_RG);
        if (m_mipmaps)
            makeMipmaps(gl);
        // Back to what QRhi assumes.
        gl->glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        gl->glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        gl->glBindTexture(GL_TEXTURE_2D, 0);
        matrix = colorMatrix(frame);
    }

    struct Plane {
        GLuint id = 0;
        QSGTexture *wrapper = nullptr;
    } planes[2];
    QMatrix4x4 matrix;

private:
    void makeMipmaps(QOpenGLFunctions *gl)
    {
        for (Plane &plane : planes) {
            gl->glBindTexture(GL_TEXTURE_2D, plane.id);
            gl->glGenerateMipmap(GL_TEXTURE_2D);
            plane.wrapper->setMipmapFiltering(QSGTexture::Linear);
        }
        gl->glBindTexture(GL_TEXTURE_2D, 0);
    }

    void uploadPlane(QOpenGLFunctions *gl, QQuickWindow *window, Plane &plane, QSize size, const uint8_t *data,
        int stride, int pixelBytes, GLint internalFormat, GLenum format)
    {
        const GLenum type = m_deep ? GL_UNSIGNED_SHORT : GL_UNSIGNED_BYTE;
        if (!plane.id) {
            gl->glGenTextures(1, &plane.id);
            gl->glBindTexture(GL_TEXTURE_2D, plane.id);
            gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            gl->glTexImage2D(GL_TEXTURE_2D, 0, internalFormat, size.width(), size.height(), 0, format, type, nullptr);
            plane.wrapper = QNativeInterface::QSGOpenGLTexture::fromNative(plane.id, window, size, QQuickWindow::TextureHasMipmaps);
            plane.wrapper->setFiltering(QSGTexture::Linear);
            plane.wrapper->setHorizontalWrapMode(QSGTexture::ClampToEdge);
            plane.wrapper->setVerticalWrapMode(QSGTexture::ClampToEdge);
        } else {
            gl->glBindTexture(GL_TEXTURE_2D, plane.id);
        }
        gl->glPixelStorei(GL_UNPACK_ROW_LENGTH, stride / pixelBytes);
        gl->glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, size.width(), size.height(), format, type, data);
    }

    void release()
    {
        QOpenGLContext *context = QOpenGLContext::currentContext();
        for (Plane &plane : planes) {
            delete plane.wrapper;
            // Without a context the window's GL objects are already gone.
            if (plane.id && context)
                context->functions()->glDeleteTextures(1, &plane.id);
            plane = {};
        }
    }

    QSize m_size;
    bool m_deep = false;
    bool m_mipmaps = false;
};

class VideoMaterial : public QSGMaterial {
public:
    QSGMaterialType *type() const override
    {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override { return new VideoShader; }
    int compare(const QSGMaterial *other) const override { return this < other ? -1 : this > other ? 1 : 0; }

    std::shared_ptr<VideoTextures> textures = std::make_shared<VideoTextures>();
};

namespace {

bool VideoShader::updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *)
{
    char *data = state.uniformData()->data();
    const QMatrix4x4 combined = state.combinedMatrix();
    memcpy(data, combined.constData(), 64);
    memcpy(data + 64, static_cast<VideoMaterial *>(newMaterial)->textures->matrix.constData(), 64);
    const float opacity = state.opacity();
    memcpy(data + 128, &opacity, 4);
    return true;
}

void VideoShader::updateSampledImage(RenderState &, int binding, QSGTexture **texture, QSGMaterial *newMaterial, QSGMaterial *)
{
    *texture = static_cast<VideoMaterial *>(newMaterial)->textures->planes[binding - 1].wrapper;
}

} // namespace

VideoNode::VideoNode(QQuickWindow *window, std::shared_ptr<VideoNode *> self)
    : m_self(std::move(self))
    , m_window(window)
    , m_material(new VideoMaterial)
{
    setGeometry(new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4));
    setMaterial(m_material);
    setFlags(OwnsGeometry | OwnsMaterial | UsePreprocess);
    *m_self = this;
}

VideoNode::~VideoNode()
{
    if (*m_self == this)
        *m_self = nullptr;
}

std::shared_ptr<VideoTextures> VideoNode::textures() const
{
    return m_material->textures;
}

// Where a point of the item, given 0..1, is stored in the texture.
QPointF VideoNode::textureCoordinate(QPointF point) const
{
    const double x = m_visible.x() + point.x() * m_visible.width();
    const double y = m_visible.y() + point.y() * m_visible.height();
    switch (m_rotation) {
    case 90:
        return {y, 1 - x};
    case 180:
        return {1 - x, 1 - y};
    case 270:
        return {1 - y, x};
    default:
        return {x, y};
    }
}

void VideoNode::setFrame(std::shared_ptr<const VideoFrame> frame)
{
    const QSize size(frame->frame->width, frame->frame->height);
    const bool reshaped = size != m_size || frame->rotation != m_rotation || frame->sampleAspect != m_sampleAspect;
    m_size = size;
    m_rotation = frame->rotation;
    m_sampleAspect = frame->sampleAspect;
    m_pending = std::move(frame);
    // The first upload has to precede the draw that samples it, and textures are
    // created there; later ones wait for preprocess().
    if (!m_material->textures->ready())
        preprocess();
    if (reshaped)
        updateGeometry();
    markDirty(DirtyMaterial);
}

void VideoNode::setRect(const QRectF &rect)
{
    if (rect == m_rect)
        return;
    m_rect = rect;
    updateGeometry();
}

void VideoNode::preprocess()
{
    if (!m_pending)
        return;
    m_material->textures->upload(m_window, m_pending->frame);
    m_pending.reset();
}

// Fills the item and crops the overflow, like PreserveAspectCrop.
void VideoNode::updateGeometry()
{
    if (m_size.isEmpty() || m_rect.isEmpty())
        return;
    const bool sideways = m_rotation % 180 != 0;
    double width = m_size.width() * m_sampleAspect, height = m_size.height();
    if (sideways)
        std::swap(width, height);
    // The visible part, 0..1, of the upright picture.
    const double pictureAspect = width / height, itemAspect = m_rect.width() / m_rect.height();
    const double w = std::min(1.0, itemAspect / pictureAspect), h = std::min(1.0, pictureAspect / itemAspect);
    m_visible = QRectF((1 - w) / 2, (1 - h) / 2, w, h);
    const QPointF tl = textureCoordinate({0, 0}), bl = textureCoordinate({0, 1});
    const QPointF tr = textureCoordinate({1, 0}), br = textureCoordinate({1, 1});
    auto *v = geometry()->vertexDataAsTexturedPoint2D();
    v[0].set(m_rect.left(), m_rect.top(), tl.x(), tl.y());
    v[1].set(m_rect.left(), m_rect.bottom(), bl.x(), bl.y());
    v[2].set(m_rect.right(), m_rect.top(), tr.x(), tr.y());
    v[3].set(m_rect.right(), m_rect.bottom(), br.x(), br.y());
    markDirty(DirtyGeometry);
}

namespace {

class EdgeBlurMaterial : public QSGMaterial {
public:
    explicit EdgeBlurMaterial(std::shared_ptr<VideoTextures> t) : textures(std::move(t)) { setFlag(Blending); }
    QSGMaterialType *type() const override
    {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override { return this < other ? -1 : this > other ? 1 : 0; }

    std::shared_ptr<VideoTextures> textures;
    QVector4D sigma;
    float solid = 0;
};

class EdgeBlurShader : public QSGMaterialShader {
public:
    EdgeBlurShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/mpvwallpaper/shaders/edgeblur.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/mpvwallpaper/shaders/edgeblur.frag.qsb"));
    }
    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override
    {
        const auto *material = static_cast<EdgeBlurMaterial *>(newMaterial);
        char *data = state.uniformData()->data();
        const QMatrix4x4 combined = state.combinedMatrix();
        const float opacity = state.opacity();
        memcpy(data, combined.constData(), 64);
        memcpy(data + 64, material->textures->matrix.constData(), 64);
        memcpy(data + 128, &material->sigma, 16);
        memcpy(data + 144, &opacity, 4);
        memcpy(data + 148, &material->solid, 4);
        return true;
    }
    void updateSampledImage(RenderState &, int binding, QSGTexture **texture, QSGMaterial *newMaterial, QSGMaterial *) override
    {
        *texture = static_cast<EdgeBlurMaterial *>(newMaterial)->textures->planes[binding - 1].wrapper;
    }
};

QSGMaterialShader *EdgeBlurMaterial::createShader(QSGRendererInterface::RenderMode) const
{
    return new EdgeBlurShader;
}

const QSGGeometry::AttributeSet &edgeBlurAttributes()
{
    static const QSGGeometry::Attribute attributes[] = {
        QSGGeometry::Attribute::createWithAttributeType(0, 2, QSGGeometry::FloatType, QSGGeometry::PositionAttribute),
        QSGGeometry::Attribute::createWithAttributeType(1, 4, QSGGeometry::FloatType, QSGGeometry::TexCoordAttribute),
    };
    static const QSGGeometry::AttributeSet set{2, 6 * sizeof(float), attributes};
    return set;
}

} // namespace

EdgeBlurNode::EdgeBlurNode(std::shared_ptr<VideoTextures> textures)
{
    textures->requireMipmaps();
    setGeometry(new QSGGeometry(edgeBlurAttributes(), 4));
    setMaterial(new EdgeBlurMaterial(std::move(textures)));
    setFlags(OwnsGeometry | OwnsMaterial);
}

std::shared_ptr<VideoTextures> EdgeBlurNode::textures() const
{
    return static_cast<EdgeBlurMaterial *>(material())->textures;
}

void EdgeBlurNode::update(const std::array<Corner, 4> &corners, QSizeF strongSigma, QSizeF mediumSigma, float solid)
{
    auto *v = static_cast<float *>(geometry()->vertexData());
    for (const Corner &corner : corners) {
        *v++ = corner.position.x();
        *v++ = corner.position.y();
        *v++ = corner.texture.x();
        *v++ = corner.texture.y();
        *v++ = corner.distance;
        *v++ = 0;
    }
    auto *m = static_cast<EdgeBlurMaterial *>(material());
    m->sigma = QVector4D(strongSigma.width(), strongSigma.height(), mediumSigma.width(), mediumSigma.height());
    m->solid = solid;
    markDirty(DirtyGeometry | DirtyMaterial);
}
