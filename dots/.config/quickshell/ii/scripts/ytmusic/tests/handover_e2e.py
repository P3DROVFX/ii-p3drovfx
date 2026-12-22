"""The backend changes owner without stopping (op "detach"), as when the app goes to the tray. Offline."""
import json
import os
import socket
import subprocess
import tempfile
from pathlib import Path

MUSIC = Path(__file__).resolve().parents[1] / "music"
home = tempfile.TemporaryDirectory()
env = {**os.environ, "XDG_RUNTIME_DIR": home.name, "XDG_STATE_HOME": home.name, "XDG_CACHE_HOME": home.name,
       "XDG_CONFIG_HOME": home.name, "XDG_DATA_HOME": home.name, "II_MUSIC_SOURCES_CRED_BACKEND": "file"}


def start():
    return subprocess.Popen([MUSIC], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)


def ask(out, answers, **req):
    out.write(json.dumps(req) + "\n")
    out.flush()
    return until(answers, lambda m: m.get("id") == req["id"])


def until(answers, wanted):
    for line in answers:
        if wanted(msg := json.loads(line)):
            return msg
    raise AssertionError("the backend closed its output")


app = start()
assert "result" in ask(app.stdin, app.stdout, id=1, op="status")
path = ask(app.stdin, app.stdout, id=2, op="detach")["result"]["socket"]
assert os.stat(path).st_uid == os.getuid()
with socket.socket(socket.AF_UNIX) as link:
    link.settimeout(20)
    link.connect(path)
    until(app.stdout, lambda m: m.get("event") == "detached")
    link.sendall(b'{"id":3,"op":"status"}\n')      # waits for the old owner to leave
    app.stdin.close()
    answers = link.makefile("r")
    seen = [json.loads(answers.readline()) for _ in range(2)]
    assert seen[0] == {"event": "attached"} and seen[1]["id"] == 3 and "result" in seen[1], seen
    # And on to a third one.
    second = ask(link.makefile("w"), answers, id=4, op="detach")["result"]["socket"]
    third = socket.socket(socket.AF_UNIX)
    third.settimeout(20)
    third.connect(second)
    until(answers, lambda m: m.get("event") == "detached")
    answers.close()
    link.shutdown(socket.SHUT_RDWR)
with third:
    answers = third.makefile("r")
    until(answers, lambda m: m.get("event") == "attached")
    assert "result" in ask(third.makefile("w"), answers, id=5, op="status")
    answers.close()
    third.shutdown(socket.SHUT_RDWR)
app.wait(15)
assert not list(Path(home.name).glob("ii-music-*.sock"))
print("handover OK")
