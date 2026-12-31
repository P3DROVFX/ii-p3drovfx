"""Unit tests for scripts/hyprland/cursor_studio.py."""

from __future__ import annotations

import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

from PIL import Image, ImageDraw

SCRIPTS_DIR = Path(__file__).resolve().parent.parent / "hyprland"
sys.path.insert(0, str(SCRIPTS_DIR))

import cursor_studio as cs  # noqa: E402
import cursor_pictures as cp  # noqa: E402


def make_cur_bytes(img: Image.Image, hotspot_x: int, hotspot_y: int, as_png: bool = False) -> bytes:
    rgba = img.convert("RGBA")
    w, h = rgba.size
    if as_png:
        buf = io.BytesIO()
        rgba.save(buf, "PNG")
        payload = buf.getvalue()
    else:
        hdr = struct.pack("<IiiHHIIiiII", 40, w, h * 2, 1, 32, 0, 0, 0, 0, 0, 0)
        xor_rows = bytearray()
        for y in range(h - 1, -1, -1):
            for x in range(w):
                r, g, b, a = rgba.getpixel((x, y))
                xor_rows += bytes((b, g, r, a))
        and_stride = ((w + 31) // 32) * 4
        and_mask = bytes(and_stride * h)
        payload = hdr + bytes(xor_rows) + and_mask

    file_hdr = struct.pack("<HHH", 0, 2, 1)
    entry = struct.pack("<BBBBHHII", w if w < 256 else 0, h if h < 256 else 0, 0, 0, hotspot_x, hotspot_y, len(payload), 22)
    return file_hdr + entry + payload


def make_ani_bytes(frames: list[tuple[Image.Image, int, int]], rates_jiffies: list[int]) -> bytes:
    icon_chunks = bytearray()
    for img, hx, hy in frames:
        cur = make_cur_bytes(img, hx, hy, as_png=False)
        icon_chunks += b"icon" + struct.pack("<I", len(cur)) + cur
        if len(cur) & 1:
            icon_chunks += b"\x00"

    list_payload = b"fram" + bytes(icon_chunks)
    list_chunk = b"LIST" + struct.pack("<I", len(list_payload)) + list_payload

    anih_payload = struct.pack("<9I", 36, len(frames), len(rates_jiffies), frames[0][0].width, frames[0][0].height, 32, 1, 6, 1)
    anih_chunk = b"anih" + struct.pack("<I", len(anih_payload)) + anih_payload

    rate_payload = struct.pack(f"<{len(rates_jiffies)}I", *rates_jiffies)
    rate_chunk = b"rate" + struct.pack("<I", len(rate_payload)) + rate_payload

    acon_body = b"ACON" + anih_chunk + rate_chunk + list_chunk
    return b"RIFF" + struct.pack("<I", len(acon_body)) + acon_body


def parse_xcursor_chunks(data: bytes) -> list[dict]:
    magic, hdr_size, version, ntoc = struct.unpack_from("<4sIII", data, 0)
    assert magic == b"Xcur", f"bad magic {magic!r}"
    assert hdr_size == 16 and version == 0x10000
    chunks = []
    for i in range(ntoc):
        kind, subtype, offset = struct.unpack_from("<III", data, 16 + i * 12)
        if kind != 0xFFFD0002:
            continue
        _ihdr, _ck, nominal, _ver, w, h, hx, hy, delay = struct.unpack_from("<IIIIIIIII", data, offset)
        chunks.append({
            "size": nominal,
            "w": w,
            "h": h,
            "hx": hx,
            "hy": hy,
            "delay": delay,
            "pixels": data[offset + 36:offset + 36 + w * h * 4],
        })
    return chunks


class CursorStudioTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ii-cursor-test-"))

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _make_arrow_png(self, path: Path, bg: tuple[int, int, int, int] = (255, 255, 255, 255)) -> Path:
        img = Image.new("RGBA", (64, 64), bg)
        draw = ImageDraw.Draw(img)
        draw.polygon([(8, 6), (8, 50), (22, 38), (38, 54), (44, 48), (28, 32), (46, 30)], fill=(20, 20, 24, 255))
        img.save(path, "PNG")
        return path

    def test_two_image_build_with_bg_remove_and_aliases(self) -> None:
        normal = self._make_arrow_png(self.tmp / "normal.png")
        pointer = Image.new("RGBA", (64, 96), (0, 0, 0, 0))
        draw = ImageDraw.Draw(pointer)
        draw.rectangle([20, 6, 44, 88], fill=(220, 50, 40, 255))
        pointer_path = self.tmp / "pointer.png"
        pointer.save(pointer_path, "PNG")

        out_root = self.tmp / "icons"
        res = cs.build_from_spec({
            "name": "TestTwoImg",
            "inherits": "Adwaita",
            "sizes": [16, 32, 64],
            "bgRemove": "edge-flood",
            "bgTolerance": 25,
            "trimAlpha": True,
            "twoImageExtraPointerAliases": True,
            "formats": ["xcursor", "hyprcursor"],
            "items": [
                {"role": "default", "path": str(normal), "keepHotspot": False, "hotspotX": 0.12, "hotspotY": 0.1},
                {"role": "pointer", "path": str(pointer_path), "keepHotspot": False, "hotspotX": 0.5, "hotspotY": 0.05},
            ],
        }, target_root=out_root)

        self.assertTrue(res["ok"])
        self.assertEqual(res["shapesBuilt"], 2)
        theme_dir = out_root / "TestTwoImg"
        self.assertTrue((theme_dir / "index.theme").is_file())
        self.assertTrue((theme_dir / "cursor.theme").is_file())

        cursors_dir = theme_dir / "cursors"
        self.assertTrue((cursors_dir / "left_ptr").is_file())
        self.assertTrue((cursors_dir / "hand2").is_file())
        for alias in ("default", "arrow", "top_left_arrow"):
            self.assertEqual(os.readlink(cursors_dir / alias), "left_ptr")
        for alias in ("pointer", "hand", "pointing_hand", "grab", "openhand", "link", "dnd-link"):
            self.assertEqual(os.readlink(cursors_dir / alias), "hand2")
        # Ensure zero dangling symlinks.
        for child in cursors_dir.iterdir():
            if child.is_symlink():
                self.assertTrue(child.exists(), f"dangling symlink: {child}")

        # Verify background removal cleared top-left white corner & hotspot is in range.
        chunks = parse_xcursor_chunks((cursors_dir / "left_ptr").read_bytes())
        self.assertEqual([c["size"] for c in chunks], [16, 32, 64])
        c32 = chunks[1]
        self.assertEqual(c32["pixels"][3], 0)  # corner alpha == 0
        self.assertTrue(0 <= c32["hx"] < 32 and 0 <= c32["hy"] < 32)

        # Verify cursor_pictures.py renders previews for the generated theme.
        old_xdg = os.environ.get("XDG_DATA_HOME")
        os.environ["XDG_DATA_HOME"] = str(self.tmp)
        try:
            pics = cp.draw("TestTwoImg", self.tmp / "pic_cache")
        finally:
            if old_xdg is None:
                os.environ.pop("XDG_DATA_HOME", None)
            else:
                os.environ["XDG_DATA_HOME"] = old_xdg
        self.assertIn("left_ptr", pics)
        self.assertIn("hand2", pics)

        # Verify hyprcursor compilation and extraction when hyprcursor-util is installed.
        if shutil.which("hyprcursor-util"):
            self.assertTrue(res["hyprcursor"])
            self.assertTrue((theme_dir / "manifest.hl").is_file())
            self.assertTrue((theme_dir / "hyprcursors" / "left_ptr.hlc").is_file())
            extract_dir = self.tmp / "extracted"
            extract_dir.mkdir()
            proc = subprocess.run(
                ["hyprcursor-util", "--extract", str(theme_dir), "-o", str(extract_dir)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr or proc.stdout)

    def test_animated_gif_preserves_frames_and_delays(self) -> None:
        frames = [
            Image.new("RGBA", (32, 32), (255, 0, 0, 255)),
            Image.new("RGBA", (32, 32), (0, 255, 0, 255)),
            Image.new("RGBA", (32, 32), (0, 0, 255, 255)),
        ]
        gif_path = self.tmp / "spin.gif"
        frames[0].save(gif_path, save_all=True, append_images=frames[1:], duration=[40, 80, 120], loop=0)

        out_root = self.tmp / "icons"
        cs.build_from_spec({
            "name": "TestAnim",
            "sizes": [32],
            "formats": ["xcursor"],
            "items": [{"role": "wait", "path": str(gif_path), "keepHotspot": False, "hotspotX": 0.5, "hotspotY": 0.5}],
        }, target_root=out_root)

        chunks = parse_xcursor_chunks((out_root / "TestAnim" / "cursors" / "watch").read_bytes())
        self.assertEqual(len(chunks), 3)
        self.assertEqual([c["delay"] for c in chunks], [40, 80, 120])

    def test_cur_and_ani_conversion_preserves_hotspots_and_delays(self) -> None:
        im1 = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
        ImageDraw.Draw(im1).ellipse([4, 4, 28, 28], fill=(30, 140, 220, 255))
        im2 = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
        ImageDraw.Draw(im2).ellipse([8, 8, 24, 24], fill=(220, 90, 40, 255))

        cur_dib = self.tmp / "arrow.cur"
        cur_dib.write_bytes(make_cur_bytes(im1, hotspot_x=6, hotspot_y=9, as_png=False))
        cur_png = self.tmp / "link.cur"
        cur_png.write_bytes(make_cur_bytes(im2, hotspot_x=15, hotspot_y=2, as_png=True))
        ani = self.tmp / "busy.ani"
        ani.write_bytes(make_ani_bytes([(im1, 16, 16), (im2, 16, 16)], rates_jiffies=[3, 6]))

        f_dib = cs.parse_cur_bytes(cur_dib.read_bytes())[0]
        self.assertEqual((f_dib.hotspot_x, f_dib.hotspot_y), (6, 9))
        f_png = cs.parse_cur_bytes(cur_png.read_bytes())[0]
        self.assertEqual((f_png.hotspot_x, f_png.hotspot_y), (15, 2))
        f_ani = cs.parse_ani_bytes(ani.read_bytes())
        self.assertEqual(len(f_ani), 2)
        self.assertEqual([f.delay_ms for f in f_ani], [50, 100])

        out_root = self.tmp / "icons"
        cs.build_from_spec({
            "name": "TestWin",
            "sizes": [32],
            "formats": ["xcursor"],
            "items": [
                {"role": "default", "path": str(cur_dib), "keepHotspot": True},
                {"role": "pointer", "path": str(cur_png), "keepHotspot": True},
                {"role": "wait", "path": str(ani), "keepHotspot": True},
            ],
        }, target_root=out_root)

        c_def = parse_xcursor_chunks((out_root / "TestWin" / "cursors" / "left_ptr").read_bytes())[0]
        self.assertEqual((c_def["hx"], c_def["hy"]), (6, 9))
        c_ptr = parse_xcursor_chunks((out_root / "TestWin" / "cursors" / "hand2").read_bytes())[0]
        self.assertEqual((c_ptr["hx"], c_ptr["hy"]), (15, 2))
        c_wait = parse_xcursor_chunks((out_root / "TestWin" / "cursors" / "watch").read_bytes())
        self.assertEqual([c["delay"] for c in c_wait], [50, 100])

    def test_inf_parser_utf16_and_zip_traversal_blocked(self) -> None:
        pack = self.tmp / "pack"
        pack.mkdir()
        normal_cur = pack / "Alpha.cur"
        link_cur = pack / "Beta.cur"
        im = Image.new("RGBA", (32, 32), (20, 20, 20, 255))
        normal_cur.write_bytes(make_cur_bytes(im, 1, 2))
        link_cur.write_bytes(make_cur_bytes(im, 4, 5))

        inf_text = (
            "[Version]\r\nsignature=\"$CHICAGO$\"\r\n"
            "[Strings]\r\n"
            "normal = \"Alpha.cur\"\r\n"
            "link = \"Beta.cur\"\r\n"
            "[Scheme.Cur]\r\n"
            "%normal%\r\n"
            + "\r\n" * 13
            + "%link%\r\n"
        )
        # Write UTF-16LE with BOM, common on Windows packs.
        inf_path = pack / "Install.inf"
        inf_path.write_bytes(inf_text.encode("utf-16"))
        aliases = cs.load_aliases()
        parsed = cs.parse_windows_inf(inf_path, aliases)
        self.assertEqual(parsed["default"].name, "Alpha.cur")
        self.assertEqual(parsed["pointer"].name, "Beta.cur")

        # Zip traversal must be blocked.
        evil_zip = self.tmp / "evil.zip"
        with zipfile.ZipFile(evil_zip, "w") as zf:
            zf.writestr("../escape.cur", b"bad")
        with self.assertRaises(ValueError):
            cs.safe_extract_zip(evil_zip, self.tmp / "extract")

    def test_flip_and_rotate_transform_hotspot(self) -> None:
        im = Image.new("RGBA", (40, 40), (200, 0, 0, 255))
        frames = [cs.CursorFrame(image=im, hotspot_x=0, hotspot_y=0, delay_ms=50)]
        _out, hx, hy, _delays = cs.prepare_canvas_frames(frames, (0.0, 0.0), flip_x=True)
        self.assertAlmostEqual(hx, 1.0, places=2)
        self.assertAlmostEqual(hy, 0.0, places=2)

        _out2, hx2, hy2, _delays2 = cs.prepare_canvas_frames(frames, (0.0, 0.0), rotate_deg=90.0)
        self.assertAlmostEqual(hx2, 1.0, places=2)
        self.assertAlmostEqual(hy2, 0.0, places=2)

    def test_remove_blocks_system_directory(self) -> None:
        rc = cs.main(["remove", "Adwaita", "--icons-dir", "/usr/share/icons"])
        self.assertEqual(rc, 1)

    def test_auto_detect_two_cursor_zip_vs_full_pack_zip(self) -> None:
        p1 = self._make_arrow_png(self.tmp / "img1.png")
        p2 = self._make_arrow_png(self.tmp / "img2.png")
        two_zip = self.tmp / "pair.zip"
        with zipfile.ZipFile(two_zip, "w") as zf:
            zf.write(p1, "img1.png")
            zf.write(p2, "img2.png")
        res_two = cs._inspect_resolved_paths([str(two_zip)])
        self.assertEqual(res_two["detectedMode"], "two")
        self.assertEqual({it["role"] for it in res_two["items"]}, {"default", "pointer"})

        p3 = self._make_arrow_png(self.tmp / "wait.png")
        full_zip = self.tmp / "full.zip"
        with zipfile.ZipFile(full_zip, "w") as zf:
            zf.write(p1, "normal.png")
            zf.write(p2, "link.png")
            zf.write(p3, "wait.png")
        res_full = cs._inspect_resolved_paths([str(full_zip)])
        self.assertEqual(res_full["detectedMode"], "pack")
        self.assertEqual({it["role"] for it in res_full["items"]}, {"default", "pointer", "wait"})

    def test_export_and_reimport_portable_cursor_pack(self) -> None:
        n = self._make_arrow_png(self.tmp / "norm.png")
        h = self._make_arrow_png(self.tmp / "hand.png")
        w = self._make_arrow_png(self.tmp / "busy.png")
        pack_zip = self.tmp / "MySharedPack.zip"
        out = cs.export_cursor_pack({
            "name": "MySharedPack",
            "title": "My Shared Pack",
            "author": "Tanishk",
            "comment": "Test shared pack",
            "inherits": "Adwaita",
            "scaling": "nearest",
            "shadow": True,
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.1, "hotspotY": 0.2, "keepHotspot": False},
                {"role": "pointer", "path": str(h), "hotspotX": 0.3, "hotspotY": 0.05, "keepHotspot": False},
                {"role": "wait", "path": str(w), "hotspotX": 0.5, "hotspotY": 0.5, "keepHotspot": False},
            ],
        }, pack_zip)
        self.assertTrue(out["ok"])
        self.assertEqual(out["kind"], "pack")
        with zipfile.ZipFile(pack_zip, "r") as zf:
            manifest = json.loads(zf.read("cursor-pack.json").decode("utf-8"))
            self.assertNotIn(str(self.tmp), json.dumps(manifest))
            self.assertEqual(manifest["author"], "Tanishk")
        reimported = cs._inspect_resolved_paths([str(pack_zip)])
        self.assertEqual(reimported["sourceKind"], "cursor-pack")
        self.assertEqual(reimported["detectedMode"], "pack")
        self.assertEqual(reimported["packMeta"]["author"], "Tanishk")
        self.assertEqual(reimported["packMeta"]["scaling"], "nearest")
        self.assertTrue(reimported["packMeta"]["shadow"])
        by_role = {it["role"]: it for it in reimported["items"]}
        self.assertAlmostEqual(by_role["default"]["hotspotX"], 0.1, places=3)
        self.assertAlmostEqual(by_role["pointer"]["hotspotY"], 0.05, places=3)

    def test_linux_theme_tar_gz_detect_install_and_symlink_guard(self) -> None:
        import tarfile

        built_root = self.tmp / "built"
        n = self._make_arrow_png(self.tmp / "n.png")
        cs.build_from_spec({
            "name": "ReadyTheme",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [{"role": "default", "path": str(n), "keepHotspot": False, "hotspotX": 0, "hotspotY": 0}],
        }, target_root=built_root)

        tgz = self.tmp / "ReadyTheme.tar.gz"
        with tarfile.open(tgz, "w:gz") as tf:
            tf.add(built_root / "ReadyTheme", arcname="ReadyTheme")

        inspected = cs._inspect_resolved_paths([str(tgz)])
        self.assertEqual(inspected["detectedMode"], "linux-theme")
        self.assertTrue(inspected["hasXcursor"])

        install_root = self.tmp / "installed"
        rc = cs.main(["install-theme", inspected["linuxThemeDir"], "--name", "ReadyInstalled", "--out-dir", str(install_root)])
        self.assertEqual(rc, 0)
        self.assertTrue((install_root / "ReadyInstalled" / "cursors" / "left_ptr").is_file())
        self.assertTrue((install_root / "ReadyInstalled" / "cursors" / "default").is_symlink())

        # Escaping symlink in tar must be rejected.
        evil_tar = self.tmp / "evil.tar.gz"
        with tarfile.open(evil_tar, "w:gz") as tf:
            info = tarfile.TarInfo("bad/link")
            info.type = tarfile.SYMTYPE
            info.linkname = "../../../../etc/passwd"
            tf.addfile(info)
        with self.assertRaises(ValueError):
            cs.safe_extract_tar(evil_tar, self.tmp / "evil_out")

    def test_url_normalization_and_ssrf_guard(self) -> None:
        self.assertEqual(
            cs.normalize_cursor_url("https://github.com/user/repo/blob/main/pack.zip"),
            "https://raw.githubusercontent.com/user/repo/main/pack.zip",
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://github.com/user/repo"),
            "https://github.com/user/repo/archive/HEAD.zip",
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://gitlab.com/org/my-cursors/-/blob/main/arrow.cur"),
            "https://gitlab.com/org/my-cursors/-/raw/main/arrow.cur",
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://gitlab.com/org/my-cursors"),
            "https://gitlab.com/org/my-cursors/-/archive/HEAD/my-cursors-HEAD.zip",
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://codeberg.org/dev/cur/src/branch/main/pack.zip"),
            "https://codeberg.org/dev/cur/raw/branch/main/pack.zip",
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://drive.google.com/file/d/abc123_XYZ/view?usp=sharing"),
            "https://drive.usercontent.google.com/download?id=abc123_XYZ&export=download&confirm=t",
        )
        self.assertIn(
            "dl=1",
            cs.normalize_cursor_url("https://www.dropbox.com/s/xyz/cursors.zip?dl=0"),
        )
        self.assertEqual(
            cs.normalize_cursor_url("https://www.rw-designer.com/cursor-detail/157594"),
            "https://www.rw-designer.com/cursor-download.php?id=157594",
        )
        for bad in (
            "file:///etc/passwd",
            "ftp://example.com/a.zip",
            "http://localhost/a.zip",
            "http://127.0.0.1/a.zip",
            "http://192.168.1.10/a.zip",
            "http://169.254.169.254/latest/meta-data/",
        ):
            with self.assertRaises(ValueError, msg=f"should block {bad}"):
                cs._validate_public_url(bad)

    def test_html_cursor_extractors_and_priority(self) -> None:
        # 1. rw-designer style page with direct zip + .cur files prefers zip archive.
        rw_html = """
        <html><head><title>Neon Sword Cursors - RealWorld</title></head><body>
          <a href="/cursor-set/neon-sword.zip">Download set</a>
          <a href="/cursor-view/1001.cur">Normal</a>
          <a href="/cursor-view/1002.ani">Wait</a>
        </body></html>
        """
        tier, urls, title = cs.extract_cursor_candidates(rw_html, "https://www.rw-designer.com/cursor-set/neon-sword")
        self.assertEqual(tier, "archive")
        self.assertEqual(urls[0], "https://www.rw-designer.com/cursor-set/neon-sword.zip")
        self.assertIn("Neon Sword", title)

        # 2. cursors-4u / inline script / CSS cursor page extracts .cur/.ani URLs.
        c4u_html = """
        <html><head><style>
          body { cursor: url("https://cur.cursors-4u.net/games/gam-1/gam1.cur"), auto; }
          a:hover { cursor: url('/assets/hand.ani'), pointer; }
        </style></head><body><script>var p = "https://cdn.example.com/wait.ani";</script></body></html>
        """
        tier2, urls2, _ = cs.extract_cursor_candidates(c4u_html, "https://www.cursors-4u.com/cursor/test")
        self.assertEqual(tier2, "cursor-files")
        self.assertIn("https://cur.cursors-4u.net/games/gam-1/gam1.cur", urls2)
        self.assertIn("https://www.cursors-4u.com/assets/hand.ani", urls2)
        self.assertIn("https://cdn.example.com/wait.ani", urls2)

        # 3. Image-only cursor page (e.g. Sweezy/Custom Cursor style) filters logos & avatars.
        img_html = """
        <html><head><title>Katana Pack</title></head><body>
          <img src="/static/site-logo.png" alt="Logo" />
          <img src="/static/user-avatar.png" alt="Avatar" />
          <img src="/cursors/katana-pointer.png" alt="Normal cursor" />
          <img src="/cursors/katana-hand.png" alt="Hover pointer" />
        </body></html>
        """
        tier3, urls3, _ = cs.extract_cursor_candidates(img_html, "https://example-cursors.test/katana")
        self.assertEqual(tier3, "images")
        self.assertEqual(urls3, [
            "https://example-cursors.test/cursors/katana-pointer.png",
            "https://example-cursors.test/cursors/katana-hand.png",
        ])

        # 4. Login-gated / empty page returns 'none'.
        tier4, urls4, _ = cs.extract_cursor_candidates("<html><body>Please sign in</body></html>", "https://example.test/login")
        self.assertEqual(tier4, "none")
        self.assertEqual(urls4, [])

        # 5. Social meta og:image, apple-touch-icon, and icon-512 are ignored (no bogus 2-image pack).
        spa_html = """
        <html><head>
          <meta property="og:image" content="https://sweezycursors.net/og-image.png" />
          <link rel="apple-touch-icon" href="/apple-touch-icon.png" />
          <img src="/icon-512.png" alt="Sweezy icon" />
        </head><body></body></html>
        """
        tier5, urls5, _ = cs.extract_cursor_candidates(spa_html, "https://sweezycursors.net/#cursor-sakura-breeze")
        self.assertEqual(tier5, "none")
        self.assertEqual(urls5, [])

        # 6. sweezycursors.net/#cursor-<id> renders real arrow & pointer SVGs safely from metadata.
        fake_spa = """<script>const PACKS = [
          {id:'sakura-breeze',n:'Sakura Breeze',cat:'Anime',e:'sakura',c:['#FFC4DD','#FF5D8F'],t:['trending'],col:'pastel',tg:['flower']}
        ];</script>"""
        out_dir = self.tmp / "sweezy_net"
        out_dir.mkdir(parents=True, exist_ok=True)
        resolved = cs._resolve_sweezycursors_net(fake_spa, "https://sweezycursors.net/#cursor-sakura-breeze", out_dir)
        self.assertIsNotNone(resolved)
        paths, label, _note = resolved
        self.assertEqual(label, "Sakura-Breeze")
        self.assertEqual(len(paths), 2)
        self.assertTrue(paths[0].name.endswith("--cursor.svg"))
        self.assertTrue(paths[1].name.endswith("--pointer.svg"))
        self.assertIn("#FFC4DD", paths[0].read_text(encoding="utf-8"))
        self.assertIn("<svg", paths[1].read_text(encoding="utf-8"))

    def test_pling_ocs_resolver(self) -> None:
        from unittest import mock

        fake_ocs = {
            "ocs": {
                "data": {
                    "content": [{
                        "name": "Bibata-Extra",
                        "downloadlink1": "https://files.pling.com/items/12345/Bibata-Extra.tar.xz",
                    }]
                }
            }
        }

        class FakeResp:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps(fake_ocs).encode("utf-8")

        with mock.patch.object(cs, "_validate_public_url", side_effect=lambda u: u), \
             mock.patch.object(cs.urllib.request, "urlopen", return_value=FakeResp()):
            links, title = cs._resolve_pling_urls("https://www.gnome-look.org/p/1234567")
        self.assertEqual(title, "Bibata-Extra")
        self.assertEqual(links, ["https://files.pling.com/items/12345/Bibata-Extra.tar.xz"])

    def test_sweezy_pack_priority_role_tags_and_cur_png_dedup(self) -> None:
        aliases = cs.load_aliases()
        # 1. Explicit --cursor-- / --pointer-- markers must beat "Hand" in pack title.
        self.assertEqual(
            cs.guess_role_from_name("Jujutsu Kaisen Sukuna Flame Arrow & Hand Cursor--cursor--SweezyCursors.cur", aliases)[0],
            "default",
        )
        self.assertEqual(
            cs.guess_role_from_name("Jujutsu Kaisen Sukuna Flame Arrow & Hand Cursor--pointer--SweezyCursors.cur", aliases)[0],
            "pointer",
        )

        # 2. Prefer complete-pack/ over individual windows-cursor/ and ignore related slugs & roblox/image links.
        sweezy_html = """
        <html><head><title>Flame Arrow &amp; Hand Cursor</title></head><body>
          <a href="/cursor/sukuna-flame-arrow-hand/downloads/windows-cursor/" download>Cursor</a>
          <a href="/cursor/sukuna-flame-arrow-hand/downloads/windows-pointer/" download>Pointer</a>
          <a href="/cursor/sukuna-flame-arrow-hand/downloads/roblox-cursor/" download>Roblox</a>
          <a href="/cursor/sukuna-flame-arrow-hand/downloads/cursor-image/" download>PNG</a>
          <a href="/cursor/sukuna-flame-arrow-hand/downloads/complete-pack/" download>Pack</a>
          <a href="/cursor/other-cursor/downloads/windows-cursor/" download>Other</a>
        </body></html>
        """
        tier, urls, _ = cs.extract_cursor_candidates(
            sweezy_html,
            "https://sweezy-cursors.com/cursor/sukuna-flame-arrow-hand/",
        )
        self.assertEqual(tier, "archive")
        self.assertEqual(urls, ["https://sweezy-cursors.com/cursor/sukuna-flame-arrow-hand/downloads/complete-pack/"])

        # 3. Without complete-pack/, both same-page windows-cursor/ and windows-pointer/ are fetched.
        no_pack_html = """
        <html><head><title>Pair</title></head><body>
          <a href="/cursor/demo-pack/downloads/windows-cursor/" download>Cursor</a>
          <a href="/cursor/demo-pack/downloads/windows-pointer/" download>Pointer</a>
          <a href="/cursor/other-pack/downloads/windows-cursor/" download>Other</a>
        </body></html>
        """
        tier2, urls2, _ = cs.extract_cursor_candidates(no_pack_html, "https://sweezy-cursors.com/cursor/demo-pack/")
        self.assertEqual(tier2, "cursor-files")
        self.assertEqual(urls2, [
            "https://sweezy-cursors.com/cursor/demo-pack/downloads/windows-cursor/",
            "https://sweezy-cursors.com/cursor/demo-pack/downloads/windows-pointer/",
        ])

        # 4. Companion .png sharing a stem with .cur inside a zip is dropped so it detects as a 2-cursor pair.
        with tempfile.TemporaryDirectory() as tmp:
            zpath = Path(tmp) / "sweezy.zip"
            sample_img = Image.new("RGBA", (4, 4), (200, 50, 20, 255))
            cur_bytes = make_cur_bytes(sample_img, 2, 1)
            png_buf = io.BytesIO()
            sample_img.save(png_buf, "PNG")
            with zipfile.ZipFile(zpath, "w") as zf:
                zf.writestr("Hand Pack--cursor--Brand.cur", cur_bytes)
                zf.writestr("Hand Pack--pointer--Brand.cur", cur_bytes)
                zf.writestr("Hand Pack--cursor--Brand.png", png_buf.getvalue())
                zf.writestr("Hand Pack--pointer--Brand.png", png_buf.getvalue())
            info = cs._inspect_resolved_paths([str(zpath)])
            self.assertEqual(info["detectedMode"], "two")
            self.assertEqual([it["role"] for it in info["items"]], ["default", "pointer"])
            self.assertEqual([it["format"] for it in info["items"]], ["cur", "cur"])


if __name__ == "__main__":
    unittest.main()
