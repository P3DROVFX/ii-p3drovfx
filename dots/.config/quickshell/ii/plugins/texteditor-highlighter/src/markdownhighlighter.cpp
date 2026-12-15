#include "markdownhighlighter.h"

#include <QFont>
#include <QTextCharFormat>
#include <QTextDocument>

MarkdownSyntaxHighlighter::MarkdownSyntaxHighlighter(QTextDocument *parent)
    : QSyntaxHighlighter(static_cast<QObject *>(parent))
    , m_headingRe(QStringLiteral("^(#{1,6})(\\s+)(.*)$"))
    , m_fenceRe(QStringLiteral("^\\s*```"))
    , m_quoteRe(QStringLiteral("^(\\s*>\\s?)(.*)$"))
    , m_listRe(QStringLiteral("^(\\s*(?:[-*+]\\s+(?:\\[[ xX]\\]\\s)?|\\d+[.)]\\s+))"))
    , m_boldRe(QStringLiteral("(\\*\\*|__)([^\\n]+?)\\1"))
    , m_italicStarRe(QStringLiteral("(?<!\\*)\\*(?!\\*)([^\\*\\n]+?)(?<!\\*)\\*(?!\\*)"))
    , m_italicUnderRe(QStringLiteral("(?<!\\w)_(?!_)([^_\\n]+?)(?<!_)_(?!\\w)"))
    , m_strikeRe(QStringLiteral("(~~)([^\\n]+?)(~~)"))
    , m_codeRe(QStringLiteral("(`)([^`\\n]+)(`)"))
    , m_linkRe(QStringLiteral("(!?\\[)([^\\]\\n]+)(\\]\\()([^\\)\\n]+)(\\))"))
    , m_hrRe(QStringLiteral("^\\s*(?:-{3,}|_{3,}|\\*{3,})\\s*$"))
{
}

void MarkdownSyntaxHighlighter::setColors(const QColor &marker, const QColor &primary,
                                          const QColor &tertiary, const QColor &subtext,
                                          const QColor &codeBg)
{
    m_marker = marker;
    m_primary = primary;
    m_tertiary = tertiary;
    m_subtext = subtext;
    m_codeBg = codeBg;
    rehighlight();
}

void MarkdownSyntaxHighlighter::setFonts(const QString &monoFamily, int baseSize)
{
    m_monoFamily = monoFamily;
    m_baseSize = qBound(12, baseSize, 28);
    rehighlight();
}

void MarkdownSyntaxHighlighter::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    rehighlight();
}

void MarkdownSyntaxHighlighter::highlightBlock(const QString &text)
{
    if (!m_enabled) {
        setCurrentBlockState(0);
        return;
    }

    QTextCharFormat markerFmt;
    markerFmt.setForeground(m_marker);

    QTextCharFormat monoFmt;
    monoFmt.setFontFamilies({m_monoFamily});
    monoFmt.setFontPointSize(qMax(10.0, (m_baseSize - 2) * 0.75));

    // Fenced code blocks (multi-line state == 1)
    const bool inFence = (previousBlockState() == 1);
    if (m_fenceRe.match(text).hasMatch()) {
        QTextCharFormat fenceFmt = monoFmt;
        fenceFmt.setForeground(m_marker);
        setFormat(0, text.length(), fenceFmt);
        setCurrentBlockState(inFence ? 0 : 1);
        return;
    }

    if (inFence) {
        setFormat(0, text.length(), monoFmt);
        setCurrentBlockState(1);
        return;
    }
    setCurrentBlockState(0);

    // Horizontal rule
    if (m_hrRe.match(text).hasMatch()) {
        setFormat(0, text.length(), markerFmt);
        return;
    }

    // Headings (# .. ######) — matches prototype: H1 30px bold, H2 22px, H3 18px
    const auto hMatch = m_headingRe.match(text);
    if (hMatch.hasMatch()) {
        const int level = hMatch.capturedLength(1);
        const int hashesLen = hMatch.capturedLength(1) + hMatch.capturedLength(2);
        int px = m_baseSize;
        if (level == 1) px = qRound(m_baseSize * 1.75);
        else if (level == 2) px = qRound(m_baseSize * 1.32);
        else if (level == 3) px = qRound(m_baseSize * 1.12);

        QTextCharFormat headFmt;
        headFmt.setFontWeight(level == 1 ? QFont::Bold : QFont::DemiBold);
        headFmt.setFontPointSize(px * 0.75);
        setFormat(hashesLen, text.length() - hashesLen, headFmt);

        QTextCharFormat hashFmt = headFmt;
        hashFmt.setForeground(m_marker);
        setFormat(0, hashesLen, hashFmt);
        return;
    }

    // Blockquote
    const auto qMatch = m_quoteRe.match(text);
    if (qMatch.hasMatch()) {
        QTextCharFormat quoteFmt;
        quoteFmt.setForeground(m_subtext);
        setFormat(0, text.length(), quoteFmt);
        setFormat(0, qMatch.capturedLength(1), markerFmt);
    }

    // List / checklist marker
    const auto lMatch = m_listRe.match(text);
    if (lMatch.hasMatch()) {
        setFormat(0, lMatch.capturedLength(1), markerFmt);
    }

    // Bold (**text** / __text__)
    auto boldIt = m_boldRe.globalMatch(text);
    while (boldIt.hasNext()) {
        const auto m = boldIt.next();
        QTextCharFormat bf;
        bf.setFontWeight(QFont::Bold);
        setFormat(m.capturedStart(2), m.capturedLength(2), bf);
        setFormat(m.capturedStart(1), m.capturedLength(1), markerFmt);
        setFormat(m.capturedEnd(2), m.capturedLength(1), markerFmt);
    }

    // Italic (*text* and _text_)
    auto applyItalic = [&](const QRegularExpression &re) {
        auto it = re.globalMatch(text);
        while (it.hasNext()) {
            const auto m = it.next();
            QTextCharFormat inf;
            inf.setFontItalic(true);
            setFormat(m.capturedStart(1), m.capturedLength(1), inf);
            setFormat(m.capturedStart(0), 1, markerFmt);
            setFormat(m.capturedEnd(0) - 1, 1, markerFmt);
        }
    };
    applyItalic(m_italicStarRe);
    applyItalic(m_italicUnderRe);

    // Strikethrough (~~text~~)
    auto strikeIt = m_strikeRe.globalMatch(text);
    while (strikeIt.hasNext()) {
        const auto m = strikeIt.next();
        QTextCharFormat sf;
        sf.setFontStrikeOut(true);
        sf.setForeground(m_subtext);
        setFormat(m.capturedStart(2), m.capturedLength(2), sf);
        setFormat(m.capturedStart(1), m.capturedLength(1), markerFmt);
        setFormat(m.capturedStart(3), m.capturedLength(3), markerFmt);
    }

    // Links [text](url)
    auto linkIt = m_linkRe.globalMatch(text);
    while (linkIt.hasNext()) {
        const auto m = linkIt.next();
        QTextCharFormat lf;
        lf.setForeground(m_primary);
        lf.setFontUnderline(true);
        setFormat(m.capturedStart(2), m.capturedLength(2), lf);
        setFormat(m.capturedStart(1), m.capturedLength(1), markerFmt);
        setFormat(m.capturedStart(3), m.capturedLength(3) + m.capturedLength(4) + m.capturedLength(5), markerFmt);
    }

    // Inline code (`code`) — applied last so code spans override inner formatting
    auto codeIt = m_codeRe.globalMatch(text);
    while (codeIt.hasNext()) {
        const auto m = codeIt.next();
        QTextCharFormat cf = monoFmt;
        cf.setBackground(m_codeBg);
        setFormat(m.capturedStart(2), m.capturedLength(2), cf);
        setFormat(m.capturedStart(1), 1, markerFmt);
        setFormat(m.capturedStart(3), 1, markerFmt);
    }
}

MarkdownHighlighter::MarkdownHighlighter(QObject *parent)
    : QObject(parent)
{
}

MarkdownHighlighter::~MarkdownHighlighter()
{
    if (m_highlighter) {
        m_highlighter->setDocument(nullptr);
        delete m_highlighter;
    }
}

void MarkdownHighlighter::setDocument(QQuickTextDocument *doc)
{
    if (m_document == doc)
        return;
    m_document = doc;
    if (m_highlighter) {
        m_highlighter->setDocument(nullptr);
        delete m_highlighter;
        m_highlighter = nullptr;
    }
    if (m_document && m_document->textDocument()) {
        m_highlighter = new MarkdownSyntaxHighlighter(nullptr);
        m_highlighter->setDocument(m_document->textDocument());
        syncHighlighter();
    }
    emit documentChanged();
}

void MarkdownHighlighter::setEnabled(bool v)
{
    if (m_enabled == v) return;
    m_enabled = v;
    syncHighlighter();
    emit enabledChanged();
}

void MarkdownHighlighter::setMarkerColor(const QColor &c)
{
    if (m_markerColor == c) return;
    m_markerColor = c;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setPrimaryColor(const QColor &c)
{
    if (m_primaryColor == c) return;
    m_primaryColor = c;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setTertiaryColor(const QColor &c)
{
    if (m_tertiaryColor == c) return;
    m_tertiaryColor = c;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setSubtextColor(const QColor &c)
{
    if (m_subtextColor == c) return;
    m_subtextColor = c;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setCodeBgColor(const QColor &c)
{
    if (m_codeBgColor == c) return;
    m_codeBgColor = c;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setMonoFamily(const QString &f)
{
    if (m_monoFamily == f) return;
    m_monoFamily = f;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::setBaseFontSize(int s)
{
    if (m_baseFontSize == s) return;
    m_baseFontSize = s;
    syncHighlighter();
    emit styleChanged();
}

void MarkdownHighlighter::syncHighlighter()
{
    if (!m_highlighter)
        return;
    m_highlighter->setEnabled(m_enabled);
    m_highlighter->setFonts(m_monoFamily, m_baseFontSize);
    m_highlighter->setColors(m_markerColor, m_primaryColor, m_tertiaryColor, m_subtextColor, m_codeBgColor);
}
