pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import QtMultimedia

Item {
    function play() {
        click.play();
    }
    SoundEffect {
        id: click
        source: "file://" + Quickshell.shellPath("assets/calculator-click.wav")
        volume: 0.25
    }
}
