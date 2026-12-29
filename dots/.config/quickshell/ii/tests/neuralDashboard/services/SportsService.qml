pragma Singleton
import QtQuick
QtObject {
    property bool apiEnabled: true
    property int subscribers: 0
    property bool loading: false
    property var match: ({
        name: "Bahia x Vitória", league: "Brasileirão", state: "in", status: "68'",
        home: { name: "Bahia", score: "2" }, away: { name: "Vitória", score: "1" },
        link: "https://www.example.org/", lastPlay: "Gol de Ademir · 68′"
    })
    property var allGames: [match, Object.assign({}, match, {state: "pre", date: "2026-12-29T19:45:00", status: "19:45"})]
    property int gameIndex: 0
    property var currentGame: allGames[gameIndex] ?? null
    function compactMatchStatus(status, state) { return status }
    function nextGame() { gameIndex = (gameIndex + 1) % allGames.length }
    function acquireWidgetSubscriber() { subscribers++ }
    function releaseWidgetSubscriber() { subscribers-- }
}
