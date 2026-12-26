#!/usr/bin/env python3
"""Tests for scripts/video/library.py using tiny ffmpeg-generated videos in a temp HOME."""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

LIB_SCRIPT = Path(__file__).resolve().parent.parent / "video" / "library.py"


def _make_tiny_video(path: Path, duration: float = 3.0, color: str = "blue"):
    cmd = [
        "ffmpeg", "-y", "-v", "error",
        "-f", "lavfi", "-i", f"color=c={color}:s=160x120:d={duration}:r=10",
        "-c:v", "libx264", "-pix_fmt", "yuv420p",
        str(path),
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        cmd_fallback = [
            "ffmpeg", "-y", "-v", "error",
            "-f", "lavfi", "-i", f"color=c={color}:s=160x120:d={duration}:r=10",
            "-c:v", "mpeg4",
            str(path),
        ]
        subprocess.run(cmd_fallback, check=True)


class TestVideoLibrary(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="ii-video-libtest-")
        self.root = Path(self.tmp.name)
        self.home = self.root / "home"
        self.videos = self.home / "Videos"
        self.cache = self.root / "cache"
        self.videos.mkdir(parents=True)
        self.cache.mkdir(parents=True)
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "XDG_CACHE_HOME": str(self.cache),
            "XDG_CONFIG_HOME": str(self.root / "config"),
            "XDG_STATE_HOME": str(self.root / "state"),
        }
        (self.root / "config").mkdir(parents=True)
        (self.root / "config" / "user-dirs.dirs").write_text(
            f'XDG_VIDEOS_DIR="{self.videos}"\n', encoding="utf-8"
        )

    def tearDown(self):
        self.tmp.cleanup()

    def _run(self, *args, stdin_text=None, stdin_bytes=None):
        if stdin_bytes is not None:
            r = subprocess.run(
                [sys.executable, str(LIB_SCRIPT), *args],
                env=self.env,
                input=stdin_bytes,
                capture_output=True,
                timeout=30,
            )
            r.stdout = r.stdout.decode("utf-8", "surrogateescape")
            r.stderr = r.stderr.decode("utf-8", "surrogateescape")
            return r
        return subprocess.run(
            [sys.executable, str(LIB_SCRIPT), *args],
            env=self.env,
            input=stdin_text,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def test_scan_json_ndjson_and_check_mtimes(self):
        self.assertIsNotNone(shutil.which("ffmpeg"), "ffmpeg required")
        _make_tiny_video(self.videos / "ep 2.mp4", 2.0, "red")
        _make_tiny_video(self.videos / "ep 10.mp4", 2.0, "green")
        (self.videos / "notes.txt").write_text("not a video")
        (self.videos / "photo.jpg").write_bytes(b"\xff\xd8\xff\xd9")

        r = self._run("scan")
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(len(data["items"]), 2)
        for it in data["items"]:
            for k in ("path", "title", "folder", "mtime", "size", "dur", "w", "h", "thumb"):
                self.assertIn(k, it)

        # Unchanged check-mtimes short-circuits
        r2 = self._run("scan", "--check-mtimes", json.dumps(data["folderMtimes"]))
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertTrue(json.loads(r2.stdout).get("unchanged"))

        # NDJSON output
        r3 = self._run("scan", "--format", "ndjson")
        self.assertEqual(r3.returncode, 0, r3.stderr)
        lines = [json.loads(l) for l in r3.stdout.strip().splitlines() if l.strip()]
        self.assertEqual(len(lines), 2)

    def test_siblings_natural_order(self):
        for name in ("ep 10.mp4", "ep 2.mp4", "ep 1.mp4", "Épisode 3.mp4"):
            _make_tiny_video(self.videos / name, 1.0, "blue")
        r = self._run("siblings", "--path", str(self.videos / "ep 2.mp4"))
        self.assertEqual(r.returncode, 0, r.stderr)
        names = [os.path.basename(it["path"]) for it in json.loads(r.stdout)["items"]]
        self.assertEqual(names, ["ep 1.mp4", "ep 2.mp4", "ep 10.mp4", "Épisode 3.mp4"])

    def test_thumbs_streaming_and_shared_cache(self):
        v1 = self.videos / "sample.mp4"
        v2 = self.videos / "line\nbreak.mp4"
        _make_tiny_video(v1, 4.0, "yellow")
        _make_tiny_video(v2, 2.0, "cyan")
        payload = f"{v1}\0{v2}\0".encode("utf-8")
        r = self._run("thumbs", stdin_bytes=payload)
        self.assertEqual(r.returncode, 0, r.stderr)
        results = [json.loads(line) for line in r.stdout.strip().splitlines() if line.strip()]
        self.assertEqual(len(results), 2, results)
        results.sort(key=lambda r: r["path"] != str(v1))  # They come as they get ready.
        res = results[0]
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["w"], 160)
        self.assertEqual(res["h"], 120)
        self.assertGreaterEqual(res["dur"], 3)
        self.assertTrue(results[1]["ok"], results[1])
        self.assertEqual(results[1]["path"], str(v2))

        # Same folder as the Gallery, another key: its thumbnails may be black and ignore covers
        st = os.stat(v1)
        expected_key = hashlib.sha1(f"ii-video-1:{v1}:{int(st.st_mtime)}".encode("utf-8", "ignore")).hexdigest()
        expected_thumb = self.cache / "quickshell" / "gallery_thumbs" / f"{expected_key}.jpg"
        self.assertEqual(res["thumb"], str(expected_thumb))
        self.assertTrue(expected_thumb.is_file())
        self.assertTrue((Path(str(expected_thumb) + ".meta")).is_file())

    def _thumb(self, path):
        out = subprocess.run([sys.executable, str(LIB_SCRIPT), "thumbs"], input=str(path).encode() + b"\0",
                             capture_output=True, env=self.env, timeout=30)
        res = json.loads(out.stdout)
        self.assertTrue(res["ok"], out.stderr)
        raw = subprocess.run(["ffmpeg", "-v", "error", "-i", res["thumb"], "-vf", "scale=32:18", "-f", "rawvideo",
                              "-pix_fmt", "rgb24", "pipe:1"], capture_output=True, timeout=10).stdout
        px = [raw[i:i + 3] for i in range(0, len(raw), 3)]
        return res, px

    def _ffmpeg(self, *args):
        subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, args)], check=True, timeout=30)

    def test_scan_reports_folder_pictures_but_not_adverts(self):
        for name in ("Show/Folder.jpg", "Show/ad.jpg", "Other/WWW.SITE.COM.jpg"):
            pic = self.videos / name
            pic.parent.mkdir(exist_ok=True)
            pic.write_bytes(b"x")
        r = self._run("scan", "--folders-json", json.dumps([str(self.videos)]))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(json.loads(r.stdout)["folderCovers"], {str(self.videos / "Show"): str(self.videos / "Show/Folder.jpg")})

    def test_damaged_video_is_reported_quickly_without_a_made_up_length(self):
        v = self.videos / "cut.mp4"
        _make_tiny_video(v, 4.0)
        data = v.read_bytes()
        v.write_bytes(data[len(data) // 3:len(data) // 2])
        r = self._run("thumbs", stdin_bytes=str(v).encode() + b"\0")
        res = json.loads(r.stdout)
        self.assertEqual((res["ok"], res["thumb"], res["dur"], res["w"]), (False, "", 0, 0))

    def test_formats_named_in_the_app_are_the_ones_accepted(self):
        sys.path.insert(0, str(LIB_SCRIPT.parent))
        import library
        js = (LIB_SCRIPT.parents[2] / "apps/video/logic/VideoUtils.js").read_text(encoding="utf-8")
        for name, accepted in (("SUBTITLE_FORMATS", library.SUBTITLE_EXTS), ("AUDIO_FORMATS", library.AUDIO_EXTS)):
            shown = json.loads(js.split(f"var {name} = ", 1)[1].split(";", 1)[0])
            self.assertEqual(["*." + ext for ext in shown], list(accepted))

    def test_black_start_is_skipped(self):
        # Black for the first 45 % of the video, where a fixed position used to land.
        v = self.root / "dark start.mp4"
        self._ffmpeg("-f", "lavfi", "-i", "color=black:s=320x180:r=10:d=18", "-f", "lavfi", "-i",
                     "testsrc=s=320x180:r=10:d=22", "-filter_complex", "[0][1]concat=n=2", "-g", "10", v)
        _, px = self._thumb(v)
        self.assertGreater(sum(sum(p) for p in px) / len(px) / 3, 40)

    def test_embedded_and_sidecar_covers(self):
        red = self.root / "cover.jpg"
        blue = self.root / "side.png"
        self._ffmpeg("-f", "lavfi", "-i", "color=red:s=400x575", "-frames:v", "1", red)
        self._ffmpeg("-f", "lavfi", "-i", "color=blue:s=640x360", "-frames:v", "1", blue)
        v = self.root / "with cover.mkv"
        self._ffmpeg("-f", "lavfi", "-i", "color=green:s=320x180:r=10:d=5", "-attach", red,
                     "-metadata:s:t", "mimetype=image/jpeg", v)
        res, px = self._thumb(v)
        r, g, b = px[len(px) // 2 + 16]
        self.assertTrue(r > 180 and g < 60 and b < 60, (r, g, b))
        self.assertEqual((res["w"], res["h"], res["cover"]), (320, 180, True))
        side = self.root / "side.mp4"
        self._ffmpeg("-f", "lavfi", "-i", "color=green:s=320x180:r=10:d=5", side)
        r, g, b = self._thumb(side)[1][100]
        self.assertTrue(b > 180 and r < 60, (r, g, b))

    def test_thumbs_answers_while_input_stays_open(self):
        v = self.root / "one.mp4"
        self._ffmpeg("-f", "lavfi", "-i", "testsrc=s=320x180:r=10:d=3", v)
        proc = subprocess.Popen([sys.executable, str(LIB_SCRIPT), "thumbs"], stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, env=self.env)
        try:
            for path in (v, self.root / "absent.mp4"):
                proc.stdin.write(str(path).encode() + b"\0")
                proc.stdin.flush()
                self.assertEqual(json.loads(proc.stdout.readline())["path"], str(path))
            proc.stdin.close()
            self.assertEqual(proc.wait(timeout=10), 0)
        finally:
            proc.stdout.close()
            proc.kill()
            proc.wait()

    def test_prune_only_own_files_oldest_first_and_stamp(self):
        cdir = self.cache / "quickshell" / "gallery_thumbs"
        cdir.mkdir(parents=True)
        old_jpg = cdir / ("a" * 40 + ".jpg")
        new_jpg = cdir / ("b" * 40 + ".jpg")
        foreign = cdir / "keep_me.txt"
        old_jpg.write_bytes(b"x" * 700_000)
        new_jpg.write_bytes(b"y" * 700_000)
        foreign.write_bytes(b"z" * 700_000)
        now = time.time()
        os.utime(old_jpg, (now - 100, now - 100))
        os.utime(new_jpg, (now, now))

        r = self._run("prune", "--max-mb", "1.0", "--cache-dir", str(cdir), "--if-older-than-sec", "86400")
        self.assertEqual(r.returncode, 0, r.stderr)
        res = json.loads(r.stdout)
        self.assertEqual(res["removed"], 1)
        self.assertFalse(old_jpg.exists())
        self.assertTrue(new_jpg.exists())
        self.assertTrue(foreign.exists())

        stamp = cdir / ".ii-video-prune-stamp"
        self.assertTrue(stamp.is_file())

        # Second call within a day skips pruning
        r2 = self._run("prune", "--max-mb", "0.1", "--cache-dir", str(cdir), "--if-older-than-sec", "86400")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        res2 = json.loads(r2.stdout)
        self.assertTrue(res2.get("skipped"))
        self.assertTrue(new_jpg.exists())

        # Backdate stamp > 1 day and verify prune runs again
        os.utime(stamp, (now - 90000, now - 90000))
        r3 = self._run("prune", "--max-mb", "0.1", "--cache-dir", str(cdir), "--if-older-than-sec", "86400")
        self.assertEqual(r3.returncode, 0, r3.stderr)
        res3 = json.loads(r3.stdout)
        self.assertFalse(res3.get("skipped", False))
        self.assertFalse(new_jpg.exists())

    def test_expand_dir_natural_order_subfolders_and_empty(self):
        direct = self.root / "direct"
        sub = direct / "sub"
        sub.mkdir(parents=True)
        for name in ("ep 10.mp4", "ep 2.mp4", "ep 1.mp4"):
            _make_tiny_video(direct / name, 1.0, "blue")
        _make_tiny_video(sub / "ignored.mp4", 1.0, "red")

        r = self._run("expand", str(direct))
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertTrue(data["hadDirs"])
        self.assertEqual(data["emptyDirs"], [])
        names = [os.path.basename(it["path"]) for it in data["items"]]
        self.assertEqual(names, ["ep 1.mp4", "ep 2.mp4", "ep 10.mp4"])

        # Bound with --max-items
        rb = self._run("expand", "--max-items", "2", str(direct))
        self.assertEqual(rb.returncode, 0, rb.stderr)
        self.assertEqual(len(json.loads(rb.stdout)["items"]), 2)

        # Subfolders walked only when the folder itself has no video
        nested = self.root / "nested"
        (nested / "season1").mkdir(parents=True)
        _make_tiny_video(nested / "season1" / "b.mp4", 1.0, "green")
        _make_tiny_video(nested / "season1" / "a.mp4", 1.0, "yellow")
        rn = self._run("expand", str(nested))
        self.assertEqual(rn.returncode, 0, rn.stderr)
        nnames = [os.path.basename(it["path"]) for it in json.loads(rn.stdout)["items"]]
        self.assertEqual(nnames, ["a.mp4", "b.mp4"])

        # Empty folder reports emptyDirs and zero items
        empty = self.root / "empty_dir"
        empty.mkdir()
        (empty / "readme.txt").write_text("hi")
        re_res = self._run("expand", str(empty))
        self.assertEqual(re_res.returncode, 0, re_res.stderr)
        edata = json.loads(re_res.stdout)
        self.assertTrue(edata["hadDirs"])
        self.assertEqual(edata["items"], [])
        self.assertEqual(edata["emptyDirs"], [str(empty)])

    def test_scan_recursive_symlink_loop_hidden_and_truncated(self):
        custom = self.root / "custom_root"
        deep = custom / "Season 1" / "Extras"
        hidden = custom / ".hidden"
        deep.mkdir(parents=True)
        hidden.mkdir(parents=True)
        _make_tiny_video(custom / "top.mp4", 1.0, "blue")
        _make_tiny_video(deep / "bonus.mp4", 1.0, "green")
        _make_tiny_video(hidden / "secret.mp4", 1.0, "red")
        # Symlink loop pointing back to parent
        os.symlink(str(custom), str(custom / "Season 1" / "loop"))

        r = self._run("scan", "--folders-json", json.dumps([str(custom)]))
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        names = sorted(os.path.basename(it["path"]) for it in data["items"])
        self.assertEqual(names, ["bonus.mp4", "top.mp4"])
        self.assertFalse(data["truncated"])
        self.assertEqual(data["totalCount"], 2)

        # Truncation flag when --max-items cuts the list
        rt = self._run("scan", "--folders-json", json.dumps([str(custom)]), "--max-items", "1")
        self.assertEqual(rt.returncode, 0, rt.stderr)
        tdata = json.loads(rt.stdout)
        self.assertEqual(len(tdata["items"]), 1)
        self.assertTrue(tdata["truncated"])
        self.assertEqual(tdata["totalCount"], 2)

        # mtime check notices a new subfolder
        prev_mtimes = data["folderMtimes"]
        new_sub = custom / "Season 2"
        time.sleep(0.05)
        new_sub.mkdir()
        _make_tiny_video(new_sub / "ep1.mp4", 1.0, "yellow")
        rm = self._run("scan", "--folders-json", json.dumps([str(custom)]), "--check-mtimes", json.dumps(prev_mtimes))
        self.assertEqual(rm.returncode, 0, rm.stderr)
        mdata = json.loads(rm.stdout)
        self.assertFalse(mdata.get("unchanged", False))
        self.assertEqual(mdata["totalCount"], 3)


if __name__ == "__main__":
    unittest.main()
