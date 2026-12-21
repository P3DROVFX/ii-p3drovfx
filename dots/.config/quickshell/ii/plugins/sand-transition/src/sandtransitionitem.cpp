#include "sandtransitionitem.h"

#include <QQuickWindow>
#include <QSGDynamicTexture>
#include <QSGGeometry>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QSGTexture>
#include <QSGTextureProvider>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

struct SandBaseUniforms {
    float qt_Matrix[16];
    float qt_Opacity;
    float progress;
    float style;
    float pad0;
    float gridX;
    float gridY;
    float pad1;
    float pad2;
};
static_assert(sizeof(SandBaseUniforms) == 96, "SandBaseUniforms must match std140 layout");

struct SandGrainUniforms {
    float qt_Matrix[16];
    float qt_Opacity;
    float progress;
    float style;
    float dpr;
    float resX;
    float resY;
    float gridX;
    float gridY;
};
static_assert(sizeof(SandGrainUniforms) == 96, "SandGrainUniforms must match std140 layout");

class SandBaseMaterial;
class SandGrainMaterial;

class SandBaseMaterialShader final : public QSGMaterialShader {
public:
    SandBaseMaterialShader() {
        setShaderFileName(VertexStage, QStringLiteral(":/sandtransition/shaders/sand_base.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/sandtransition/shaders/sand_base.frag.qsb"));
    }

    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override;
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture,
                            QSGMaterial *newMaterial, QSGMaterial *) override;
};

class SandBaseMaterial final : public QSGMaterial {
public:
    SandBaseMaterial() {
        setFlag(Blending, true);
        setFlag(RequiresFullMatrix, true);
    }

    QSGMaterialType *type() const override {
        static QSGMaterialType t;
        return &t;
    }

    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override {
        return new SandBaseMaterialShader();
    }

    int compare(const QSGMaterial *other) const override {
        const auto *o = static_cast<const SandBaseMaterial *>(other);
        if (fromTexture != o->fromTexture)
            return fromTexture < o->fromTexture ? -1 : 1;
        if (toTexture != o->toTexture)
            return toTexture < o->toTexture ? -1 : 1;
        return 0;
    }

    QSGTexture *fromTexture = nullptr;
    QSGTexture *toTexture = nullptr;
    float progress = 0.0f;
    float style = 14.0f;
    float gridX = 960.0f;
    float gridY = 540.0f;
};

bool SandBaseMaterialShader::updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) {
    auto *mat = static_cast<SandBaseMaterial *>(newMaterial);
    QByteArray *buf = state.uniformData();
    if (buf->size() < static_cast<int>(sizeof(SandBaseUniforms)))
        return false;

    SandBaseUniforms u{};
    const QMatrix4x4 m = state.combinedMatrix();
    std::memcpy(u.qt_Matrix, m.constData(), 16 * sizeof(float));
    u.qt_Opacity = state.opacity();
    u.progress = mat->progress;
    u.style = mat->style;
    u.gridX = mat->gridX;
    u.gridY = mat->gridY;

    std::memcpy(buf->data(), &u, sizeof(u));
    return true;
}

void SandBaseMaterialShader::updateSampledImage(RenderState &, int binding, QSGTexture **texture,
                                                QSGMaterial *newMaterial, QSGMaterial *) {
    auto *mat = static_cast<SandBaseMaterial *>(newMaterial);
    if (binding == 1) {
        *texture = mat->fromTexture;
    } else if (binding == 2) {
        *texture = mat->toTexture;
    }
}

class SandGrainMaterialShader final : public QSGMaterialShader {
public:
    SandGrainMaterialShader() {
        setShaderFileName(VertexStage, QStringLiteral(":/sandtransition/shaders/sand_grain.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/sandtransition/shaders/sand_grain.frag.qsb"));
    }

    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override;
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture,
                            QSGMaterial *newMaterial, QSGMaterial *) override;
};

class SandGrainMaterial final : public QSGMaterial {
public:
    SandGrainMaterial() {
        setFlag(Blending, true);
        setFlag(RequiresFullMatrix, true);
    }

    QSGMaterialType *type() const override {
        static QSGMaterialType t;
        return &t;
    }

    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override {
        return new SandGrainMaterialShader();
    }

    int compare(const QSGMaterial *other) const override {
        const auto *o = static_cast<const SandGrainMaterial *>(other);
        if (fromTexture != o->fromTexture)
            return fromTexture < o->fromTexture ? -1 : 1;
        if (toTexture != o->toTexture)
            return toTexture < o->toTexture ? -1 : 1;
        return 0;
    }

    QSGTexture *fromTexture = nullptr;
    QSGTexture *toTexture = nullptr;
    float progress = 0.0f;
    float style = 14.0f;
    float dpr = 1.0f;
    float resX = 1.0f;
    float resY = 1.0f;
    float gridX = 960.0f;
    float gridY = 540.0f;
};

bool SandGrainMaterialShader::updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) {
    auto *mat = static_cast<SandGrainMaterial *>(newMaterial);
    QByteArray *buf = state.uniformData();
    if (buf->size() < static_cast<int>(sizeof(SandGrainUniforms)))
        return false;

    SandGrainUniforms u{};
    const QMatrix4x4 m = state.combinedMatrix();
    std::memcpy(u.qt_Matrix, m.constData(), 16 * sizeof(float));
    u.qt_Opacity = state.opacity();
    u.progress = mat->progress;
    u.style = mat->style;
    u.dpr = mat->dpr;
    u.resX = mat->resX;
    u.resY = mat->resY;
    u.gridX = mat->gridX;
    u.gridY = mat->gridY;

    std::memcpy(buf->data(), &u, sizeof(u));
    return true;
}

void SandGrainMaterialShader::updateSampledImage(RenderState &, int binding, QSGTexture **texture,
                                                 QSGMaterial *newMaterial, QSGMaterial *) {
    auto *mat = static_cast<SandGrainMaterial *>(newMaterial);
    if (binding == 1) {
        *texture = mat->fromTexture;
    } else if (binding == 2) {
        *texture = mat->toTexture;
    }
}

const QSGGeometry::AttributeSet &grainAttributeSet() {
    static const QSGGeometry::Attribute attrs[] = {
        QSGGeometry::Attribute::create(0, 1, QSGGeometry::FloatType, false)
    };
    static const QSGGeometry::AttributeSet set = {
        1, sizeof(float), attrs
    };
    return set;
}

class SandRootNode final : public QSGNode {
public:
    SandRootNode() {
        baseGeometry = new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4);
        baseGeometry->setDrawingMode(QSGGeometry::DrawTriangleStrip);
        baseMaterial = new SandBaseMaterial();
        baseNode = new QSGGeometryNode();
        baseNode->setGeometry(baseGeometry);
        baseNode->setFlag(QSGNode::OwnsGeometry);
        baseNode->setMaterial(baseMaterial);
        baseNode->setFlag(QSGNode::OwnsMaterial);
        appendChildNode(baseNode);

        grainGeometry = new QSGGeometry(grainAttributeSet(), 0);
        grainGeometry->setDrawingMode(QSGGeometry::DrawPoints);
        grainGeometry->setVertexDataPattern(QSGGeometry::StaticPattern);
        grainMaterial = new SandGrainMaterial();
        grainNode = new QSGGeometryNode();
        grainNode->setGeometry(grainGeometry);
        grainNode->setFlag(QSGNode::OwnsGeometry);
        grainNode->setMaterial(grainMaterial);
        grainNode->setFlag(QSGNode::OwnsMaterial);
        appendChildNode(grainNode);
    }

    void ensureGrainMesh(int gw, int gh, bool dualRole) {
        const int count = gw * gh * (dualRole ? 2 : 1);
        if (cachedGw == gw && cachedGh == gh && cachedDualRole == dualRole && grainGeometry->vertexCount() == count)
            return;
        cachedGw = gw;
        cachedGh = gh;
        cachedDualRole = dualRole;
        grainGeometry->allocate(count);
        auto *pids = static_cast<float *>(grainGeometry->vertexData());
        for (int i = 0; i < count; ++i) {
            pids[i] = static_cast<float>(i);
        }
        grainNode->markDirty(QSGNode::DirtyGeometry);
    }

    QSGGeometryNode *baseNode = nullptr;
    QSGGeometry *baseGeometry = nullptr;
    SandBaseMaterial *baseMaterial = nullptr;

    QSGGeometryNode *grainNode = nullptr;
    QSGGeometry *grainGeometry = nullptr;
    SandGrainMaterial *grainMaterial = nullptr;

    int cachedGw = 0;
    int cachedGh = 0;
    bool cachedDualRole = false;
    QSizeF cachedSize;
};

} // namespace

SandTransitionItem::SandTransitionItem(QQuickItem *parent)
    : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void SandTransitionItem::setFromSource(QQuickItem *item) {
    if (m_fromSource == item)
        return;
    m_fromSource = item;
    emit fromSourceChanged();
    update();
}

void SandTransitionItem::setToSource(QQuickItem *item) {
    if (m_toSource == item)
        return;
    m_toSource = item;
    emit toSourceChanged();
    update();
}

void SandTransitionItem::setProgress(qreal value) {
    const qreal clamped = std::clamp(value, 0.0, 1.0);
    if (qFuzzyCompare(m_progress, clamped))
        return;
    m_progress = clamped;
    emit progressChanged();
    update();
}

void SandTransitionItem::setStyle(int value) {
    if (m_style == value)
        return;
    m_style = value;
    emit styleChanged();
    update();
}

void SandTransitionItem::setQuality(const QString &value) {
    if (m_quality == value)
        return;
    m_quality = value;
    emit qualityChanged();
    update();
}

QSize SandTransitionItem::resolveGridSize() const {
    const double w = std::max(1.0, width());
    const double h = std::max(1.0, height());
    const double aspect = w / h;

    int maxW = 1280;
    int maxH = 720;
    if (m_quality == QLatin1String("low")) {
        maxW = 640;
        maxH = 360;
    } else if (m_quality == QLatin1String("medium")) {
        maxW = 960;
        maxH = 540;
    } else if (m_quality == QLatin1String("high")) {
        maxW = 1280;
        maxH = 720;
    } else if (m_quality == QLatin1String("full")) {
        maxW = 1920;
        maxH = 1080;
    } else {
        // "auto": match smaller previews directly, cap fullscreen at 1280x720
        const double dpr = window() ? std::max(1.0, window()->effectiveDevicePixelRatio()) : 1.0;
        maxW = std::min(1280, static_cast<int>(std::round(w * dpr)));
        maxH = std::min(720, static_cast<int>(std::round(h * dpr)));
    }

    int gw = maxW;
    int gh = static_cast<int>(std::round(static_cast<double>(gw) / std::max(0.1, aspect)));
    if (gh > maxH) {
        gh = maxH;
        gw = static_cast<int>(std::round(static_cast<double>(gh) * aspect));
    }
    gw = std::clamp(gw, 64, 1920);
    gh = std::clamp(gh, 64, 1080);
    return QSize(gw, gh);
}

QSGNode *SandTransitionItem::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) {
    if (width() <= 0.0 || height() <= 0.0 || !m_fromSource || !m_toSource) {
        delete oldNode;
        return nullptr;
    }
    if (!m_fromSource->isTextureProvider() || !m_toSource->isTextureProvider()) {
        delete oldNode;
        return nullptr;
    }

    QSGTextureProvider *fromProv = m_fromSource->textureProvider();
    QSGTextureProvider *toProv = m_toSource->textureProvider();
    if (!fromProv || !toProv) {
        delete oldNode;
        return nullptr;
    }

    QSGTexture *fromTex = fromProv->texture();
    QSGTexture *toTex = toProv->texture();
    if (!fromTex || !toTex) {
        delete oldNode;
        return nullptr;
    }

    if (auto *dyn = qobject_cast<QSGDynamicTexture *>(fromTex))
        dyn->updateTexture();
    if (auto *dyn = qobject_cast<QSGDynamicTexture *>(toTex))
        dyn->updateTexture();

    auto *root = static_cast<SandRootNode *>(oldNode);
    if (!root)
        root = new SandRootNode();

    const QSizeF sz(width(), height());
    if (root->cachedSize != sz) {
        root->cachedSize = sz;
        QSGGeometry::updateTexturedRectGeometry(root->baseGeometry, QRectF(0, 0, sz.width(), sz.height()), QRectF(0, 0, 1, 1));
        root->baseNode->markDirty(QSGNode::DirtyGeometry);
    }

    const QSize grid = resolveGridSize();
    const bool dualRole = m_style < 8;
    root->ensureGrainMesh(grid.width(), grid.height(), dualRole);

    const float dpr = window() ? static_cast<float>(std::max(1.0, window()->effectiveDevicePixelRatio())) : 1.0f;

    root->baseMaterial->fromTexture = fromTex;
    root->baseMaterial->toTexture = toTex;
    root->baseMaterial->progress = static_cast<float>(m_progress);
    root->baseMaterial->style = static_cast<float>(m_style);
    root->baseMaterial->gridX = static_cast<float>(grid.width());
    root->baseMaterial->gridY = static_cast<float>(grid.height());
    root->baseNode->markDirty(QSGNode::DirtyMaterial);

    root->grainMaterial->fromTexture = fromTex;
    root->grainMaterial->toTexture = toTex;
    root->grainMaterial->progress = static_cast<float>(m_progress);
    root->grainMaterial->style = static_cast<float>(m_style);
    root->grainMaterial->dpr = dpr;
    root->grainMaterial->resX = static_cast<float>(sz.width());
    root->grainMaterial->resY = static_cast<float>(sz.height());
    root->grainMaterial->gridX = static_cast<float>(grid.width());
    root->grainMaterial->gridY = static_cast<float>(grid.height());
    root->grainNode->markDirty(QSGNode::DirtyMaterial);

    return root;
}
