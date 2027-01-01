pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

Process {
    id: proc

    signal finished(string output)

    property list<var> sequence: []
    property int index: 0
    property int _runId: 0
    property bool _streamDone: false
    property bool _exited: false
    property string _lastOutput: ""

    // Runs a sequence of command and functions
    function runSequence(seq) {
        if (seq.length == 0)
            return;
        _runId += 1;
        sequence = seq;
        _streamDone = false;
        _exited = false;
        _lastOutput = "";
        running = false;
        index = -1;
        step();
    }

    function _tryAdvance(runId) {
        if (runId !== _runId || !_streamDone || !_exited)
            return;
        _streamDone = false;
        _exited = false;
        const out = _lastOutput;
        _lastOutput = "";
        Qt.callLater(() => {
            if (runId === proc._runId)
                proc.step(out);
        });
    }

    function step(output) {
        index++;
        if (index >= sequence.length) {
            finished(output);
            return;
        }
        const nextItem = sequence[index];
        if (typeof nextItem === "function") {
            const nextOutput = nextItem(output);
            step(nextOutput);
        } else {
            // If empty command then not set; this allows setting it with previous function
            if (nextItem.length > 0)
                command = nextItem;
            _streamDone = false;
            _exited = false;
            _lastOutput = "";
            running = true;
        }
    }

    stdout: StdioCollector {
        onStreamFinished: {
            const id = proc._runId;
            proc._lastOutput = text;
            proc._streamDone = true;
            proc._tryAdvance(id);
        }
    }

    onExited: {
        const id = proc._runId;
        proc._exited = true;
        proc._tryAdvance(id);
    }
}
