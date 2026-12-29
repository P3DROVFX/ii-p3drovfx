pragma Singleton
import QtQuick
QtObject {
    property bool manualRefreshPending: false
    property bool forecastLoading: false
    property bool useUSCS: false
    property var data: ({temp: "27°C", city: "Salvador", wDesc: "Poucas nuvens", wCode: 116, humidity: "68%", wind: "12 km/h", sunrise: "05:28", sunset: "18:02"})
    property var forecastData: [
        {date: "2026-12-28", maxC: 28, minC: 20, code: 116},
        {date: "2026-12-29", maxC: 32, minC: 24, code: 113},
        {date: "2026-12-30", maxC: 30, minC: 23, code: 116},
        {date: "2026-12-31", maxC: 27, minC: 21, code: 296},
        {date: "2027-01-01", maxC: 29, minC: 22, code: 119},
        {date: "2027-01-02", maxC: 27, minC: 21, code: 296},
        {date: "2027-01-03", maxC: 29, minC: 22, code: 119}
    ]
    property int refreshes: 0
    signal refreshFailed(string reason)
    signal dataRefreshed()
    function refreshManually() { refreshes++; manualRefreshPending = true }
}
