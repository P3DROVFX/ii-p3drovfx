"""Contracts and worker tests for File Manager live transfer notifications."""

from pathlib import Path
import json
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class FileTransferIpcOrderingContractTests(unittest.TestCase):
    def test_transfer_service_serializes_shell_ipc_calls(self):
        src = read("apps/services/TransferService.qml")
        self.assertIn("id: shellIpcProc", src)
        self.assertIn("function _enqueueShellIpc", src)
        self.assertIn("function _pumpShellIpc", src)
        self.assertIn("seq: ++root._ipcSeq", src)
        # Normal progress/finish pushes go through the ordered queue, not racing execDetached calls.
        push_progress = src.split("function _pushShellProgress")[1].split("function _pushShellFinish")[0]
        push_finish = src.split("function _pushShellFinish")[1].split("function _baseName")[0]
        self.assertNotIn("Quickshell.execDetached", push_progress)
        self.assertNotIn("Quickshell.execDetached", push_finish)
        self.assertIn("root._enqueueShellIpc", push_progress)
        self.assertIn("root._enqueueShellIpc", push_finish)

    def test_transfer_service_clears_shell_live_notif_on_shutdown_and_unexpected_exit(self):
        src = read("apps/services/TransferService.qml")
        shutdown_fn = src.split("function shutdown()")[1].split("function _handleLine")[0]
        self.assertIn('"fileTransfer", "finish"', shutdown_fn)
        self.assertIn('state: "cleared"', shutdown_fn)

        on_exited = src.split("id: workerProc")[1].split("id: shellIpcProc")[0]
        self.assertIn("root._shellActiveJobs[id]", on_exited)
        self.assertIn('root._pushShellFinish(j, "cleared"', on_exited)

    def test_progress_service_rejects_late_updates_after_finish(self):
        src = read("services/ProgressService.qml")
        self.assertIn("property var _fmFinishedIds: ({})", src)
        self.assertIn("property var _fmLastSeq: ({})", src)

        ipc_block = src.split('target: "fileTransfer"')[1]
        update_fn = ipc_block.split("function update(")[1].split("function finish(")[0]
        finish_fn = ipc_block.split("function finish(")[1]

        self.assertIn("root._fmFinishedIds[id] !== undefined", update_fn)
        self.assertIn("seq <= prevSeq", update_fn)
        self.assertIn("nextFin[id] = now", finish_fn)
        self.assertIn("root._clearFmLiveNotification(id)", finish_fn)


class TransferWorkerSmallFileTests(unittest.TestCase):
    def test_small_file_copy_emits_progress_then_done(self):
        worker = ROOT / "scripts/filemanager/transfer_worker.py"
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            src_file = tmp_path / "tiny.txt"
            dest_dir = tmp_path / "dest"
            dest_dir.mkdir()
            src_file.write_text("hello", encoding="utf-8")

            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-u",
                    str(worker),
                    "--op",
                    "copy",
                    "--paths-json",
                    json.dumps([str(src_file)]),
                    "--dest",
                    str(dest_dir),
                ],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                proc.wait(timeout=10)
                stdout = proc.stdout.read() if proc.stdout else ""
                stderr = proc.stderr.read() if proc.stderr else ""
            finally:
                if proc.stdin:
                    proc.stdin.close()
                if proc.stdout:
                    proc.stdout.close()
                if proc.stderr:
                    proc.stderr.close()
            self.assertEqual(proc.returncode, 0, stderr)
            events = [json.loads(line) for line in stdout.splitlines() if line.strip()]
            self.assertGreaterEqual(len(events), 2)
            self.assertEqual(events[0]["event"], "progress")
            self.assertEqual(events[-1]["event"], "done")
            self.assertTrue((dest_dir / "tiny.txt").is_file())


if __name__ == "__main__":
    unittest.main()
