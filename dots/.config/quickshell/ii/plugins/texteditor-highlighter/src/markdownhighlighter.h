#pragma once

#include <QColor>
#include <QObject>
#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QSyntaxHighlighter>
#include <qqmlregistration.h>

class MarkdownSyntaxHighlighter : public QSyntaxHighlighter {
    Q_OBJECT
public:
    explicit MarkdownSyntaxHighlighter(QTextDocument *parent = nullptr);

    void setColors(const QColor &marker, const QColor &primary, const QColor &tertiary,
                   const QColor &subtext, const QColor &codeBg);
    void setFonts(const QString &monoFamily, int baseSize);
    void setEnabled(bool enabled);

protected:
    void highlightBlock(const QString &text) override;

private:
    QColor m_marker{140, 150, 160, 180};
    QColor m_primary{156, 207, 252};
    QColor m_tertiary{243, 191, 145};
    QColor m_subtext{169, 179, 188};
    QColor m_codeBg{45, 51, 57};
    QString m_monoFamily{QStringLiteral("JetBrains Mono")};
    int m_baseSize{17};
    bool m_enabled{true};

    QRegularExpression m_headingRe;
    QRegularExpression m_fenceRe;
    QRegularExpression m_quoteRe;
    QRegularExpression m_listRe;
    QRegularExpression m_boldRe;
    QRegularExpression m_italicStarRe;
    QRegularExpression m_italicUnderRe;
    QRegularExpression m_strikeRe;
    QRegularExpression m_codeRe;
    QRegularExpression m_linkRe;
    QRegularExpression m_hrRe;
};

class MarkdownHighlighter : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QColor markerColor READ markerColor WRITE setMarkerColor NOTIFY styleChanged)
    Q_PROPERTY(QColor primaryColor READ primaryColor WRITE setPrimaryColor NOTIFY styleChanged)
    Q_PROPERTY(QColor tertiaryColor READ tertiaryColor WRITE setTertiaryColor NOTIFY styleChanged)
    Q_PROPERTY(QColor subtextColor READ subtextColor WRITE setSubtextColor NOTIFY styleChanged)
    Q_PROPERTY(QColor codeBgColor READ codeBgColor WRITE setCodeBgColor NOTIFY styleChanged)
    Q_PROPERTY(QString monoFamily READ monoFamily WRITE setMonoFamily NOTIFY styleChanged)
    Q_PROPERTY(int baseFontSize READ baseFontSize WRITE setBaseFontSize NOTIFY styleChanged)

public:
    explicit MarkdownHighlighter(QObject *parent = nullptr);
    ~MarkdownHighlighter() override;

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *doc);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool v);

    QColor markerColor() const { return m_markerColor; }
    void setMarkerColor(const QColor &c);

    QColor primaryColor() const { return m_primaryColor; }
    void setPrimaryColor(const QColor &c);

    QColor tertiaryColor() const { return m_tertiaryColor; }
    void setTertiaryColor(const QColor &c);

    QColor subtextColor() const { return m_subtextColor; }
    void setSubtextColor(const QColor &c);

    QColor codeBgColor() const { return m_codeBgColor; }
    void setCodeBgColor(const QColor &c);

    QString monoFamily() const { return m_monoFamily; }
    void setMonoFamily(const QString &f);

    int baseFontSize() const { return m_baseFontSize; }
    void setBaseFontSize(int s);

signals:
    void documentChanged();
    void enabledChanged();
    void styleChanged();

private:
    void syncHighlighter();

    QQuickTextDocument *m_document{nullptr};
    MarkdownSyntaxHighlighter *m_highlighter{nullptr};
    bool m_enabled{true};
    QColor m_markerColor{140, 150, 160, 180};
    QColor m_primaryColor{156, 207, 252};
    QColor m_tertiaryColor{243, 191, 145};
    QColor m_subtextColor{169, 179, 188};
    QColor m_codeBgColor{45, 51, 57};
    QString m_monoFamily{QStringLiteral("JetBrains Mono")};
    int m_baseFontSize{17};
};
