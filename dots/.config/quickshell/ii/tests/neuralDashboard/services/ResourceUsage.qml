pragma Singleton
import QtQuick
QtObject {
    property real cpuUsage: 0.39
    property real cpuTemp: 56
    property real memoryUsedPercentage: 0.71
    property real memoryUsed: 11911823
    property real memoryTotal: 16777216
    property real diskUsedPercentage: 0.58
    property real diskUsed: 580000000000
    property real diskTotal: 1000000000000
    property string gpuVendor: "nvidia"
    property real gpuUsage: 0.24
    property real gpuTemp: 45
    property real swapUsedPercentage: 0.18
    property real swapUsed: 1509950
    property real swapTotal: 8388608
    property var cpuUsageHistory: [0.23,0.31,0.22,0.18,0.63,0.36,0.33,0.36,0.43,0.66,0.54,0.85,0.44,0.21,0.27,0.33,0.51,0.28,0.27,0.30,0.39]
    property var memoryUsageHistory: [0.44,0.45,0.46,0.51,0.62,0.63,0.63,0.65,0.74,0.69,0.71]
    property var swapUsageHistory: []
    property var requests: ({history: 0, gpu: 0, disk: 0, temperature: 0, swap: 0})
    function kbToGbString(kb) { return (kb / 1048576).toFixed(1) + " GB" }
    function requestMetric(name, on) { requests[name] += on ? 1 : -1 }
    function requestGpuMonitoring(on) { requestMetric("gpu", on) }
}
