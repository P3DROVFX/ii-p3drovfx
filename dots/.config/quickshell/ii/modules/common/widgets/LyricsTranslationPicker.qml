pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.services

StyledComboBox {
    id: root

    Accessible.name: Translation.tr("Lyrics translation")
    buttonIcon: "translate"
    textRole: "label"
    valueRole: "code"
    model: [{ label: Translation.tr("Off"), code: "" }].concat([
        ["Afrikaans", "af"], ["Bahasa Indonesia", "id"], ["Bahasa Melayu", "ms"],
        ["Bosanski", "bs"], ["Català", "ca"], ["Čeština", "cs"], ["Cymraeg", "cy"],
        ["Dansk", "da"], ["Deutsch", "de"], ["Eesti", "et"], ["English", "en"],
        ["Español", "es"], ["Euskara", "eu"], ["Filipino", "tl"], ["Français", "fr"],
        ["Gaeilge", "ga"], ["Galego", "gl"], ["Hrvatski", "hr"], ["Íslenska", "is"],
        ["Italiano", "it"], ["Latviešu", "lv"], ["Lietuvių", "lt"], ["Magyar", "hu"],
        ["Nederlands", "nl"], ["Norsk", "no"], ["Polski", "pl"],
        ["Português (Brasil)", "pt-BR"], ["Português (Portugal)", "pt-PT"],
        ["Română", "ro"], ["Shqip", "sq"], ["Slovenčina", "sk"], ["Slovenščina", "sl"],
        ["Suomi", "fi"], ["Svenska", "sv"], ["Tiếng Việt", "vi"], ["Türkçe", "tr"],
        ["Ελληνικά", "el"], ["Български", "bg"], ["Русский", "ru"], ["Српски", "sr"],
        ["Українська", "uk"], ["עברית", "he"], ["العربية", "ar"], ["فارسی", "fa"],
        ["اردو", "ur"], ["हिन्दी", "hi"], ["বাংলা", "bn"], ["தமிழ்", "ta"],
        ["ไทย", "th"], ["한국어", "ko"], ["中文（简体）", "zh-CN"],
        ["中文（繁體）", "zh-TW"], ["日本語", "ja"]
    ].map(entry => ({ label: entry[0], code: entry[1] })))

    currentIndex: Math.max(0, indexOfValue(Config.options.background.mediaMode.lyricsTranslationLanguage))
    onActivated: index => Config.options.background.mediaMode.lyricsTranslationLanguage = valueAt(index)
}
