"""Apply the ToDo sheet's space/board choices to the shared dashboard store."""
import datetime
import fcntl
import json
import os
from pathlib import Path
import sys
import tempfile
import uuid


def assign(data, task_id, choices):
    task = {"type": "task", "id": task_id}
    meta = data.setdefault("taskMeta", {}).setdefault(task_id, {"status": "todo"})
    if "spaceId" in choices:
        space_id = choices["spaceId"]
        if space_id and not any(s["id"] == space_id for s in data.get("spaces", [])):
            raise ValueError("Unknown space")
        previous = {"type": "space", "id": meta.get("spaceId")}
        if previous["id"] and previous["id"] != space_id:
            for space in data.get("spaces", []):
                if space["id"] == previous["id"]:
                    space["steps"] = [s for s in space.get("steps", []) if s.get("taskId") != task_id]
        links = data.setdefault("links", [])
        links[:] = [edge for edge in links if not (
            (edge["a"] == task and edge["b"] == previous) or
            (edge["b"] == task and edge["a"] == previous))]
        meta["spaceId"] = space_id or None
        space = {"type": "space", "id": space_id}
        if space_id and not any(task in (e["a"], e["b"]) and space in (e["a"], e["b"]) for e in links):
            links.append({"id": "ln_" + uuid.uuid4().hex, "a": task, "b": space,
                          "createdAt": datetime.datetime.now(datetime.timezone.utc).isoformat()})
    if "boardId" in choices:
        board_id = choices["boardId"]
        if board_id and not any(b["id"] == board_id for b in data.get("boards", [])):
            raise ValueError("Unknown board")
        meta["boardId"] = board_id or None
        for board in data.get("boards", []):
            order = board.setdefault("order", {})
            for ids in order.values():
                ids[:] = [i for i in ids if i != task_id]
            if board["id"] == board_id:
                order.setdefault(meta.get("status", "todo"), []).append(task_id)


def main(path, task_id, choices):
    with path.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = json.loads(path.read_text())
        assign(data, task_id, json.loads(choices))
        with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as out:
            json.dump(data, out, ensure_ascii=False, indent=1)
        os.replace(out.name, path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), *sys.argv[2:])
